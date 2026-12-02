-- supabase/migrations/20261202150000_care_station.sql
--
-- 「銀足照護站」第一版（2026-12-02）：長照機構的照服員看住民的每日走路彙總。
--
-- *** 狀態：2026-12-02 已套用東京正式庫（user 同意；MCP apply_migration 名稱 care_station）。 ***
-- 接在 20261019120000_friends.sql、20261026120000_friends_rpc_abuse.sql（orgs、org_members、
-- friends_me、friends_uid、friends_lock_user、friends_today）與 20261202120000_weekly_gait_summaries.sql
-- （AI 週報那一句）後面。
--
-- 做什麼：
--   1. 住民加入機構時可以勾「分享我的走路紀錄給這個機構的照服員」（預設不分享，可隨時取消）。
--   2. App 只在「有任一機構同意」時，每約 15 分鐘把「今天」的彙總傳上來（同一天 upsert）。
--   3. 照服員（org_staff 名單）打開「銀足照護站」，只看得到「有同意、還在機構裡」的人。
--
-- 傳什麼（最少量）：日期、步數、走動分鐘、步頻／平衡／步數三個狀態詞、最後同步時間、
--   可能跌倒的時間點。不傳原始壓力資料、不傳姓名（暱稱取自好友系統的暱稱）。
--
-- 原則（RPC 濫用自查）：一律假設對方拿自己的 token 直接打 API、並發、開分身。
--   - 新表全部開 RLS、沒有任何政策、收回 anon 與 authenticated 的權限；只走 security definer RPC，
--     search_path 固定為空字串。
--   - 每支 RPC 第一行 friends_me()／friends_uid()：登入＋每人限流（token bucket，同一人的呼叫排隊）。
--   - 住民端上傳：先鎖「這個人」，再檢查有沒有同意、欄位範圍、日期範圍、每天跌倒筆數上限，
--     同一天只有一列（upsert），步數與走動分鐘只增不減（重灌 App、本機歸零也不會把伺服器上的洗小）。
--   - 照服員端：每支都先驗「是這個機構的 staff」，再驗「那個人有同意、還在這個機構」。
--     查不到與沒權限一律回同一種錯（not_found），不讓人探某個 user_id 存不存在。
--   - 撤銷同意或退出機構：org_members 那一列的旗標改掉或整列刪掉，照服員端的查詢立刻查不到
--     （每次都是現場 join org_members，沒有快取）。
--   - 資料表裡的資料照 AI 週報保留 12 個月，之後由 care_cleanup() 每天刪掉。
--
-- 回傳慣例：上傳與設定回 {ok:true,...}／{ok:false,reason}（不 raise，限流與計數才不會回滾）；
--   照服員端查詢無權限時 raise 'forbidden'／'not_found'（跟好友系統的 get_org_members 一樣）。

begin;

-- ── 表 ──────────────────────────────────────────────────────────────────

