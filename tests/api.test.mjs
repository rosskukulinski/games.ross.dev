import assert from 'node:assert/strict';
import { beforeEach, describe, test } from 'node:test';

import { hashIp } from '../functions/_lib/arcade.js';
import { ORIGIN, del, getGame, getLeaderboard, getRecent, insert, post } from './helpers/api.mjs';
import { createDb } from './helpers/d1.mjs';

const ADMIN = { 'X-Arcade-Admin-Key': 'secret' };
const SCORE = { game: 'pinball', name: 'Ada', value: 100 };

let db;
let env;
beforeEach(() => {
  db = createDb();
  env = { DB: db, ARCADE_ADMIN_KEY: 'secret' };
});

async function read(response, status = 200) {
  const body = await response.json();
  assert.equal(response.status, status, JSON.stringify(body));
  return body;
}

const rows = async () => (await db.prepare('SELECT * FROM scores ORDER BY id').all()).results;

test('every endpoint answers 503 when DB is not bound', async () => {
  for (const unbound of [undefined, {}]) {
    const responses = [
      await post(unbound, SCORE),
      await del(unbound, '?id=1', ADMIN),
      await getGame(unbound, 'pinball'),
      await getRecent(unbound),
      await getLeaderboard(unbound),
    ];
    for (const response of responses) {
      assert.equal((await read(response, 503)).error, 'not_configured');
    }
  }
});

describe('POST /api/scores', () => {
  test('stores the score and reports where it landed', async () => {
    await insert(db, { game: 'pinball', name: 'Grace', value: 500 });
    const body = await read(
      await post(env, { ...SCORE, name: '  Ada  L ', variant: 'v1', meta: { level: 3 } })
    );

    assert.equal(body.name, 'Ada L');
    assert.deepEqual([body.rank, body.best, body.value, body.players], [2, 100, 100, 2]);
    assert.deepEqual(body.top.map((row) => row.name), ['Grace', 'Ada L']);

    const saved = (await rows())[1];
    assert.equal(saved.player_key, 'ada l');
    assert.equal(saved.variant, 'v1');
    assert.equal(saved.meta, '{"level":3}');
  });

  test('reports the personal best, not the latest score', async () => {
    await post(env, { ...SCORE, value: 900 });
    const body = await read(await post(env, { ...SCORE, name: 'ADA', value: 5 }));
    assert.deepEqual([body.value, body.best, body.rank, body.players], [5, 900, 1, 1]);
  });

  test('drops meta that is too large or too deeply nested, and keeps the score', async () => {
    await read(await post(env, { ...SCORE, meta: { note: 'x'.repeat(600) } }));
    const deep = '['.repeat(100_000) + ']'.repeat(100_000);
    await read(await post(env, `{"game":"pinball","name":"Ada","value":1,"meta":${deep}}`));
    assert.deepEqual((await rows()).map((row) => row.meta), [null, null]);
  });

  const rejected = {
    'invalid JSON': '{nope',
    'an empty body': '',
    null: 'null',
    'a number': '5',
    'a string': '"hi"',
    'an array': '[]',
    'a missing name': { game: 'pinball', value: 1 },
    'a blank name': { ...SCORE, name: ' \u0000 ' },
    'a non-string name': { ...SCORE, name: 42 },
    'a missing game': { name: 'Ada', value: 1 },
    'an unknown game': { ...SCORE, game: 'nope' },
    'an inherited property as the game': { ...SCORE, game: 'constructor' },
    '__proto__ as the game': { ...SCORE, game: '__proto__' },
    'an array as the game': { ...SCORE, game: ['pinball'] },
    'an object that cannot become a string as the game': { ...SCORE, game: { toString: 1 } },
    'a missing value': { game: 'pinball', name: 'Ada' },
    'a null value': { ...SCORE, value: null },
    'an empty string value': { ...SCORE, value: '' },
    'a numeric string value': { ...SCORE, value: '12' },
    'an array value': { ...SCORE, value: [] },
    'a boolean value': { ...SCORE, value: true },
    'an object value': { ...SCORE, value: { valueOf: 1, toString: 1 } },
    'an infinite value': '{"game":"pinball","name":"Ada","value":1e999}',
    'a value below the minimum': { ...SCORE, game: 'robot-rally', value: 2.9 },
    'a value above the maximum': { ...SCORE, value: 100_000_001 },
  };
  for (const [label, body] of Object.entries(rejected)) {
    test(`rejects ${label} with 400`, async () => {
      assert.equal((await read(await post(env, body), 400)).error, 'bad_request');
      assert.equal((await rows()).length, 0);
    });
  }

  test('rejects other origins, and accepts its own', async () => {
    for (const Origin of ['https://evil.test', 'null']) {
      await read(await post(env, SCORE, { Origin }), 403);
    }
    await read(await post(env, SCORE, { Origin: ORIGIN }));
  });
});

describe('rate limiting', () => {
  const ip = { 'CF-Connecting-IP': '192.0.2.1' };
  const seed = async (count, age) => {
    const ipHash = await hashIp(new Request(ORIGIN, { headers: ip }), env);
    for (let i = 0; i < count; i++) {
      await insert(db, { ...SCORE, at: Date.now() - age, ipHash });
    }
  };

  test('allows 20 a minute per caller, then answers 429', async () => {
    for (let i = 0; i < 20; i++) await read(await post(env, SCORE, ip));
    assert.equal((await read(await post(env, SCORE, ip), 429)).error, 'rate_limited');
    await read(await post(env, SCORE, { 'CF-Connecting-IP': '192.0.2.2' }));
  });

  test('allows 300 a day per caller, then answers 429', async () => {
    await seed(299, 3_600_000);
    await read(await post(env, SCORE, ip));
    await read(await post(env, SCORE, ip), 429);
  });

  test('forgets scores older than a day', async () => {
    await seed(300, 86_400_000 + 60_000);
    await read(await post(env, SCORE, ip));
  });

  test('hashes the address with the salt and never stores it', async () => {
    const request = new Request(ORIGIN, { headers: ip });
    assert.notEqual(await hashIp(request, { ARCADE_SALT: 'a' }), await hashIp(request, {}));
    await post(env, SCORE, ip);
    assert.match((await rows())[0].ip_hash, /^[0-9a-f]{24}$/);
  });
});

