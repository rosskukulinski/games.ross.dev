import assert from 'node:assert/strict';
import { test } from 'node:test';

import fc from 'fast-check';

import { GAMES, normalizeName, readLimit, validateSubmission } from '../functions/_lib/arcade.js';
import { ORIGIN, getGame, post } from './helpers/api.mjs';
import { createDb } from './helpers/d1.mjs';

const SLUGS = Object.keys(GAMES);

// Any sequence of UTF-16 code units, including halves of emoji, mixed with the
// characters that make name clean-up interesting.
const anyString = fc.oneof(
  fc.string({ unit: 'binary' }),
  fc
    .array(
      fc.oneof(
        fc.constantFrom(' ', '\t', '\u0000', '\u00a0', '🎮', '\ud83c', '\udfae', 'a', 'İ'),
        fc.integer({ min: 0, max: 0xffff }).map((unit) => String.fromCharCode(unit))
      ),
      // Without `size`, fast-check rarely goes past the 16-character cut.
      { maxLength: 40, size: 'max' }
    )
    .map((parts) => parts.join(''))
);

// Slugs worth trying: arbitrary strings, real ones, and everything a plain
// object inherits.
const anySlug = fc.oneof(
  anyString,
  fc.constantFrom(...SLUGS, ...Object.getOwnPropertyNames(Object.prototype))
);

const anyJson = fc.jsonValue();

test('normalizeName: normalising twice changes nothing', () => {
  fc.assert(
    fc.property(anyString, (raw) => {
      const once = normalizeName(raw);
      if (once) assert.deepEqual(normalizeName(once.name), once);
    }),
    { numRuns: 5000 }
  );
});

test('normalizeName: names are short, trimmed and never contain half an emoji', () => {
  fc.assert(
    fc.property(anyString, (raw) => {
      const result = normalizeName(raw);
      if (!result) return;
      assert.ok(result.name.length >= 1 && result.name.length <= 16);
      assert.equal(result.name, result.name.trim());
      assert.equal(result.key, result.name.toLowerCase());
      assert.ok(result.name.isWellFormed());
    }),
    { numRuns: 5000 }
  );
});

test('normalizeName: the reported examples', () => {
  assert.deepEqual(normalizeName('abcdefghijklmno pqr'), normalizeName('abcdefghijklmno'));
  assert.equal(normalizeName('abcdefghijklmno🎮').name, 'abcdefghijklmno');
  assert.equal(normalizeName('abcdefghijklmn🎮').name, 'abcdefghijklmn🎮');
});

test('validateSubmission: only slugs listed in GAMES are ever accepted', () => {
  fc.assert(
    fc.property(anySlug, fc.integer({ min: 3, max: 900 }), (slug, value) => {
      // 3–900 is in bounds for every game, so only the slug decides.
      assert.equal(!validateSubmission(slug, value).error, SLUGS.includes(slug));
    }),
    { numRuns: 5000 }
  );
});

test('validateSubmission: only finite numbers within bounds are accepted', () => {
  const anyValue = fc.oneof(anyJson, fc.double(), fc.integer(), fc.integer().map(String));
  fc.assert(
    fc.property(fc.constantFrom(...SLUGS), anyValue, (slug, value) => {
      const { min = 0, max } = GAMES[slug];
      const valid = Number.isFinite(value) && value >= min && value <= max;
      const result = validateSubmission(slug, value);
      if (valid) assert.deepEqual(result, { value });
      else assert.ok(result.error);
    }),
    { numRuns: 5000 }
  );
});

test('readLimit: always a whole number from 1 to the maximum', () => {
  const raw = fc.oneof(anyString, fc.double().map(String), fc.integer().map(String));
  fc.assert(
    fc.property(raw, (limit) => {
      const url = `${ORIGIN}/?${new URLSearchParams({ limit })}`;
      const result = readLimit({ url }, 15, 50);
      assert.ok(Number.isInteger(result) && result >= 1 && result <= 50, String(result));
    })
  );
  assert.equal(readLimit({ url: ORIGIN }, 15, 50), 15);
});

test('POST: any JSON body gets a 2xx or 4xx response, and none throws', async () => {
  const env = { DB: createDb() };
  // Mostly-valid bodies get past the first checks and reach the later ones.
  const nearlyValid = fc.record(
    {
      game: fc.oneof(anySlug, anyJson),
      name: fc.oneof(anyString, anyJson),
      value: fc.oneof(fc.integer({ min: 3, max: 900 }), anyJson),
      variant: fc.oneof(anyString, anyJson),
      meta: anyJson,
    },
    { requiredKeys: [] }
  );
  let caller = 0;
  await fc.assert(
    fc.asyncProperty(fc.oneof(anyJson, nearlyValid), async (body) => {
      // A new address each time, so the rate limit does not hide the rest.
      const headers = { 'CF-Connecting-IP': `caller-${caller++}` };
      const { status } = await post(env, JSON.stringify(body), headers);
      assert.ok((status >= 200 && status < 300) || (status >= 400 && status < 500), String(status));
    }),
    { numRuns: 1000 }
  );
});

test('GET /api/scores/:game: only slugs listed in GAMES are found', async () => {
  const env = { DB: createDb() };
  await fc.assert(
    fc.asyncProperty(anySlug, async (slug) => {
      const { status } = await getGame(env, slug);
      assert.equal(status, SLUGS.includes(slug) ? 200 : 404);
    }),
    { numRuns: 1000 }
  );
});