-- 照服員名單。先由我們用 SQL 加人（supabase/README.md「怎麼把帳號設為某機構照服員」），
-- 不做申請流程。manager 保留給之後（第一版與 caregiver 看到的一樣）。
create table public.org_staff (
  org_id uuid not null references public.orgs (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  role text not null default 'caregiver' check (role in ('caregiver', 'manager')),
  created_at timestamptz not null default now(),
  primary key (org_id, user_id)
);
create index org_staff_user_idx on public.org_staff (user_id);

-- 同意旗標放在 org_members：一列就是「這個人在這個機構」，退出（刪列）旗標就一起沒了，
-- 不會留下「已退出卻還標著同意」的孤兒。每個機構各自同意（加入 3 個機構可以只分享給其中一個）。
alter table public.org_members
  add column share_with_staff boolean not null default false,
  add column share_consented_at timestamptz,
  add constraint org_members_share_consent_time
    check (share_with_staff = (share_consented_at is not null));

-- 每人每天一列。只存彙總，不存原始資料。
create table public.care_daily_stats (
  user_id uuid not null references auth.users (id) on delete cascade,
  day date not null,
  steps integer not null check (steps between 0 and 100000),
  active_minutes integer not null check (active_minutes between 0 and 1440),
  -- 與 weekly_gait_summaries 同一套狀態詞（App 的 SummaryState.wire）。
  rhythm text not null check (rhythm in ('better', 'same', 'worse', 'pending', 'one_foot')),
  balance text not null check (balance in ('better', 'same', 'worse', 'pending', 'one_foot')),
  steps_state text not null check (steps_state in ('better', 'same', 'worse', 'pending', 'one_foot')),
  last_sync_at timestamptz not null default now(),
  falls integer not null default 0 check (falls between 0 and 20),
  -- 走動分鐘上一次「變多」的時間：App 用它判斷「現在在走動」（最近一次上傳比前一次多）。
  active_increased_at timestamptz,
  created_at timestamptz not null default now(),
  primary key (user_id, day)
);
create index care_daily_stats_created_idx on public.care_daily_stats (created_at);

-- 可能跌倒的時間點（App 的跌倒判斷：鞋墊傾斜 70 度撐 3 秒、而且有人踩著）。
-- 這是「可能跌倒」的提示，不是醫療判定。
create table public.care_fall_events (
  user_id uuid not null references auth.users (id) on delete cascade,
  at timestamptz not null,
  -- 照服員按「已前往處理」：誰、何時。處理後首頁的紅色卡片收起（資料仍保留 12 個月）。
  handled_by uuid references auth.users (id) on delete set null,
  handled_at timestamptz,
  created_at timestamptz not null default now(),
  primary key (user_id, at),
  check ((handled_by is null) or (handled_at is not null))
);
create index care_fall_events_created_idx on public.care_fall_events (created_at);

alter table public.org_staff enable row level security;
alter table public.care_daily_stats enable row level security;
alter table public.care_fall_events enable row level security;
-- 刻意不建立任何 policy：一般登入者完全讀不到、寫不到。

revoke all on public.org_staff, public.care_daily_stats, public.care_fall_events
  from anon, authenticated;

-- org_members 本來就只開 select 給自己那列；旗標只能走 care_set_share 改。
-- （沒有 update／insert 政策，也沒有 update 權限。）

-- ── 內部小工具 ──────────────────────────────────────────────────────────

-- 這個人是不是這個（還在營運的）機構的照服員。
create function public.care_is_staff(p_user uuid, p_org uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.org_staff s
    join public.orgs o on o.id = s.org_id and o.is_active
    where s.user_id = p_user and s.org_id = p_org
  )
$$;

-- 這個住民現在有沒有任何一個機構同意分享。
create function public.care_has_consent(p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.org_members m
    join public.orgs o on o.id = m.org_id and o.is_active
    where m.user_id = p_user and m.share_with_staff
  )
$$;

create function public.care_state_ok(p text)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select p in ('better', 'same', 'worse', 'pending', 'one_foot')
$$;

-- ── 住民端 ──────────────────────────────────────────────────────────────

-- 加入機構後（或之後在機構頁）開關「分享給這個機構的照服員」。
-- 只有這個機構的成員能改自己那一列。家屬代理操作＝同一個帳號走同一個流程。
create function public.care_set_share(p_org_id uuid, p_share boolean)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_me uuid := public.friends_me();
  v_n integer;
begin
  if p_share is null then
    return jsonb_build_object('ok', false, 'reason', 'invalid');
  end if;
  perform public.friends_lock_user(v_me);
  update public.org_members m
  set share_with_staff = p_share,
      -- 已經同意的再按一次「同意」不改時間；取消就清掉。
      share_consented_at = case
        when not p_share then null
        else coalesce(m.share_consented_at, now())
      end
  from public.orgs o
  where m.org_id = p_org_id
    and m.user_id = v_me
    and o.id = m.org_id and o.is_active;
  get diagnostics v_n = row_count;
  if v_n = 0 then
    return jsonb_build_object('ok', false, 'reason', 'not_member');
  end if;
  return jsonb_build_object('ok', true, 'share', p_share);
end
$$;

-- 我在哪些機構、各自有沒有分享。App 的機構頁與「要不要開始上傳」都看這支。
create function public.care_my_shares()
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_me uuid := public.friends_me();
begin
  return coalesce((
    select jsonb_agg(
      jsonb_build_object('org_id', m.org_id, 'share', m.share_with_staff)
      order by m.joined_at
    )
    from public.org_members m
    join public.orgs o on o.id = m.org_id and o.is_active
    where m.user_id = v_me
  ), '[]'::jsonb);
end
$$;

-- 上傳「今天」的彙總。沒有任何機構同意就一個字也不存。
--   p_day：台灣日期，只收前天到明天（手機時區或跨日的誤差；不給回填一個月前的）。
--   p_fall_times：這一天內偵測到的可能跌倒時間，最多 10 個，只收最近 48 小時內的。
-- 步數、走動分鐘只增不減（greatest）；狀態詞取最新的。
create function public.care_upload_daily(
  p_day date,
  p_steps integer,
  p_active_minutes integer,
  p_rhythm text,
  p_balance text,
  p_steps_state text,
  p_fall_times timestamptz[] default '{}'
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_me uuid := public.friends_me();
  v_today date := public.friends_today();
  v_falls integer;
begin
  if p_day is null or p_steps is null or p_active_minutes is null
     or p_day < v_today - 2 or p_day > v_today + 1
     or p_steps not between 0 and 100000
     or p_active_minutes not between 0 and 1440
     or not public.care_state_ok(p_rhythm)
     or not public.care_state_ok(p_balance)
     or not public.care_state_ok(p_steps_state)
     or coalesce(cardinality(p_fall_times), 0) > 10 then
    return jsonb_build_object('ok', false, 'reason', 'invalid');
  end if;

  -- 先鎖人：同一個人同時送兩份，排隊一份一份處理。
  perform public.friends_lock_user(v_me);

  if not public.care_has_consent(v_me) then
    return jsonb_build_object('ok', false, 'reason', 'no_consent');
  end if;

  -- 每人最多 40 筆跌倒紀錄在庫（約 12 個月內不可能有人真的到這個數；防灌水）。
  if p_fall_times is not null then
    insert into public.care_fall_events (user_id, at)
    select v_me, t
    from unnest(p_fall_times) as t
    where t is not null
      and t >= now() - interval '48 hours'
      and t <= now() + interval '5 minutes'
      and (select count(*) from public.care_fall_events where user_id = v_me) < 40
    on conflict do nothing;
  end if;

  -- 這一天（台灣日期）已有幾筆可能跌倒，封頂 20。
  select least(20, count(*)) into v_falls
  from public.care_fall_events e
  where e.user_id = v_me
    and (e.at at time zone 'Asia/Taipei')::date = p_day;

  insert into public.care_daily_stats as d
    (user_id, day, steps, active_minutes, rhythm, balance, steps_state, last_sync_at, falls,
     active_increased_at)
  values
    (v_me, p_day, p_steps, p_active_minutes, p_rhythm, p_balance, p_steps_state, now(), v_falls,
     case when p_active_minutes > 0 then now() end)
  on conflict (user_id, day) do update
  set steps = greatest(d.steps, excluded.steps),
      active_minutes = greatest(d.active_minutes, excluded.active_minutes),
      active_increased_at = case
        when excluded.active_minutes > d.active_minutes then now()
        else d.active_increased_at
      end,
      rhythm = excluded.rhythm,
      balance = excluded.balance,
      steps_state = excluded.steps_state,
      last_sync_at = excluded.last_sync_at,
      falls = greatest(d.falls, excluded.falls);

  return jsonb_build_object('ok', true);
end
$$;

-- ── 照服員端 ────────────────────────────────────────────────────────────

-- 我是不是某機構的照服員；App 用它決定「我的」頁要不要出現入口。
-- 回 {staff: bool, orgs: [{id, name}]}。
create function public.am_i_staff()
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_me uuid := public.friends_uid();
  v_orgs jsonb;
begin
  select coalesce(jsonb_agg(
           jsonb_build_object('id', o.id, 'name', o.name) order by o.name
         ), '[]'::jsonb)
    into v_orgs
  from public.org_staff s
  join public.orgs o on o.id = s.org_id and o.is_active
  where s.user_id = v_me;
  return jsonb_build_object('staff', jsonb_array_length(v_orgs) > 0, 'orgs', v_orgs);
end
$$;

-- 機構總覽：只含「有同意、還在這個機構」的成員（最多 300 人）。
-- 每人一列：暱稱、今天步數／走動分鐘、最後同步時間、今天有無可能跌倒，
-- 以及本週與上週「有資料的那幾天的日平均」（App 用它排序與上色）。
-- 週一為一週的開始（台灣日期）。本週平均只算到今天為止有資料的天數。
create function public.care_org_overview(p_org_id uuid)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_me uuid := public.friends_uid();
  v_today date := public.friends_today();
  v_this_monday date := public.friends_today() - (extract(isodow from public.friends_today())::integer - 1);
  v_org jsonb;
begin
  if not public.care_is_staff(v_me, p_org_id) then
    raise exception 'forbidden';
  end if;
  select jsonb_build_object('id', o.id, 'name', o.name) into v_org
  from public.orgs o where o.id = p_org_id;

  return jsonb_build_object(
    'org', v_org,
    'today', v_today,
    'members', coalesce((
      select jsonb_agg(row_json order by sort_name)
      from (
        select
          coalesce(p.nickname, '銀足朋友') as sort_name,
          jsonb_build_object(
            'user_id', m.user_id,
            'nickname', coalesce(p.nickname, '銀足朋友'),
            'today_steps', t.steps,
            'today_active_minutes', t.active_minutes,
            'last_sync_at', l.last_sync_at,
            'fell_today', coalesce(t.falls, 0) > 0,
            -- 還沒按「已前往處理」的可能跌倒（24 小時內）：首頁紅色卡片。
            'fall_pending', f.last_fall_at is not null,
            'last_fall_at', f.last_fall_at,
            'active_increased_at', t.active_increased_at,
            'worse_weeks', ww.n,
            'rhythm', l.rhythm,
            'balance', l.balance,
            'steps_state', l.steps_state,
            'this_days', w.this_days,
            'last_days', w.last_days,
            'this_avg_active_minutes', w.this_avg_min,
            'last_avg_active_minutes', w.last_avg_min,
            'this_avg_steps', w.this_avg_steps,
            'last_avg_steps', w.last_avg_steps
          ) as row_json
        from public.org_members m
        join public.profiles p on p.user_id = m.user_id
        left join public.care_daily_stats t
          on t.user_id = m.user_id and t.day = v_today
        left join lateral (
          select s.last_sync_at, s.rhythm, s.balance, s.steps_state
          from public.care_daily_stats s
          where s.user_id = m.user_id and s.day >= v_today - 14
          order by s.day desc
          limit 1
        ) l on true
        left join lateral (
          select max(e.at) as last_fall_at
          from public.care_fall_events e
          where e.user_id = m.user_id and e.at >= now() - interval '24 hours'
            and e.handled_at is null
        ) f on true
        -- 「已 N 週」：從本週往回數，連續幾週有一半以上的紀錄日有任何一項狀態詞是「變差」。
        left join lateral (
          select coalesce(min(w.k) filter (where not w.is_worse), 12)::integer as n
          from (
            select g.k,
                   coalesce((
                     select count(*) filter (where 'worse' in (s.rhythm, s.balance, s.steps_state)) * 2
                              >= count(*) and count(*) > 0
                     from public.care_daily_stats s
                     where s.user_id = m.user_id
                       and s.day >= v_this_monday - 7 * g.k
                       and s.day < v_this_monday - 7 * g.k + 7
                   ), false) as is_worse
            from generate_series(0, 11) as g(k)
          ) w
        ) ww on true
        left join lateral (
          select
            count(*) filter (where s.day >= v_this_monday) as this_days,
            count(*) filter (where s.day < v_this_monday) as last_days,
            round(avg(s.active_minutes) filter (where s.day >= v_this_monday), 1) as this_avg_min,
            round(avg(s.active_minutes) filter (where s.day < v_this_monday), 1) as last_avg_min,
            round(avg(s.steps) filter (where s.day >= v_this_monday), 0) as this_avg_steps,
            round(avg(s.steps) filter (where s.day < v_this_monday), 0) as last_avg_steps
          from public.care_daily_stats s
          where s.user_id = m.user_id
            and s.day >= v_this_monday - 7 and s.day <= v_today
        ) w on true
        where m.org_id = p_org_id
          and m.share_with_staff
        order by coalesce(p.nickname, '銀足朋友')
        limit 300
      ) q
    ), '[]'::jsonb)
  );
end
$$;

-- 單一住民：近 14 天每日（只回有資料的天）＋最後同步＋最新一句 AI 週報。
-- 不是這個機構的 staff、或這個人沒同意／不在這個機構：一律 not_found／forbidden。
create function public.care_member_week(p_org_id uuid, p_user_id uuid)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_me uuid := public.friends_uid();
  v_today date := public.friends_today();
  v_ai text;
  v_name text;
begin
  if not public.care_is_staff(v_me, p_org_id) then
    raise exception 'forbidden';
  end if;
  select coalesce(p.nickname, '銀足朋友') into v_name
  from public.org_members m
  join public.profiles p on p.user_id = m.user_id
  where m.org_id = p_org_id and m.user_id = p_user_id and m.share_with_staff;
  if v_name is null then
    raise exception 'not_found';
  end if;

  -- AI 週報只回那一句（headline），而且只回寫好、通過安全檢查的（status done）。
  select g.payload ->> 'headline' into v_ai
  from public.weekly_gait_summaries g
  where g.user_id = p_user_id and g.status = 'done'
    and g.week >= v_today - 14
  order by g.week desc
  limit 1;

  return jsonb_build_object(
    'user_id', p_user_id,
    'nickname', v_name,
    'today', v_today,
    'ai_line', v_ai,
    'last_sync_at', (
      select max(s.last_sync_at) from public.care_daily_stats s
      where s.user_id = p_user_id and s.day >= v_today - 14
    ),
    'falls', coalesce((
      select jsonb_agg(e.at order by e.at desc)
      from public.care_fall_events e
      where e.user_id = p_user_id and e.at >= now() - interval '14 days'
    ), '[]'::jsonb),
    'days', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'day', s.day,
          'steps', s.steps,
          'active_minutes', s.active_minutes,
          'rhythm', s.rhythm,
          'balance', s.balance,
          'steps_state', s.steps_state,
          'falls', s.falls
        ) order by s.day
      )
      from public.care_daily_stats s
      where s.user_id = p_user_id and s.day > v_today - 14 and s.day <= v_today
    ), '[]'::jsonb)
  );
