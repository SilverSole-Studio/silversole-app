-- supabase/migrations/20261202130000_ai_text_retention.sql
--
-- *** 套正式庫前要先問 user。 ***
-- AI 產生的文字只留 12 個月（2026-12-02）：每天自動刪掉 daily_mission_plans（每日任務 AI 版）
-- 與 weekly_gait_summaries（步態頁 AI 一句話週報）裡 created_at 早於 12 個月的列。
-- 做法照 20261104130000_cleanup_cron.sql：一支只開給資料庫擁有者的函式，加上 pg_cron 每天排程一次
-- （台灣時間 04:10＝UTC 20:10，接在另外兩支清理後面）。兩張表的 created_at 都已有索引。
-- 重跑這支不會重複排程：cron.schedule 同名工作會覆蓋。
-- 接在 20261101130000_daily_mission_plans.sql 與 20261202120000_weekly_gait_summaries.sql 後面。

create extension if not exists pg_cron;

create or replace function public.ai_text_cleanup()
returns void
language sql
security definer
set search_path = public, pg_temp
as $$
  delete from public.daily_mission_plans
   where created_at < now() - interval '12 months';
  delete from public.weekly_gait_summaries
   where created_at < now() - interval '12 months';
$$;

revoke all on function public.ai_text_cleanup() from public, anon, authenticated;

select cron.schedule(
  'silversole-ai-text-cleanup',
  '10 20 * * *',
  $$select public.ai_text_cleanup()$$
);
