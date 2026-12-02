// supabase/tests/care_station_test.mjs
//
// Runs the friends migrations, weekly_gait_summaries and 20261202150000_care_station.sql in
// PGlite on top of supabase_stubs.sql and checks 「銀足照護站」: the consent flag, the daily
// upload (range checks, consent gate, upsert that never shrinks), who a caregiver can see,
// that withdrawing consent or leaving the org hides a resident at once, the abuse cases
// (a non-staff user, another org's staff, guessing user ids) and the 12-month cleanup.
// Concurrency is not covered (PGlite has a single connection).
//
//   cd supabase/tests && npm install && npm run test:care

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { PGlite } from '@electric-sql/pglite';

const here = dirname(fileURLToPath(import.meta.url));
const stubs = readFileSync(join(here, 'supabase_stubs.sql'), 'utf8');
const migrationsDir = join(here, '..', 'migrations');
const migration = readdirSync(migrationsDir)
  .filter((f) => f.endsWith('.sql') && (f.includes('friends') || f.includes('weekly_gait') || f.includes('care_station')))
  .sort()
  .map((f) => readFileSync(join(migrationsDir, f), 'utf8'))
  // pg_cron does not exist in PGlite: only the schedule is dropped, the function stays testable.
  .join('\n')
  .replace(/create extension if not exists pg_cron;/g, () => 'create schema cron; create function cron.schedule(a text, b text, c text) returns bigint language sql as $$ select 1::bigint $$;');

const u = (n) => `00000000-0000-4000-8000-${String(n).padStart(12, '0')}`;
const staffA = u(1);
const staffB = u(2);
const wang = u(3);
const chen = u(4);
const lin = u(5);
const outsider = u(6);
const orgA = '10000000-0000-4000-8000-000000000001';
const orgB = '10000000-0000-4000-8000-000000000002';

async function fresh() {
  const db = new PGlite();
  await db.exec(stubs);
  await db.exec(migration);
  const names = { [staffA]: '照服員甲', [staffB]: '照服員乙', [wang]: '王阿姨', [chen]: '陳伯伯', [lin]: '林奶奶', [outsider]: '路人乙' };
  for (const [id, name] of Object.entries(names)) {
    await db.query('insert into auth.users (id) values ($1)', [id]);
    await call(db, id, 'get_my_profile');
    await db.query('update public.profiles set nickname = $2 where user_id = $1', [id, name]);
  }
  await db.query("insert into public.orgs (id, name, kind, join_code) values ($1, '三峽日照', 'day_care', '60000001'), ($2, '板橋據點', 'community_center', '60000002')", [orgA, orgB]);
  for (const [org, user] of [[orgA, wang], [orgA, chen], [orgA, lin], [orgB, outsider]]) {
    await db.query('insert into public.org_members (org_id, user_id) values ($1, $2)', [org, user]);
  }
  await db.query("insert into public.org_staff (org_id, user_id) values ($1, $2), ($3, $4)", [orgA, staffA, orgB, staffB]);
  return db;
}

/** Calls an RPC as [user] (role authenticated, RLS on) with a full rate bucket. */
async function call(db, user, fn, args = [], { throttle = false } = {}) {
  if (!throttle) await db.exec('delete from public.friend_rate_buckets');
  const ph = args.map((_, i) => `$${i + 1}`).join(', ');
  await db.exec('set role authenticated');
  await db.query("select set_config('request.jwt.claim.sub', $1, false)", [user ?? '']);
  try {
    return (await db.query(`select public.${fn}(${ph}) as r`, args)).rows[0].r;
  } finally {
    await db.exec('reset role');
    await db.query("select set_config('request.jwt.claim.sub', '', false)");
  }
}

async function fails(db, user, fn, args, message) {
  await assert.rejects(() => call(db, user, fn, args), (e) => {
    assert.match(e.message, message);
    return true;
  });
}

const taipeiToday = async (db) => (await db.query("select (now() at time zone 'Asia/Taipei')::date::text as d")).rows[0].d;
const upload = (db, user, over = {}) => {
  const a = { day: null, steps: 1200, min: 14, rhythm: 'same', balance: 'same', stepsState: 'worse', falls: [], ...over };
  return call(db, user, 'care_upload_daily', [a.day, a.steps, a.min, a.rhythm, a.balance, a.stepsState, a.falls]);
};
const share = (db, user, org = orgA, on = true) => call(db, user, 'care_set_share', [org, on]);