describe('DELETE /api/scores', () => {
  test('needs the admin key, and is off when none is configured', async () => {
    await insert(db, SCORE);
    await read(await del(env, '?id=1'), 401);
    await read(await del(env, '?id=1', { 'X-Arcade-Admin-Key': 'wrong' }), 401);
    await read(await del({ DB: db }, '?id=1', ADMIN), 401);
    assert.equal((await rows()).length, 1);
  });

  test('rejects anything but a positive whole id', async () => {
    for (const query of ['', '?id=', '?id=0', '?id=-1', '?id=1.5', '?id=abc']) {
      await read(await del(env, query, ADMIN), 400);
    }
  });

  test('removes one row and reports how many went', async () => {
    await insert(db, SCORE);
    await insert(db, SCORE);
    assert.equal((await read(await del(env, '?id=1', ADMIN))).deleted, 1);
    assert.equal((await read(await del(env, '?id=1', ADMIN))).deleted, 0);
    assert.deepEqual((await rows()).map((row) => row.id), [2]);
  });
});

describe('GET /api/scores/:game', () => {
  const seed = async (game, entries) => {
    for (const [name, value] of entries) await insert(db, { game, name, value });
  };

  test('ranks high-score games by the biggest value, and ties share a rank', async () => {
    await seed('pinball', [['A', 10], ['B', 30], ['C', 20], ['D', 20], ['A', 5]]);
    const body = await read(await getGame(env, 'pinball'));
    assert.equal(body.dir, 'high');
    assert.deepEqual(body.scores.map((row) => [row.best, row.rank]), [[30, 1], [20, 2], [20, 2], [10, 4]]);
    assert.equal(body.scores[3].plays, 2);
  });

  test('ranks timed games by the smallest value', async () => {
    await seed('robot-rally', [['A', 50], ['B', 40.5], ['A', 30]]);
    const body = await read(await getGame(env, 'robot-rally'));
    assert.deepEqual(body.scores.map((row) => [row.name, row.best]), [['A', 30], ['B', 40.5]]);
  });

  test('honours ?limit=', async () => {
    await seed('pinball', [['A', 1], ['B', 2], ['C', 3]]);
    assert.equal((await read(await getGame(env, 'pinball', '?limit=2'))).scores.length, 2);
  });

  test('answers 404 for a game that is not in the registry', async () => {
    for (const slug of [undefined, 'nope', 'constructor', '__proto__']) {
      await read(await getGame(env, slug), 404);
    }
  });
});

describe('GET /api/recent and /api/leaderboard', () => {
  test('recent lists the newest first and skips unregistered games', async () => {
    await insert(db, { ...SCORE, at: 1 });
    await insert(db, { ...SCORE, game: 'comet-dash', at: 3 });
    await insert(db, { ...SCORE, game: 'retired', at: 2 });
    await insert(db, { ...SCORE, game: 'constructor', at: 4 });
    const { entries } = await read(await getRecent(env));
    assert.deepEqual(entries.map((row) => row.gameName), ['Comet Dash', 'Cosmic Pinball']);
    assert.ok(!('ip_hash' in entries[0]));
  });

  test('leaderboard adds up points across high and low games', async () => {
    await insert(db, { game: 'pinball', name: 'Ada', value: 10, at: 1 });
    await insert(db, { game: 'pinball', name: 'Bob', value: 20, at: 1 });
    await insert(db, { game: 'robot-rally', name: 'Ada', value: 40, at: 1 });
    await insert(db, { game: 'robot-rally', name: 'ADA', value: 90, at: 2 });

    const { standings, games } = await read(await getLeaderboard(env));
    assert.deepEqual(
      standings.map((p) => [p.name, p.points, p.golds, p.gamesPlayed, p.plays, p.rank]),
      [['ADA', 170, 1, 2, 3, 1], ['Bob', 110, 1, 1, 1, 2]]
    );
    assert.deepEqual(standings[0].bests['robot-rally'], { best: 40, rank: 1 });
    assert.deepEqual(games.map((g) => g.champion), [
      { name: 'Bob', best: 20 },
      { name: 'ADA', best: 40 },
    ]);
  });

  test('leaderboard gives players level on points the same rank', async () => {
    for (const [name, value] of [['A', 5], ['B', 5], ['C', 1]]) {
      await insert(db, { game: 'pinball', name, value });
    }
    const { standings } = await read(await getLeaderboard(env));
    assert.deepEqual(standings.map((p) => p.rank), [1, 1, 3]);
  });

  test('leaderboard gives no points for games that are not in the registry', async () => {
    for (const game of ['pinball', 'retired', 'constructor', '__proto__']) {
      await insert(db, { ...SCORE, game });
    }
    const { games, standings } = await read(await getLeaderboard(env));
    assert.deepEqual(games.map((g) => g.slug), ['pinball']);
    assert.equal(standings[0].points, 110);
  });
});
