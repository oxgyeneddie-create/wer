/**
 * WER — Discover Weekly Cloud Function
 * Runs daily at midnight EAT (UTC+3 = 21:00 UTC)
 * Generates a personalised 20-song playlist per user
 *
 * Recommendation logic:
 *   40% — genres user listens to most
 *   25% — artists user follows
 *   20% — moods user picks
 *   15% — trending in Uganda
 *
 * Supabase migration note:
 *   Replace db.collection() calls with supabase.from() calls
 *   Keep all scoring logic identical
 */

const functions = require("firebase-functions");
const admin = require("firebase-admin");

// Only init if not already initialised (shared with index.js)
if (!admin.apps.length) admin.initializeApp();
const db = admin.firestore();

const PLAYLIST_SIZE = 20;

// ─────────────────────────────────────────────────────────────
//  SCHEDULED: Run daily at midnight EAT (21:00 UTC)
// ─────────────────────────────────────────────────────────────
exports.generateDiscoverWeekly = functions.pubsub
  .schedule("0 21 * * *")
  .timeZone("UTC")
  .onRun(async () => {
    console.log("🎵 Discover Weekly generation starting...");
    const usersSnap = await db.collection("users").get();
    const promises = usersSnap.docs.map((doc) =>
      generateForUser(doc.id).catch((e) =>
        console.warn(`Failed for ${doc.id}:`, e.message)
      )
    );
    await Promise.all(promises);
    console.log(`✅ Discover Weekly done for ${usersSnap.docs.length} users`);
    return null;
  });

// ─────────────────────────────────────────────────────────────
//  TRIGGER: User manually requests refresh
// ─────────────────────────────────────────────────────────────
exports.onDiscoverRefreshRequested = functions.firestore
  .document("discover/{userId}")
  .onWrite(async (change, context) => {
    const userId = context.params.userId;
    const data = change.after.exists ? change.after.data() : null;
    if (!data || !data.refreshRequested) return null;

    // Clear the flag first to prevent loops
    await db.collection("discover").doc(userId).update({
      refreshRequested: false,
    });

    await generateForUser(userId);
    console.log(`✅ Manual refresh done for ${userId}`);
    return null;
  });

