// A stand-in for a D1 database, backed by an in-memory SQLite file and loaded
// from the real migration, so the tests run the real SQL.
//
// It has only the four methods functions/ calls (prepare, bind, all, run).
// Keep it that way: every extra method is another place it could differ from D1.

import { readFileSync } from 'node:fs';
import { DatabaseSync } from 'node:sqlite';

const SCHEMA = readFileSync(
  new URL('../../db/migrations/0001_init.sql', import.meta.url),
  'utf8'
);

export function createDb() {
  const sqlite = new DatabaseSync(':memory:');
  sqlite.exec(SCHEMA);

  const statement = (sql, params = []) => ({
    bind: (...values) => statement(sql, values),
    all: async () => ({
      // node:sqlite rows have a null prototype; D1 returns plain objects.
      results: sqlite.prepare(sql).all(...params).map((row) => ({ ...row })),
    }),
    run: async () => ({
      meta: { changes: Number(sqlite.prepare(sql).run(...params).changes) },
    }),
  });

  return { prepare: (sql) => statement(sql) };
}
