// ─────────────────────────────────────────────────────────────
// WER ALGORITHM: compute-taste-profiles
// Supabase Edge Function — runs daily via cron
//
// Deploy:
//   supabase functions deploy compute-taste-profiles
//
// Schedule (in Supabase Dashboard → Edge Functions → Schedules):
//   Cron: 0 3 * * *   (runs at 3 AM UTC daily — low traffic hour)
// ─────────────────────────────────────────────────────────────

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'

const supabase = createClient(
  Deno.env.get('SUPABASE_URL')!,
  Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!
)

Deno.serve(async (_req) => {
  try {
    console.log('[WER] compute-taste-profiles started')

    // ── 1. Get all distinct users who have signals in the last 30 days ──
    const { data: activeUsers, error: usersErr } = await supabase
      .from('user_signals')
      .select('user_id')
      .gte('created_at', new Date(Date.now() - 30 * 24 * 60 * 60 * 1000).toISOString())

    if (usersErr) throw usersErr
    if (!activeUsers || activeUsers.length === 0) {
      console.log('[WER] No active users to process')
      return new Response(JSON.stringify({ processed: 0 }), { status: 200 })
    }

    // Deduplicate user IDs
    const userIds = [...new Set(activeUsers.map((r: any) => r.user_id))]
    console.log(`[WER] Processing ${userIds.length} users`)

    let processed = 0

    for (const userId of userIds) {
      try {
        await computeProfileForUser(userId)
        processed++
      } catch (err) {
        console.error(`[WER] Failed for user ${userId}:`, err)
        // Continue processing other users — don't abort the whole batch
      }
    }

    console.log(`[WER] Done. Processed ${processed}/${userIds.length} users`)

    return new Response(
      JSON.stringify({ processed, total: userIds.length }),
      { status: 200, headers: { 'Content-Type': 'application/json' } }
    )
  } catch (err) {
    console.error('[WER] Fatal error:', err)
    return new Response(JSON.stringify({ error: String(err) }), { status: 500 })
  }
})

// ── Compute and upsert taste profile for a single user ──────
async function computeProfileForUser(userId: string) {
  // Fetch all signals for this user from the last 30 days
  const { data: signals, error } = await supabase
    .from('user_signals')
    .select('genre, signal_type, weight')
    .eq('user_id', userId)
    .gte('created_at', new Date(Date.now() - 30 * 24 * 60 * 60 * 1000).toISOString())

  if (error) throw error
  if (!signals || signals.length === 0) return

  // ── Aggregate weighted scores per genre ──────────────────
  const genreScores: Record<string, number> = {}
  let totalWeight = 0

  for (const signal of signals) {
    const genre = signal.genre
    if (!genre) continue

    const weight = signal.weight ?? 1
    genreScores[genre] = (genreScores[genre] ?? 0) + weight
    totalWeight += Math.abs(weight) // skips are negative, use abs for total
  }

  if (totalWeight === 0) return

  // ── Normalise scores to 0–1 range ────────────────────────
  const maxScore = Math.max(...Object.values(genreScores))
  const genreWeights: Record<string, number> = {}

  for (const [genre, score] of Object.entries(genreScores)) {
    // Clamp negative scores (from skips) to 0
    const normalised = Math.max(0, score / maxScore)
    genreWeights[genre] = Math.round(normalised * 100) / 100
  }

  // ── Build top_genres: sorted by weight, max 5 ────────────
  const topGenres = Object.entries(genreWeights)
    .filter(([, w]) => w > 0)
    .sort(([, a], [, b]) => b - a)
    .slice(0, 5)
    .map(([genre]) => genre)

  // ── Upsert profile ────────────────────────────────────────
  const { error: upsertErr } = await supabase
    .from('user_taste_profile')
    .upsert(
      {
        user_id:       userId,
        genre_weights: genreWeights,
        top_genres:    topGenres,
        total_signals: signals.length,
        updated_at:    new Date().toISOString(),
      },
      { onConflict: 'user_id' }
    )

  if (upsertErr) throw upsertErr

  console.log(
    `[WER] user=${userId} | top=${topGenres.join(', ')} | signals=${signals.length}`
  )
}