end
$$;

-- 照服員按「已前往處理」：把這位住民 24 小時內還沒處理的可能跌倒標成已處理（記處理人與時間）。
-- 沒有要處理的也回成功（兩位照服員同時按不會報錯）。
create function public.care_fall_handle(p_org_id uuid, p_user_id uuid)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_me uuid := public.friends_uid();
  v_n integer;
begin
  if not public.care_is_staff(v_me, p_org_id) then
    raise exception 'forbidden';
  end if;
  if not exists (
    select 1 from public.org_members m
    where m.org_id = p_org_id and m.user_id = p_user_id and m.share_with_staff
  ) then
    raise exception 'not_found';
  end if;
  update public.care_fall_events e
  set handled_by = v_me, handled_at = now()
  where e.user_id = p_user_id and e.handled_at is null
    and e.at >= now() - interval '24 hours';
  get diagnostics v_n = row_count;
  return jsonb_build_object('ok', true, 'handled', v_n);
end
$$;

-- ── 清理：照 AI 週報，資料保留 12 個月 ──────────────────────────────────
-- 做法照 20261202130000_ai_text_retention.sql：只開給資料庫擁有者的函式＋pg_cron 每天一次
-- （台灣時間 04:20＝UTC 20:20，接在 ai_text_cleanup 後面）。重跑不會重複排程。