test('consent defaults to off and only the member can switch it', async () => {
  const db = await fresh();
  assert.deepEqual(await call(db, wang, 'care_my_shares'), [{ org_id: orgA, share: false }]);
  assert.equal((await share(db, wang)).ok, true);
  assert.deepEqual(await call(db, wang, 'care_my_shares'), [{ org_id: orgA, share: true }]);
  // A non-member (other org / caregiver) cannot switch it for themselves or anybody else.
  assert.equal((await share(db, outsider, orgA)).reason, 'not_member');
  assert.equal((await share(db, staffA, orgA)).reason, 'not_member');
  assert.equal((await call(db, wang, 'care_set_share', [orgA, null])).reason, 'invalid');
  // Switching off clears the time; the check constraint keeps flag and time together.
  await share(db, wang, orgA, false);
  const row = (await db.query('select share_with_staff, share_consented_at from public.org_members where user_id = $1', [wang])).rows[0];
  assert.equal(row.share_with_staff, false);
  assert.equal(row.share_consented_at, null);
});

test('clients cannot read or write the care tables or the flag directly', async () => {
  const db = await fresh();
  await db.exec('set role authenticated');
  await db.query("select set_config('request.jwt.claim.sub', $1, false)", [wang]);
  for (const sql of [
    'select * from public.care_daily_stats',
    'select * from public.care_fall_events',
    'select * from public.org_staff',
    "insert into public.org_staff (org_id, user_id) values ('" + orgA + "', '" + wang + "')",
    "update public.org_members set share_with_staff = true, share_consented_at = now() where user_id = '" + wang + "'",
  ]) {
    await assert.rejects(() => db.query(sql), /permission denied/);
  }
  await db.exec('reset role');
});

test('upload stores nothing without consent, and validates every field', async () => {
  const db = await fresh();
  const day = await taipeiToday(db);
  assert.equal((await upload(db, wang, { day })).reason, 'no_consent');
  assert.equal((await db.query('select count(*)::int as n from public.care_daily_stats')).rows[0].n, 0);

  await share(db, wang);
  assert.equal((await upload(db, wang, { day })).ok, true);
  const bad = [
    { day, steps: -1 }, { day, steps: 100001 }, { day, min: 1441 }, { day, rhythm: 'great' },
    { day, balance: '' }, { day, stepsState: 'x' }, { day: '2020-01-01' }, { day: '2999-01-01' },
    { day, falls: Array(11).fill(new Date().toISOString()) },
  ];
  for (const over of bad) {
    assert.equal((await upload(db, wang, over)).reason, 'invalid', JSON.stringify(over).slice(0, 80));
  }
  assert.equal((await call(db, wang, 'care_upload_daily', [null, 1, 1, 'same', 'same', 'same', []])).reason, 'invalid');
  assert.equal((await db.query('select count(*)::int as n from public.care_daily_stats')).rows[0].n, 1);
  // Signed out.
  await fails(db, null, 'care_upload_daily', [day, 1, 1, 'same', 'same', 'same', []], /not_signed_in/);
});

test('same day upserts and numbers never shrink; states follow the latest', async () => {
  const db = await fresh();
  const day = await taipeiToday(db);
  await share(db, wang);
  await upload(db, wang, { day, steps: 3000, min: 30 });
  await upload(db, wang, { day, steps: 500, min: 5, rhythm: 'worse', stepsState: 'better' }); // phone reset
  const rows = (await db.query('select * from public.care_daily_stats')).rows;
  assert.equal(rows.length, 1);
  assert.equal(rows[0].steps, 3000);
  assert.equal(rows[0].active_minutes, 30);
  assert.equal(rows[0].rhythm, 'worse');
  assert.equal(rows[0].steps_state, 'better');
});

