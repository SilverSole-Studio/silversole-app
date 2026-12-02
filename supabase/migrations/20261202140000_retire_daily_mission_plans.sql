-- supabase/migrations/20261202140000_retire_daily_mission_plans.sql
--
-- 2026-12-02 每日任務改由手機上的 AI 教練排（弱項判別→配遊戲），不再用語言模型挑任務：
-- App 不再呼叫 daily-missions 函式，這張表用不到了（正式庫已套用時表內 0 列）。
-- 12 個月自動刪除改成只清 weekly_gait_summaries。
-- daily-missions 函式在正式庫已換成只回 {mode:'fallback',reason:'retired'} 的空殼（連接器不能刪函式），
-- 有空到 Supabase 後台刪掉即可。

create or replace function public.ai_text_cleanup()
returns void
language sql
security definer
set search_path = public, pg_temp
as $$
  delete from public.weekly_gait_summaries
   where created_at < now() - interval '12 months';
$$;
revoke all on function public.ai_text_cleanup() from public, anon, authenticated;
drop table if exists public.daily_mission_plans;