create extension if not exists pg_cron;

create function public.care_cleanup()
returns void
language sql
security definer
set search_path = public, pg_temp
as $$
  delete from public.care_daily_stats
   where created_at < now() - interval '12 months';
  delete from public.care_fall_events
   where created_at < now() - interval '12 months';
$$;

revoke all on function public.care_cleanup() from public, anon, authenticated;

select cron.schedule(
  'silversole-care-cleanup',
  '20 20 * * *',
  $$select public.care_cleanup()$$
);

-- ── 執行權 ──────────────────────────────────────────────────────────────

revoke execute on function
  public.care_is_staff(uuid, uuid),
  public.care_has_consent(uuid),
  public.care_state_ok(text),
  public.care_set_share(uuid, boolean),
  public.care_my_shares(),
  public.care_upload_daily(date, integer, integer, text, text, text, timestamptz[]),
  public.am_i_staff(),
  public.care_org_overview(uuid),
  public.care_member_week(uuid, uuid),
  public.care_fall_handle(uuid, uuid)
from public, anon, authenticated;

grant execute on function
  public.care_set_share(uuid, boolean),
  public.care_my_shares(),
  public.care_upload_daily(date, integer, integer, text, text, text, timestamptz[]),
  public.am_i_staff(),
  public.care_org_overview(uuid),
  public.care_member_week(uuid, uuid),
  public.care_fall_handle(uuid, uuid)
to authenticated;

commit;