test('falls are stored as events, deduplicated and capped', async () => {
  const db = await fresh();
  const day = await taipeiToday(db);
  await share(db, wang);
  const t1 = new Date(Date.now() - 60_000).toISOString();
  const t2 = new Date(Date.now() - 30_000).toISOString();
  await upload(db, wang, { day, falls: [t1] });
  await upload(db, wang, { day, falls: [t1, t2] }); // t1 again: no duplicate
  assert.equal((await db.query('select count(*)::int as n from public.care_fall_events')).rows[0].n, 2);
  assert.equal((await db.query('select falls from public.care_daily_stats')).rows[0].falls, 2);
  // Too old / in the future: ignored.
  await upload(db, wang, { day, falls: [new Date(Date.now() - 10 * 86400_000).toISOString(), new Date(Date.now() + 86400_000).toISOString()] });
  assert.equal((await db.query('select count(*)::int as n from public.care_fall_events')).rows[0].n, 2);
  // Per-person ceiling of 40 rows.
  await db.query(
    "insert into public.care_fall_events (user_id, at) select $1, now() - (g || ' minutes')::interval - interval '3 days' from generate_series(1, 38) g",
    [wang],
  );
  await upload(db, wang, { day, falls: [new Date(Date.now() - 5_000).toISOString()] });
  assert.equal((await db.query('select count(*)::int as n from public.care_fall_events where user_id = $1', [wang])).rows[0].n, 40);
});

test('am_i_staff: only listed accounts, only their own org', async () => {
  const db = await fresh();
  const a = await call(db, staffA, 'am_i_staff');
  assert.equal(a.staff, true);
  assert.deepEqual(a.orgs, [{ id: orgA, name: '三峽日照' }]);
  assert.equal((await call(db, wang, 'am_i_staff')).staff, false);
  assert.deepEqual((await call(db, wang, 'am_i_staff')).orgs, []);
  // A stopped org no longer counts.
  await db.query('update public.orgs set is_active = false where id = $1', [orgA]);
  assert.equal((await call(db, staffA, 'am_i_staff')).staff, false);
  await fails(db, null, 'am_i_staff', [], /not_signed_in/);
});

test('overview lists only consenting members of that org, and only to its staff', async () => {
  const db = await fresh();
  const day = await taipeiToday(db);
  await share(db, wang);
  await share(db, chen);
  await upload(db, wang, { day, steps: 2400, min: 25 });
  await upload(db, chen, { day, steps: 100, min: 2, falls: [new Date(Date.now() - 120_000).toISOString()] });
  // 林奶奶 uploads nothing (no consent); outsider belongs to another org and consents there.
  await share(db, outsider, orgB);
  await upload(db, outsider, { day });

  const o = await call(db, staffA, 'care_org_overview', [orgA]);
  assert.equal(o.org.name, '三峽日照');
  assert.deepEqual(o.members.map((m) => m.nickname).sort(), ['王阿姨', '陳伯伯']);
  const w = o.members.find((m) => m.nickname === '王阿姨');
  assert.equal(w.today_steps, 2400);
  assert.equal(w.today_active_minutes, 25);
  assert.equal(w.fell_today, false);
  assert.ok(w.last_sync_at);
  const c = o.members.find((m) => m.nickname === '陳伯伯');
  assert.equal(c.fell_today, true);
  assert.ok(c.last_fall_at);
  // The overview carries no raw ids of anything but user_id and no email.
  assert.equal(JSON.stringify(o).includes('@'), false);

  // Not staff of this org: everybody else is refused.
  for (const who of [wang, outsider, staffB]) await fails(db, who, 'care_org_overview', [orgA], /forbidden/);
  await fails(db, null, 'care_org_overview', [orgA], /not_signed_in/);
  await fails(db, staffA, 'care_org_overview', [orgB], /forbidden/);
  await fails(db, staffA, 'care_org_overview', ['10000000-0000-4000-8000-0000000000ff'], /forbidden/);
});

test('withdrawing consent or leaving the org hides the resident at once', async () => {
  const db = await fresh();
  const day = await taipeiToday(db);
  await share(db, wang);
  await upload(db, wang, { day });
  assert.equal((await call(db, staffA, 'care_org_overview', [orgA])).members.length, 1);
  await call(db, staffA, 'care_member_week', [orgA, wang]); // visible

  await share(db, wang, orgA, false);
  assert.equal((await call(db, staffA, 'care_org_overview', [orgA])).members.length, 0);
  await fails(db, staffA, 'care_member_week', [orgA, wang], /not_found/);
  // And the app stops uploading: the server also refuses.
  assert.equal((await upload(db, wang, { day })).reason, 'no_consent');

  await share(db, wang, orgA, true);
  assert.equal((await call(db, staffA, 'care_org_overview', [orgA])).members.length, 1);
  await call(db, wang, 'leave_org', [orgA]);
  assert.equal((await call(db, staffA, 'care_org_overview', [orgA])).members.length, 0);
  await fails(db, staffA, 'care_member_week', [orgA, wang], /not_found/);
  // Rejoining does not bring the old consent back.
  await db.query('insert into public.org_members (org_id, user_id) values ($1, $2)', [orgA, wang]);
  assert.equal((await call(db, staffA, 'care_org_overview', [orgA])).members.length, 0);
});

