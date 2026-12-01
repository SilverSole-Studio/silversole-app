-- supabase/migrations/20261202120000_weekly_gait_summaries.sql
--
-- 步態頁「AI 一句話週報」（Edge Function `weekly-gait-summary`）用的表：一人一週一列。
--
-- 為什麼要有這張表：保證一個人一週最多一次 Claude 對話。函式先「搶位」
-- （insert ... on conflict do nothing），搶到的才呼叫 Claude，沒搶到的讀這一列：
-- 寫好了就回同一份文字，還在處理或失敗了就回備援（App 端顯示備援句）。
-- 並發請求也一樣，因為搶位靠主鍵，不靠先查再寫。跟 daily_mission_plans 同一個做法。
--
-- 裡面只存 Claude 寫好、並通過安全檢查的文字（payload：headline 與三行 lines），
-- 不存 App 送來的狀態詞、步數、步頻等原始數字。
--
-- 只有 service role（Edge Function）會讀寫：開 RLS、不給任何政策，
-- 並收回 anon、authenticated 的所有權限。
--
-- 還沒套用到正式庫；套用前要先問 user。

begin;

create table public.weekly_gait_summaries (
  user_id    uuid not null references auth.users (id) on delete cascade,
  week       date not null,
  status     text not null check (status in ('pending', 'done', 'failed')),
  payload    jsonb,
  created_at timestamptz not null default now(),
  primary key (user_id, week)
);

-- 函式算「全站今天已經幾列」用的。
create index weekly_gait_summaries_created_at_idx
  on public.weekly_gait_summaries (created_at);

alter table public.weekly_gait_summaries enable row level security;
-- 刻意不建立任何 policy：一般登入者完全讀不到、寫不到。

revoke all on table public.weekly_gait_summaries from anon, authenticated;

commit;
