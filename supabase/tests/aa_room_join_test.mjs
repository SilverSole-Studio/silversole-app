// supabase/tests/aa_room_join_test.mjs
//
// 2026-12-08：手機報到（aa_room_join）不再收「報到三題」（同意書 v1.4-draft 不記錄身體狀況）。
// 在 PGlite 裡依序套 active_aging、aa_room、20261208 這三支，驗：
//   - 新版表單（不帶 answers）收得下、拿到座位，存的是空物件；
//   - 舊版表單（帶三題）也收得下，但答案不存；
//   - 舊版表單三題格式不對照樣擋；多餘 key 照樣擋；
//   - 平板輪詢拿到的 answers 一律是空物件。
//
//   cd supabase/tests && npm install && node --test aa_room_join_test.mjs

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { PGlite } from '@electric-sql/pglite';

const here = dirname(fileURLToPath(import.meta.url));
const stubs = readFileSync(join(here, 'supabase_stubs.sql'), 'utf8');
const migrationsDir = join(here, '..', 'migrations');
const migrations = readdirSync(migrationsDir)
  .filter((f) => f.endsWith('.sql') && (f.includes('active_aging') || f.includes('aa_room')))
  .sort()
  .map((f) => readFileSync(join(migrationsDir, f), 'utf8'))
  .join('\n');

// PGlite 沒有 pgcrypto：補 extensions.gen_random_bytes 與 extensions.digest（只算 sha256）替身，只給測試用。
const cryptoStub = `
create schema if not exists extensions;
create or replace function extensions.gen_random_bytes(n integer) returns bytea
language sql volatile as $$
  select decode(substr(md5(random()::text) || md5(random()::text) || md5(random()::text) || md5(random()::text), 1, n * 2), 'hex')
$$;
create or replace function extensions.digest(data bytea, alg text) returns bytea
language sql immutable as $$ select sha256(data) $$;`;

const HOST = 'a'.repeat(32);
const CHOICES = { measure: true, camera: true, portrait: true, research: false };

async function fresh() {
  const db = new PGlite();
  await db.exec(stubs);
  await db.exec(cryptoStub);
  await db.exec(migrations);
  return db;
}

async function call(db, sql, args) {
  await db.exec('delete from public.aa_room_buckets');
  await db.exec('set role anon');
  try {
    return (await db.query(sql, args.map((a) => (a !== null && typeof a === 'object' && !Array.isArray(a) ? JSON.stringify(a) : a)))).rows[0].r;
  } finally {
    await db.exec('reset role');
  }
}

async function openRoom(db) {
  const r = await call(db, 'select public.aa_room_open($1, $2, $3, $4) as r', [HOST, ['P01', 'P02', 'P03', 'P04'], 2, '測試']);
  assert.equal(r.ok, true, JSON.stringify(r));
  return r.code;
}
const join_ = (db, code, form) => call(db, 'select public.aa_room_join($1, $2) as r', [code, form]);
const uuid = (n) => `00000000-0000-4000-8000-${String(n).padStart(12, '0')}`;

test('新版表單：不帶 answers，收得下、存空物件', async () => {
  const db = await fresh();
  const code = await openRoom(db);
  const r = await join_(db, code, { submit_id: uuid(1), choices: CHOICES, relation: '' });
  assert.equal(r.ok, true, JSON.stringify(r));
  const rows = (await db.query('select answers from public.aa_room_entries')).rows;
  assert.deepEqual(rows.map((x) => x.answers), [{}]);
});

test('舊版表單：帶三題也收得下，但答案不存', async () => {
  const db = await fresh();
  const code = await openRoom(db);
  const r = await join_(db, code, { submit_id: uuid(2), answers: { unwell: 'yes', meds: 'no', fell: 'yes' }, choices: CHOICES, relation: '子女' });
  assert.equal(r.ok, true, JSON.stringify(r));
  const poll = await call(db, 'select public.aa_room_poll($1, $2, $3) as r', [code, HOST, 0]);
  assert.equal(poll.ok, true, JSON.stringify(poll));
  assert.equal(poll.entries.length, 1);
  assert.deepEqual(poll.entries[0].answers, {});
});

test('格式不對照樣擋：三題缺一題、值不是 yes／no、多餘 key、少了 choices', async () => {
  const db = await fresh();
  const code = await openRoom(db);
  const base = { submit_id: uuid(3), choices: CHOICES, relation: '' };
  assert.equal((await join_(db, code, { ...base, answers: { unwell: 'no' } })).reason, 'invalid');
  assert.equal((await join_(db, code, { ...base, answers: { unwell: 'maybe', meds: 'yes', fell: 'no' } })).reason, 'invalid');
  assert.equal((await join_(db, code, { ...base, answers: {} })).reason, 'invalid');
  assert.equal((await join_(db, code, { ...base, name: '王小明' })).reason, 'invalid');
  const { choices, ...noChoices } = base;
  assert.equal((await join_(db, code, noChoices)).reason, 'invalid');
  assert.equal((await db.query('select count(*)::int as n from public.aa_room_entries')).rows[0].n, 0);
});

test('同一個 submit_id 重送：回原本的座位', async () => {
  const db = await fresh();
  const code = await openRoom(db);
  const f = { submit_id: uuid(4), choices: CHOICES, relation: '' };
  const a = await join_(db, code, f);
  const b = await join_(db, code, f);
  assert.equal(a.ok, true);
  assert.equal(b.seat, a.seat);
});