test('consent to one org does not open the data to another org\'s staff', async () => {
  const db = await fresh();
  const day = await taipeiToday(db);
  await db.query('insert into public.org_members (org_id, user_id, share_with_staff, share_consented_at) values ($1, $2, false, null)', [orgB, wang]);
  await share(db, wang, orgA);
  await upload(db, wang, { day });
  assert.equal((await call(db, staffA, 'care_org_overview', [orgA])).members.length, 1);
  assert.equal((await call(db, staffB, 'care_org_overview', [orgB])).members.length, 0);
  await fails(db, staffB, 'care_member_week', [orgB, wang], /not_found/);
  // Asking through the wrong org's id is the same as not asking at all.
  await fails(db, staffB, 'care_member_week', [orgA, wang], /forbidden/);
});

test('member week: 14 days, last sync, AI line, falls; nothing for non-members', async () => {
  const db = await fresh();
  const day = await taipeiToday(db);
  await share(db, wang);
  await upload(db, wang, { day, steps: 900, min: 9 });
  await db.query(
    "insert into public.care_daily_stats (user_id, day, steps, active_minutes, rhythm, balance, steps_state) values ($1, $2::date - 3, 4000, 40, 'same', 'same', 'same'), ($1, $2::date - 20, 4000, 40, 'same', 'same', 'same')",
    [wang, day],
  );
  await db.query(
    "insert into public.weekly_gait_summaries (user_id, week, status, payload) values ($1, $2::date - 6, 'done', $3::jsonb), ($1, $2::date - 13, 'failed', null)",
    [wang, day, JSON.stringify({ headline: '這週走得比平常多', lines: ['a', 'b', 'c'] })],
  );
  const w = await call(db, staffA, 'care_member_week', [orgA, wang]);
  assert.equal(w.nickname, '王阿姨');
  assert.equal(w.ai_line, '這週走得比平常多');
  assert.equal(w.days.length, 2); // the 20-days-old row is outside the window
  assert.equal(w.days[1].steps, 900);
  assert.ok(w.last_sync_at);
  // Somebody in the org who never consented, a stranger id, a caregiver of another org.
  await fails(db, staffA, 'care_member_week', [orgA, lin], /not_found/);
  await fails(db, staffA, 'care_member_week', [orgA, u(99)], /not_found/);
  await fails(db, staffB, 'care_member_week', [orgA, wang], /forbidden/);
  await fails(db, wang, 'care_member_week', [orgA, wang], /forbidden/);
});

test('rate limit applies to the caregiver calls too', async () => {
  const db = await fresh();
  await db.query('delete from public.friend_rate_buckets');
  let limited = false;
  for (let i = 0; i < 40; i++) {
    try {
      await call(db, staffA, 'am_i_staff', [], { throttle: true });
    } catch (e) {
      assert.match(e.message, /rate_limited/);
      limited = true;
      break;
    }
  }
  assert.equal(limited, true);
});

test('cleanup deletes care data older than 12 months and keeps the rest', async () => {
  const db = await fresh();
  const day = await taipeiToday(db);
  await db.query(
    `insert into public.care_daily_stats (user_id, day, steps, active_minutes, rhythm, balance, steps_state, created_at)
     values ($1, $2::date - 400, 1, 1, 'same', 'same', 'same', now() - interval '13 months'),
            ($1, $2::date - 1, 1, 1, 'same', 'same', 'same', now() - interval '1 month')`,
    [wang, day],
  );
  await db.query("insert into public.care_fall_events (user_id, at, created_at) values ($1, now() - interval '400 days', now() - interval '13 months'), ($1, now(), now())", [wang]);
  await db.query('select public.care_cleanup()');
  assert.equal((await db.query('select count(*)::int as n from public.care_daily_stats')).rows[0].n, 1);
  assert.equal((await db.query('select count(*)::int as n from public.care_fall_events')).rows[0].n, 1);
  // Not callable from the app.
  await db.exec('set role authenticated');
  await assert.rejects(() => db.query('select public.care_cleanup()'), /permission denied/);
  await db.exec('reset role');
});

