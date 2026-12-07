-- supabase/migrations/20261208120000_aa_room_no_health_answers.sql
--
-- 銀足樂齡：手機報到不再收「報到三題」（今天有沒有不舒服、有沒有吃藥、最近有沒有跌倒）。
--
-- 為什麼：2026-12-07 參加者同意書改成 v1.4-draft，不再記錄身體狀況；誰適合坐著參加，
--   改成上課前據點口頭告訴帶課人員，不寫進系統。網頁課程（games/aa）同步拿掉三題，
--   手機報到表單不再送 answers、平板同步的參加者列也不再帶 answers。
-- 改了什麼：
--   1. aa_room_join：p_form 的 answers 改成選填。舊版手機（瀏覽器快取的舊頁面）還會送三題，
--      格式照舊驗（三個都要有、值是 yes／no，多餘 key 拒絕），但一律不存，寫進去的是空物件。
--   2. 既有房間裡暫存的三題答案清成空物件（房間本來就 6 小時過期刪除，這裡是提早清）。
--   aa_participants 不用改：answers 本來就可以不帶（null），reasons 可以是空陣列。
--   之前已經收的 aa_participants.answers 是 v1.3 同意書下收的，這支不動；要不要清另外決定。
-- 部署順序：先套這支，再上網頁課程的新版。這支跟舊版網頁相容（舊版照樣送 answers 也收得下）。
-- 權限：create or replace 保留原本的 grant（anon、authenticated 可執行），不另外改。

create or replace function public.aa_room_join(p_code text, p_form jsonb)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_rid uuid;
  v_room public.aa_rooms;
  v_sub uuid;
  v_seat text;
begin
  if not public.aa_room_take('join:ip:' || public.aa_room_ip(), 60, 1, 1) then
    return public.aa_err('rate_limited');
  end if;
  if p_code is null or p_code !~ '^[0-9a-f]{32}$'
     or p_form is null or jsonb_typeof(p_form) <> 'object' then
    return public.aa_err('invalid');
  end if;
  if char_length(p_form::text) > 2000 then
    return public.aa_err('invalid');
  end if;
  -- 表單白名單與型別：四個 key 都要有、不准多。
  if not public.aa_keys_ok(p_form, array['submit_id', 'answers', 'choices', 'relation'])
     or not (p_form ? 'submit_id' and p_form ? 'choices' and p_form ? 'relation') then
    return public.aa_err('invalid');
  end if;
  v_sub := public.aa_uuid(p_form, 'submit_id');
  if v_sub is null then
    return public.aa_err('invalid');
  end if;
  -- answers 選填（2026-12-07 起新版手機不送）。舊版快取的頁面還會送，照舊驗格式，但不存。
  if p_form ? 'answers' and (
     not public.aa_keys_ok(p_form -> 'answers', array['unwell', 'meds', 'fell'])
     or (select count(*) from jsonb_object_keys(p_form -> 'answers')) <> 3
     or exists (
       select 1 from jsonb_each(p_form -> 'answers') a
       where jsonb_typeof(a.value) <> 'string' or (a.value #>> '{}') not in ('yes', 'no')
     )) then
    return public.aa_err('invalid');
  end if;
  if not public.aa_keys_ok(p_form -> 'choices', array['measure', 'camera', 'portrait', 'research'])
     or (select count(*) from jsonb_object_keys(p_form -> 'choices')) <> 4
     or exists (
       select 1 from jsonb_each(p_form -> 'choices') c
       where jsonb_typeof(c.value) <> 'boolean'
     ) then
    return public.aa_err('invalid');
  end if;
  if jsonb_typeof(p_form -> 'relation') is distinct from 'string'
     or (p_form ->> 'relation') not in ('', '配偶', '子女', '其他家屬', '法定代理人或輔助人') then
    return public.aa_err('invalid');
  end if;

  select r.id into v_rid from public.aa_rooms r where r.code = p_code;
  if not found then
    return public.aa_err('invalid');
  end if;
  if not public.aa_room_take('join:room:' || v_rid::text, 60, 1, 1) then
    return public.aa_err('rate_limited');
  end if;

  -- 鎖房間列：挑座位與寫入在同一把鎖裡。房間可能在上一步到這裡之間被平板刪掉。
  select * into v_room from public.aa_rooms r where r.id = v_rid for update;
  if not found then
    return public.aa_err('closed');
  end if;
  -- 同一份重送：回原本的座位。
  select e.seat into v_seat
  from public.aa_room_entries e
  where e.room_id = v_room.id and e.submit_id = v_sub;
  if found then
    return jsonb_build_object('ok', true, 'seat', v_seat);
  end if;
  if v_room.closed or v_room.expires_at <= now() then
    return public.aa_err('closed');
  end if;
  select s into v_seat
  from unnest(v_room.seats) s
  where s <> all (v_room.held)
    and not exists (
      select 1 from public.aa_room_entries e where e.room_id = v_room.id and e.seat = s
    )
  order by random()
  limit 1;
  if v_seat is null then
    return public.aa_err('closed');
  end if;
  begin
    insert into public.aa_room_entries (room_id, seat, submit_id, answers, choices, relation)
    values (v_room.id, v_seat, v_sub, '{}'::jsonb, p_form -> 'choices', p_form ->> 'relation');
  exception when others then
    return public.aa_err('invalid');
  end;
  return jsonb_build_object('ok', true, 'seat', v_seat);
end
$$;

update public.aa_room_entries set answers = '{}'::jsonb where answers <> '{}'::jsonb;