// ─────────────────────────────────────────────────────────────
//  CORE: Generate playlist for one user
// ─────────────────────────────────────────────────────────────
async function generateForUser(userId) {
  // ── 1. Get user profile ───────────────────────────────────
  const userDoc = await db.collection("users").doc(userId).get();
  if (!userDoc.exists) return;
  const user = userDoc.data();

  // ── 2. Get user's listen history (play counts per genre) ──
  const historySnap = await db
    .collection("listen_history")
    .where("userId", "==", userId)
    .orderBy("timestamp", "desc")
    .limit(50)
    .get();

  const genreCounts = {};
  const artistCounts = {};
  const moodCounts = {};

  historySnap.docs.forEach((doc) => {
    const h = doc.data();
    if (h.genre) genreCounts[h.genre] = (genreCounts[h.genre] || 0) + 1;
    if (h.artistId) artistCounts[h.artistId] = (artistCounts[h.artistId] || 0) + 1;
    if (h.mood) moodCounts[h.mood] = (moodCounts[h.mood] || 0) + 1;
  });

  // ── 3. Get followed artists ───────────────────────────────
  const followsSnap = await db
    .collection("follows")
    .where("followerId", "==", userId)
    .get();
  const followedArtistIds = followsSnap.docs.map((d) => d.data().artistId).filter(Boolean);

  // ── 4. Get top genres & moods ─────────────────────────────
  const topGenres = Object.entries(genreCounts)
    .sort((a, b) => b[1] - a[1])
    .slice(0, 3)
    .map(([genre]) => genre);

  const topMoods = Object.entries(moodCounts)
    .sort((a, b) => b[1] - a[1])
    .slice(0, 2)
    .map(([mood]) => mood);

  // Use profile preferences as fallback if no history
  const preferredGenres = topGenres.length > 0
    ? topGenres
    : (user.preferredGenres || ["Afrobeats", "Luganda"]);

  const preferredMoods = topMoods.length > 0
    ? topMoods
    : (user.preferredMoods || []);

  // ── 5. Fetch candidate songs ──────────────────────────────
  let allSongs = [];

  // Bucket A (40%): Songs in user's top genres
  if (preferredGenres.length > 0) {
    const genreSnap = await db
      .collection("songs")
      .where("genre", "in", preferredGenres.slice(0, 3))
      .orderBy("plays", "desc")
      .limit(30)
      .get();
    genreSnap.docs.forEach((doc) => {
      allSongs.push({
        ...doc.data(),
        id: doc.id,
        _score: 40,
        _reason: `Because you love ${doc.data().genre}`,
      });
    });
  }

  // Bucket B (25%): Songs by followed artists
  if (followedArtistIds.length > 0) {
    const chunks = chunkArray(followedArtistIds.slice(0, 10), 10);
    for (const chunk of chunks) {
      const artistSnap = await db
        .collection("songs")
        .where("userId", "in", chunk)
        .orderBy("plays", "desc")
        .limit(20)
        .get();
      artistSnap.docs.forEach((doc) => {
        allSongs.push({
          ...doc.data(),
          id: doc.id,
          _score: 25,
          _reason: `From an artist you follow`,
        });
      });
    }
  }

  // Bucket C (20%): Songs matching user's moods
  if (preferredMoods.length > 0) {
    const moodSnap = await db
      .collection("songs")
      .where("mood", "in", preferredMoods.slice(0, 2))
      .orderBy("plays", "desc")
      .limit(20)
      .get();
    moodSnap.docs.forEach((doc) => {
      allSongs.push({
        ...doc.data(),
        id: doc.id,
        _score: 20,
        _reason: `Matches your ${doc.data().mood} mood`,
      });
    });
  }

  // Bucket D (15%): Trending in Uganda (highest plays overall)
  const trendingSnap = await db
    .collection("songs")
    .orderBy("plays", "desc")
    .limit(20)
    .get();
  trendingSnap.docs.forEach((doc) => {
    allSongs.push({
      ...doc.data(),
      id: doc.id,
      _score: 15,
      _reason: `Trending in Uganda 🔥`,
    });
  });

  // ── 6. Score, deduplicate, shuffle ────────────────────────
  const seen = new Set();
  const dedupedSongs = [];

  // Sort by score descending
  allSongs.sort((a, b) => b._score - a._score);

  for (const song of allSongs) {
    if (seen.has(song.id)) continue;
    // Don't recommend user's own songs back to them
    if (song.userId === userId) continue;
    seen.add(song.id);
    dedupedSongs.push(song);
    if (dedupedSongs.length >= PLAYLIST_SIZE * 2) break;
  }

  // Shuffle for variety while keeping high-score songs
  const topHalf = dedupedSongs.slice(0, PLAYLIST_SIZE);
  const shuffled = topHalf.sort(() => Math.random() - 0.5);
  const finalSongs = shuffled.slice(0, PLAYLIST_SIZE);

  // ── 7. Format for Firestore ───────────────────────────────
  const formattedSongs = finalSongs.map((song) => ({
    id: song.id,
    title: song.title || "Unknown",
    artist: song.artist || "Unknown Artist",
    coverUrl: song.coverUrl || null,
    url: song.url || null,
    genre: song.genre || null,
    mood: song.mood || null,
    plays: song.plays || 0,
    isFree: song.isFree !== false,
    reason: song._reason || "Recommended for you",
  }));

  // ── 8. Save to Firestore ──────────────────────────────────
  await db.collection("discover").doc(userId).set({
    userId,
    songs: formattedSongs,
    generatedAt: admin.firestore.FieldValue.serverTimestamp(),
    refreshRequested: false,
    songCount: formattedSongs.length,
    basedOn: {
      genres: preferredGenres,
      moods: preferredMoods,
      followedArtists: followedArtistIds.length,
    },
  });

  console.log(`✅ Generated ${formattedSongs.length} songs for ${userId}`);
}

// ─────────────────────────────────────────────────────────────
//  TRIGGER: Record listen history when song plays
//  Call this from your Flutter app when a song starts playing
// ─────────────────────────────────────────────────────────────
exports.onSongPlayed = functions.firestore
  .document("play_events/{eventId}")
  .onCreate(async (snap) => {
    const event = snap.data();
    const { userId, songId, genre, mood, artistId } = event;
    if (!userId || !songId) return null;

    try {
      // Add to listen history for recommendations
      await db.collection("listen_history").add({
        userId,
        songId,
        genre: genre || null,
        mood: mood || null,
        artistId: artistId || null,
        timestamp: admin.firestore.FieldValue.serverTimestamp(),
      });

      // Increment play count on the song ✅ (fixes your known bug!)
      await db.collection("songs").doc(songId).update({
        plays: admin.firestore.FieldValue.increment(1),
      });

      return null;
    } catch (err) {
      console.error("onSongPlayed error:", err);
      return null;
    }
  });

// ─────────────────────────────────────────────────────────────
//  HELPER: chunk array for Firestore "in" queries (max 10)
// ─────────────────────────────────────────────────────────────
function chunkArray(array, size) {
  const chunks = [];
  for (let i = 0; i < array.length; i += size) {
    chunks.push(array.slice(i, i + size));
  }
  return chunks;
}