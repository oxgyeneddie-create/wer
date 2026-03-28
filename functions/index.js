/**
 * WER Music Platform — Firebase Cloud Functions
 * Tracks storage usage per artist automatically.
 *
 * Deploy: firebase deploy --only functions
 */

const functions = require("firebase-functions");
const admin = require("firebase-admin");

admin.initializeApp();
const db = admin.firestore();
const storage = admin.storage();

// ─────────────────────────────────────────────────────────────
//  CONSTANTS
// ─────────────────────────────────────────────────────────────
const FREE_LIMIT_BYTES    = 500 * 1024 * 1024;  // 500 MB
const WARN_LIMIT_BYTES    = 400 * 1024 * 1024;  // 400 MB (warn at 80%)
const MAX_SONGS_FREE      = 50;                  // max 50 songs on free tier

// ─────────────────────────────────────────────────────────────
//  TRIGGER 1: Song added to Firestore
//  → reads actual file size from Storage
//  → adds to artist's total_bytes_used
// ─────────────────────────────────────────────────────────────
exports.onSongUploaded = functions.firestore
  .document("songs/{songId}")
  .onCreate(async (snap, context) => {
    const song = snap.data();
    const userId = song.userId;
    if (!userId) return null;

    try {
      // Get actual file size from Firebase Storage
      const audioUrl = song.url;
      let fileSizeBytes = 0;

      if (audioUrl) {
        // Extract storage path from download URL
        const filePath = extractStoragePath(audioUrl);
        if (filePath) {
          const file = storage.bucket().file(filePath);
          const [metadata] = await file.getMetadata();
          fileSizeBytes = parseInt(metadata.size || 0);
        }
      }

      // Fallback: use compressedSizeKB from Firestore if Storage lookup fails
      if (fileSizeBytes === 0 && song.compressedSizeKB) {
        fileSizeBytes = song.compressedSizeKB * 1024;
      } else if (fileSizeBytes === 0 && song.originalSizeKB) {
        fileSizeBytes = song.originalSizeKB * 1024;
      }

      // Update storage_usage document for this artist
      const usageRef = db.collection("storage_usage").doc(userId);
      await db.runTransaction(async (tx) => {
        const usageDoc = await tx.get(usageRef);
        const current = usageDoc.exists ? usageDoc.data() : {};

        const newTotal = (current.total_bytes_used || 0) + fileSizeBytes;
        const newCount = (current.song_count || 0) + 1;

        tx.set(usageRef, {
          total_bytes_used: newTotal,
          song_count: newCount,
          user_id: userId,
          last_updated: admin.firestore.FieldValue.serverTimestamp(),
          // Store limit info for easy app-side reading
          limit_bytes: FREE_LIMIT_BYTES,
          warn_bytes: WARN_LIMIT_BYTES,
          usage_percent: Math.round((newTotal / FREE_LIMIT_BYTES) * 100),
          over_limit: newTotal > FREE_LIMIT_BYTES,
          near_limit: newTotal > WARN_LIMIT_BYTES,
        }, { merge: true });
      });

      console.log(`✅ Storage tracked for ${userId}: +${fileSizeBytes} bytes`);
      return null;
    } catch (err) {
      console.error("❌ onSongUploaded error:", err);
      return null;
    }
  });