test('deleting an account deletes its care data and staff rows', async () => {
  const db = await fresh();
  const day = await taipeiToday(db);
  await share(db, wang);
  await upload(db, wang, { day, falls: [new Date(Date.now() - 1000).toISOString()] });
  await db.query('delete from auth.users where id = $1', [wang]);
  // profiles/org_members cascade from profiles; care tables cascade from auth.users directly.
  assert.equal((await db.query('select count(*)::int as n from public.care_daily_stats')).rows[0].n, 0);
  assert.equal((await db.query('select count(*)::int as n from public.care_fall_events')).rows[0].n, 0);
});

test('fall pending shows until a caregiver marks it handled (who and when are kept)', async () => {
  const db = await fresh();
  const day = await taipeiToday(db);
  await share(db, chen);
  const t = new Date(Date.now() - 60_000).toISOString();
  await upload(db, chen, { day, falls: [t] });
  let m = (await call(db, staffA, 'care_org_overview', [orgA])).members[0];
  assert.equal(m.fall_pending, true);
  // Only that org's staff, only for a consenting member.
  await fails(db, staffB, 'care_fall_handle', [orgA, chen], /forbidden/);
  await fails(db, wang, 'care_fall_handle', [orgA, chen], /forbidden/);
  await fails(db, staffA, 'care_fall_handle', [orgA, lin], /not_found/);
  assert.equal((await call(db, staffA, 'care_fall_handle', [orgA, chen])).handled, 1);
  m = (await call(db, staffA, 'care_org_overview', [orgA])).members[0];
  assert.equal(m.fall_pending, false);
  const ev = (await db.query('select handled_by, handled_at from public.care_fall_events')).rows[0];
  assert.equal(ev.handled_by, staffA);
  assert.ok(ev.handled_at);
  // The phone sends the same fall again: it stays handled. Pressing twice is fine.
  await upload(db, chen, { day, falls: [t] });
  assert.equal((await call(db, staffA, 'care_org_overview', [orgA])).members[0].fall_pending, false);
  assert.equal((await call(db, staffA, 'care_fall_handle', [orgA, chen])).handled, 0);
  // A new fall is pending again.
  await upload(db, chen, { day, falls: [new Date(Date.now() - 5_000).toISOString()] });
  assert.equal((await call(db, staffA, 'care_org_overview', [orgA])).members[0].fall_pending, true);
  // Withdrawing consent hides it from the caregiver.
  await share(db, chen, orgA, false);
  assert.equal((await call(db, staffA, 'care_org_overview', [orgA])).members.length, 0);
});

test('active_increased_at moves only when walking minutes grow; worse_weeks counts back from this week', async () => {
  const db = await fresh();
  const day = await taipeiToday(db);
  await share(db, wang);
  await upload(db, wang, { day, min: 10 });
  const first = (await db.query('select active_increased_at from public.care_daily_stats')).rows[0].active_increased_at;
  assert.ok(first);
  await db.query("update public.care_daily_stats set active_increased_at = now() - interval '1 hour'");
  await upload(db, wang, { day, min: 10 }); // same minutes
  const same = (await db.query("select active_increased_at < now() - interval '30 minutes' as old from public.care_daily_stats")).rows[0].old;
  assert.equal(same, true);
  await upload(db, wang, { day, min: 12 });
  const grew = (await db.query("select active_increased_at > now() - interval '1 minute' as fresh from public.care_daily_stats")).rows[0].fresh;
  assert.equal(grew, true);

  // This week's and the two before: worse. Three weeks back: fine.
  await db.query('delete from public.care_daily_stats');
  await db.query(
    `insert into public.care_daily_stats (user_id, day, steps, active_minutes, rhythm, balance, steps_state)
     select $1, (date_trunc('week', $2::date) - (k * 7 || ' days')::interval)::date + 1, 100, 5,
            case when k <= 2 then 'worse' else 'same' end, 'same', 'same'
     from generate_series(0, 4) k`,
    [wang, day],
  );
  const m = (await call(db, staffA, 'care_org_overview', [orgA])).members[0];
  assert.equal(m.worse_weeks, 3);
});
