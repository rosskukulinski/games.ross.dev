// Calls the Pages Functions directly, the way the Pages router would.
// Nothing here touches the network; the host name is only a label.

import * as leaderboard from '../../functions/api/leaderboard.js';
import * as recent from '../../functions/api/recent.js';
import * as scores from '../../functions/api/scores.js';
import * as gameScores from '../../functions/api/scores/[game].js';

export const ORIGIN = 'https://arcade.test';

/** `body` is sent as-is when it is a string, otherwise JSON-encoded. */
export function post(env, body, headers = {}) {
  const request = new Request(`${ORIGIN}/api/scores`, {
    method: 'POST',
    headers,
    body: typeof body === 'string' ? body : JSON.stringify(body),
  });
  return scores.onRequestPost({ request, env });
}

export function del(env, query, headers = {}) {
  const request = new Request(`${ORIGIN}/api/scores${query}`, { method: 'DELETE', headers });
  return scores.onRequestDelete({ request, env });
}

export function getGame(env, game, query = '') {
  const request = new Request(`${ORIGIN}/api/scores/game${query}`);
  return gameScores.onRequestGet({ params: { game }, request, env });
}

export function getRecent(env, query = '') {
  return recent.onRequestGet({ request: new Request(`${ORIGIN}/api/recent${query}`), env });
}

export function getLeaderboard(env) {
  return leaderboard.onRequestGet({ env });
}

/** Insert a row directly, bypassing validation and the rate limit. */
export function insert(db, { game, name, value, at = Date.now(), ipHash = 'seed' }) {
  return db
    .prepare(
      `INSERT INTO scores (game, player_key, player_name, value, created_at, ip_hash)
       VALUES (?1, ?2, ?3, ?4, ?5, ?6)`
    )
    .bind(game, name.toLowerCase(), name, value, at, ipHash)
    .run();
}