// ─────────────────────────────────────────────────────────────
//  TRIGGER 2: Song deleted from Firestore
//  → subtracts file size from artist's total_bytes_used
// ─────────────────────────────────────────────────────────────
exports.onSongDeleted = functions.firestore
  .document("songs/{songId}")
  .onDelete(async (snap, context) => {
    const song = snap.data();
    const userId = song.userId;
    if (!userId) return null;

    try {
      // Get file size (use stored KB values since file may already be deleted)
      const fileSizeBytes = song.compressedSizeKB
        ? song.compressedSizeKB * 1024
        : (song.originalSizeKB || 0) * 1024;

      // Also delete the actual files from Storage
      try {
        if (song.url) {
          const audioPath = extractStoragePath(song.url);
          if (audioPath) await storage.bucket().file(audioPath).delete();
        }
        if (song.coverUrl) {
          const coverPath = extractStoragePath(song.coverUrl);
          if (coverPath) await storage.bucket().file(coverPath).delete();
        }
      } catch (deleteErr) {
        console.warn("Could not delete Storage files:", deleteErr.message);
      }

      // Subtract from storage_usage
      const usageRef = db.collection("storage_usage").doc(userId);
      await db.runTransaction(async (tx) => {
        const usageDoc = await tx.get(usageRef);
        if (!usageDoc.exists) return;

        const current = usageDoc.data();
        const newTotal = Math.max(0, (current.total_bytes_used || 0) - fileSizeBytes);
        const newCount = Math.max(0, (current.song_count || 0) - 1);

        tx.update(usageRef, {
          total_bytes_used: newTotal,
          song_count: newCount,
          last_updated: admin.firestore.FieldValue.serverTimestamp(),
          usage_percent: Math.round((newTotal / FREE_LIMIT_BYTES) * 100),
          over_limit: newTotal > FREE_LIMIT_BYTES,
          near_limit: newTotal > WARN_LIMIT_BYTES,
        });
      });

      console.log(`🗑️ Storage updated for ${userId}: -${fileSizeBytes} bytes`);
      return null;
    } catch (err) {
      console.error("❌ onSongDeleted error:", err);
      return null;
    }
  });

// ─────────────────────────────────────────────────────────────
//  TRIGGER 3: Validate upload size BEFORE it completes
//  (Firebase Storage trigger — blocks oversized uploads)
// ─────────────────────────────────────────────────────────────
exports.onFileUploaded = functions.storage
  .object()
  .onFinalize(async (object) => {
    const filePath = object.name;
    const fileSizeBytes = parseInt(object.size);
    const contentType = object.contentType || "";

    // Only check audio files
    if (!contentType.startsWith("audio/")) return null;

    // Extract userId from path: songs/{userId}/{filename}
    const parts = filePath.split("/");
    if (parts[0] !== "songs" || parts.length < 3) return null;
    const userId = parts[1];

    // Hard limit: single file > 15MB gets deleted immediately
    const MAX_FILE_BYTES = 15 * 1024 * 1024; // 15 MB
    if (fileSizeBytes > MAX_FILE_BYTES) {
      console.warn(`🚫 File too large (${fileSizeBytes} bytes) — deleting`);
      await storage.bucket().file(filePath).delete();

      // Notify artist via Firestore (app listens for this)
      const userId2 = parts[1];
      await db.collection("upload_errors").add({
        userId: userId2,
        reason: "file_too_large",
        fileSizeBytes,
        maxAllowed: MAX_FILE_BYTES,
        timestamp: admin.firestore.FieldValue.serverTimestamp(),
      });
      return null;
    }

    // Check if artist is over their storage quota
    const usageDoc = await db.collection("storage_usage").doc(userId).get();
    if (usageDoc.exists) {
      const usage = usageDoc.data();
      const projectedTotal = (usage.total_bytes_used || 0) + fileSizeBytes;

      if (projectedTotal > FREE_LIMIT_BYTES) {
        console.warn(`🚫 Artist ${userId} over storage limit — deleting file`);
        await storage.bucket().file(filePath).delete();

        await db.collection("upload_errors").add({
          userId,
          reason: "storage_limit_exceeded",
          currentUsage: usage.total_bytes_used,
          limitBytes: FREE_LIMIT_BYTES,
          timestamp: admin.firestore.FieldValue.serverTimestamp(),
        });
        return null;
      }
    }

    console.log(`✅ File ${filePath} passed size checks (${fileSizeBytes} bytes)`);
    return null;
  });

// ─────────────────────────────────────────────────────────────
//  HELPER: Extract Storage file path from download URL
// ─────────────────────────────────────────────────────────────
function extractStoragePath(downloadUrl) {
  try {
    // Firebase Storage URLs look like:
    // https://firebasestorage.googleapis.com/v0/b/{bucket}/o/{encoded_path}?...
    const url = new URL(downloadUrl);
    const pathMatch = url.pathname.match(/\/o\/(.+)$/);
    if (!pathMatch) return null;
    return decodeURIComponent(pathMatch[1]);
  } catch {
    return null;
  }
}
const discover = require('./discover_function');
exports.generateDiscoverWeekly = discover.generateDiscoverWeekly;
exports.onDiscoverRefreshRequested = discover.onDiscoverRefreshRequested;
exports.onSongPlayed = discover.onSongPlayed;