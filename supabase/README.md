<!-- supabase/README.md -->
# supabase：銀足的伺服器端（好友系統）

> **`functions/daily-missions/` 與 `migrations/20261101130000_daily_mission_plans.sql`（含 tests）：12/2 起 App 不再呼叫；正式庫已換成空殼（回 retired）、`daily_mission_plans` 表已刪（migration 20261202140000），後台有空把函式刪掉即可。** 每日任務改由 App 在手機上用 AI 教練（`planByRules`）排，不再送資料給 LLM；正式庫那支由主視窗處理，這裡先不刪檔。下面表格裡「每日任務 AI 版」的說明與 `AI_MISSIONS` 開關現在只剩週報在用。

**狀態：2026-10-27 已套用到正式庫（SilverSole，`buvdyjzxeojpuiqeyteh`）**：兩支 migration 都已套用，Edge Function `delete-account` 也已部署。這次跳過了下面「套用順序」的第 2–4 步（先在 Supabase 分支實測），原因是正式版 App 已經在呼叫這些表，不套的話好友功能本來就是壞的；實機實測改在 TestFlight 做。套用前跑過「套用前比對」：沒有撞名，本機測試 60/60 通過。正式庫沒有 `supabase_migrations` 紀錄表，這兩支是用 `supabase db query -f` 直接執行的。之後的 migration 一樣要先問 user。

**`devices` 的 SELECT 政策是 `true`（任何登入者都讀得到所有裝置的電量與心跳時間），且 `user_devices` 任何人都能替自己綁別人的 device_id：** `20261101120000_devices_rls.sql` 修了這兩個洞（只讀自己綁定的裝置、拿掉直接 INSERT 綁定）。**2026-10-31 已套用到正式庫**（user 同意；先在正式庫交易裡試跑、確認一般登入者看得到的裝置從 4 台變 0 台後還原，再用 apply_migration 套上，migration 名稱 `devices_rls`）。

規格：動域科技總倉庫 `02_產品/鞋墊_SilverSole/_好友系統規格書_2026-10-18.md` 第 7、8、10 節。
App 端：`lib/core/friends/supabase_friends_repository.dart`（`friends_provider.dart` 已經改接它）。

## 檔案

| 檔案 | 內容 |
|---|---|
| `migrations/20261019120000_friends.sql` | 9 張表（profiles、friendships、friend_requests、blocks、qr_tokens、orgs、org_members、profile_reports、friend_daily_limits）、RLS、規格 8.1 與 8.2 的函式、私有 bucket `avatars` 與它的 storage 政策、執行權 |
| `tests/supabase_stubs.sql` | **只給本機測試用**：auth、storage、角色的最小替身，加上 Supabase 的預設權限。正式庫已經有這些東西，不能套上去 |
| `migrations/20261026120000_friends_rpc_abuse.sql` | 修 2026-10-26 技術長藍隊核查的 8 類 RPC 濫用（見下面「RPC 濫用修正」）。接在上一支後面，兩支要一起套 |
| `migrations/20261031120000_game_saves.sql` | H5 遊戲雲端存檔（2026-10-31）：表 `game_saves`、`game_save_load()`、`game_save_store(rev, data)`；只走 RPC、256 KB 上限、每人限流、rev 比對。測試：`npm run test:saves`、`npm run test:saves-concurrency`。**還沒套用**，要先問 user |
| `migrations/20261101120000_devices_rls.sql` | 補 `devices`、`user_devices` 的 RLS：`devices` 改成只讀得到自己綁定的裝置，拿掉 `user_devices` 的 INSERT 政策（防止替自己綁別人的 device_id 來讀電量、位置、足壓紀錄）。不用改 App。**2026-10-31 已套用**（`devices_rls`） |
| `tests/devices_rls_test.mjs` | 11 個案例：只讀自己的裝置、不能直接綁定、heartbeat（service role）照常更新、anon 讀不到；另有一個在「不套這支」的版本證明洞存在。stubs 末段重建了正式庫原本的兩張表與寬鬆政策。`npm run test:devices` |
| `migrations/20261101130000_daily_mission_plans.sql` | 每日任務 AI 版的表 `daily_mission_plans`（一人一天一列：`status` pending／done／failed、`payload`＝Claude 寫好的文字）。開 RLS、不給任何政策、收回 anon 與 authenticated 的權限，只有 service role 讀寫。**還沒套用**，要先問 user |
| `functions/daily-missions/` | Edge Function，用 Claude Haiku 5.5 為每日任務寫一句鼓勵話與每個任務的理由。`logic.ts`（純函式，不 import 任何東西：欄位驗證、prompt、輸出驗證、既有列的判斷）、`index.ts`（Deno，只做驗身分、讀列／搶位／接手、呼叫 Claude）、`logic.test.ts`（`npm run test:missions`）、`tests/daily_missions_db_test.mjs`（`npm run test:missions-db`）。**還沒部署**，App 端用開關 `AI_MISSIONS` 關著 |
| `migrations/20261202120000_weekly_gait_summaries.sql` | 步態頁「AI 一句話週報」用的表 `weekly_gait_summaries`（一人一週一列：`status` pending／done／failed、`payload`＝通過安全檢查的一句話與三行白話）。做法同 `daily_mission_plans`：開 RLS、不給任何政策、收回 anon 與 authenticated 的權限，只有 service role 讀寫；搶位靠主鍵，一個人一週最多一次 Claude 對話。**還沒套用**，要先問 user |
| `functions/weekly-gait-summary/` | Edge Function，用 Claude Haiku 5.5 為步態頁寫「這週走得比平常多」那一句話與點開看的三行白話。輸入只收三個狀態詞（走路量、步伐節奏、左右平衡）與六個指標的本週值／平常值、穿戴天數，沒有姓名、帳號、原始感測資料；給模型的只有三個狀態詞。`logic.ts`（純函式：欄位驗證、狀態詞與數字方向要對得上、規則、安全檢查、提示詞、既有列的判斷；移植自 iLink PoC 的 `rules.py`／`safety.py`／`prompts.py`，加上「不建議就醫、不出現跌」）、`index.ts`（Deno，只做驗身分、搶位、呼叫 Claude、不過就退回重寫一次、再不過回 `fallback: true`）、`logic.test.ts`（`npm run test:weekly-gait`）。**還沒部署**；App 端跟每日任務共用開關 `AI_MISSIONS` 與同一份電子同意 |
| `migrations/20261202130000_ai_text_retention.sql` | AI 文字只留 12 個月：函式 `ai_text_cleanup()`（只給資料庫擁有者）每天用 pg_cron 刪掉 `daily_mission_plans` 與 `weekly_gait_summaries` 裡 `created_at` 早於 12 個月的列（台灣時間 04:10，工作名 `silversole-ai-text-cleanup`）。接在上面兩張表的 migration 後面。**還沒套用**，要先問 user |
| `migrations/20261103120000_mp_rooms.sql` | 遊戲聯機底層（2026-11-03）：`mp_rooms`（兩人讀得到、不開放直接寫）、`mp_limits`（每人限流＋猜房號鎖定）、`mp_declines`（拒絕邀請的冷卻）；RPC `mp_create_room`／`mp_join_room`／`mp_invite`／`mp_my_invites`／`mp_accept_invite`／`mp_submit_move`／`mp_leave`；`realtime.messages` 的 RLS（只有房間兩人進得了 `room:<id>`）。要先套好好友那兩支。測試：`npm run test:mp`（PGlite，每個案例在交易裡跑完 rollback）、`npm run test:mp-concurrency`（真 PostgreSQL，多連線同時打）。**還沒套用到任何專案**，要先問 user。設計：總倉庫 `02_產品/鞋墊_SilverSole/_聯機設計_2026-11-03.md` |
| `migrations/20261104180000_mp_presence.sql` | 好友在線上與拒絕通知（2026-11-04）：`mp_presence`（誰最近 90 秒內出現過，不開放直接讀寫）、RPC `mp_ping`（頁面開著每 60 秒打一次）、`mp_friends_online`（只回「是好友、沒封鎖、在線上」的人）；`mp_leave` 拒絕邀請時多推一個 `declined` 給房主（2 人房與多人房都推）；`mp_cleanup` 多刪一天沒動的在線紀錄。要先套好 mp_rooms、mp_seats。測試：`npm run test:mp-presence`（16 個案例）。**還沒套用到任何專案**，要先問 user |
| `migrations/20261104120000_friend_farm.sql` | 好友農場（2026-11-04）：RPC `friend_farm`（只回對方農場畫面要的欄位：田、擺設、經驗、等級、稱號）、`friends_board`（好友＋我的等級排行）、`friend_water`（幫好友澆一塊乾田：每位好友每天 1 次、每人每天最多幫 5 位、最多被幫 5 次）、`friend_helps_claim`（被幫的人與幫人的人領記錄，由網頁套到自己的存檔）；表 `friend_helps`（記錄，也是每日次數的帳）、`friend_help_limits`（限流＋計數時鎖的那一列）。讀的是 `game_saves.data` 裡的 `silversole.farm`（存檔是本人寫的，每個欄位都檢查並夾住）。要先套好好友兩支與 `game_saves`。測試：`npm run test:friend-farm`（PGlite）、`npm run test:friend-farm-concurrency`（真 PostgreSQL）。**還沒套用到任何專案**，要先問 user。網頁端：laojie-world `games/world/friend_farm.js`（用既有的 `mpSession` 通道，App 不用改）。 |
| `migrations/20261109120000_friend_share_link.sql` | 社群連結加好友（2026-11-09，issue #40）：表 `friend_share_links`（一人一列的連結：32 位十六進位 token、7 天有效、可停用）、`friend_link_inbox`（收件人每天透過連結收到幾封）；RPC `create_share_link`／`get_share_link`／`disable_share_link`／`preview_by_share_link`；`send_friend_request` 多來源 `link`（重寫自 friend_suggest 那版，保留 `online`）；`friend_requests.source`、`friendships.source` 多收 `link`。要先套好好友兩支與 `friend_suggest`。測試：`npm run test:share-link`（PGlite，22 個案例）、`npm run test:share-link-concurrency`（真 PostgreSQL，3 個並發案例）。**還沒套用到任何專案**，要先問 user。網址 `https://dongyu.company/f/?t=<token>`，官網落地頁在 Dongyu-Tech/dongyu.company-second PR #21 |
| `tests/friends_rpc_test.mjs` | 60 個案例：Dart 假資料版的測試（`test/friends/fake_friends_repository_test.dart`）、規格 §10 的 RPC 與 RLS 測試，加上核查 8 點的攻擊情境（audit 1–8） |
| `tests/friends_concurrency_test.mjs` | 並發攻擊：在本機開一個真的 PostgreSQL（`embedded-postgres`，MIT），用 60 條連線同時打。每個情境先在「只有第一支 migration」跑一次證明漏洞存在，再在兩支都套的版本跑一次 |

```bash
cd supabase/tests && npm install && npm test
npm run test:concurrency   # 真 PostgreSQL，第一次會下載約 30 MB 的 PostgreSQL 執行檔
```

測試跑在 PGlite 上（PostgreSQL 17.5 編成 WASM，不用 Docker）。2026-10-23 跑的結果是 52/52 通過。另外做過突變測試：把封鎖判斷或冷卻判斷拿掉，就有 3 個案例失敗，表示這些測試抓得到錯。

**沒測到的：**PGlite 只有一條連線，所以並行的情況沒有測：兩人同時互送邀請、偷菜鎖住好友列的同時有人解除好友。這兩種要在 Supabase 分支上實測。Storage API 本身（上傳、簽網址）也沒有測，替身只模擬了 `storage.objects` 的 RLS。

## RPC 濫用修正（2026-10-26）

技術長用 AI 做藍隊核查，找到 8 類 RPC 濫用。共通原因：限制只寫在「單一請求、單一配對」，沒想到對方會繞過 App 直接打 API、同時送一堆請求、開分身。

| # | 核查找到的 | 怎麼修 | 測試 |
|---|---|---|---|
| 1 | 封鎖會刪掉兩人間的邀請，連拒絕紀錄一起刪，30 天冷卻被洗掉 | 冷卻改存獨立的 `friend_cooldowns`，封鎖、解封、刪好友、取消都刪不掉；`block_user` 只把等待中的邀請改成 cancelled | audit 1 |
| 2 | `create_qr_token` 沒限頻，一秒造 50 列 | 還有 60 秒以上的 token 直接重用；產生新的時刪掉自己過了寬限的舊 token（每人最多兩三列）；另扣限流 | audit 2 |
| 3 | 取消的邀請不算額度 → 送、通知、取消無限重複 | 每天送出 30 封（含取消、含暫扣）；取消後 24 小時內再送同一人一律暫扣、對方看不到 | audit 3 ×2 |
| 4 | 大頭貼每日 5 張是事後 count，並發 50 個全過；孤兒檔永久佔空間 | 上傳政策先鎖人、用計數列扣次數；資料夾總數最多 10 張；可以刪自己的舊照片（目前那張不能刪），App 換照片後自動刪舊的 | audit 4（PGlite）＋並發測試（修前 30/30 進、修後 5） |
| 5 | 檢舉轟炸：100 個假帳號 × 10 次 | 同一人對同一人同一類還沒處理的只留一筆；檢舉人要取好名字且帳號滿 3 天（不到照樣回成功、不記）；被檢舉人一天最多新增 30 筆 | audit 5 |
| 6 | 20 封未回覆的鎖只鎖一對，並發寄 200 人全過 | `friends_lock_pair` 改成依 user_id 順序鎖兩個「人」，所有上限在鎖裡算 | 並發測試（修前 22/60、修後剛好 20） |
| 7 | 暱稱可放零寬字、反向字、冒充系統名、自取「銀足朋友」 | NFKC 正規化＋逐字白名單；`friend_reserved_names` 保留名（銀足、官方、客服、管理員、系統、動域、admin、support、粗哥）；App 端同步檢查 | audit 7＋Dart 單元測試 |
| 8 | 沒有每人全域限流 | `friend_rate_buckets` token bucket（容量 30、每秒回 0.5），`friends_me()`／`friends_uid()` 第一行扣，寫入類 RPC 多扣；同一人的呼叫排隊 | audit 8＋並發測試 |
| 9 | 社群連結（2026-11-09）：每人每天最多收 10 封「透過連結」的邀請，換連結、取消、拒絕都不能洗掉；並發、開分身也一樣 | 計數存在獨立的 `friend_link_inbox`（算在收件人身上），在 `friends_lock_pair` 鎖「我＋收件人」之後用 upsert + `where received < 10` 原子增加；連結一人一列、token 覆蓋即作廢；陌生人預覽只回 `user_id`／暱稱／預設頭像；被冷卻的邀請照舊暫扣、不占名額；表開 RLS 且收回 anon／authenticated 權限；預覽與產生都先扣每人限流 | `friend_share_link_test.mjs` 22 案例＋並發 3 案例（30 人同時寄 → 恰好 10 封） |

新的錯誤碼：`rate_limited`（太快了，等一下再試）、`send_limit`（今天的邀請送夠多了）、`link_expired`（連結過期或被停用）、`link_limit`（對方今天透過連結收到的邀請滿 10 封）。App 端 `FriendError.rateLimited`、`sendLimit`、`linkExpired`、`linkLimit`。

**還沒處理：**
- 被惡意上傳後又沒登記的照片（資料夾上限 10 張以內）不會自己清，要另寫 Edge Function 用 Storage API 定期清（Postgres 刪不了 Storage 的檔）。
- 一人開很多帳號本身擋不住；檢舉已改成以「不同帳號、帳號滿 3 天」計，送邀請仍是每個帳號各自的額度。
- 這些是 AI 查得到的；正式上線前仍建議請專業資安單位審。

## 套用前比對（正式庫跑這幾句，結果貼回來）

這台電腦連不到 SilverSole 的 Supabase 專案，現有的 schema 是從 App 程式碼推出來的：`devices`、`silversole_record_data`、`device_locations`、`user_devices`、bucket `firmware`、Edge Function `heartbeat`。

```sql
-- 1. 有沒有撞名（profiles 是 Supabase 範本常見的名字，最可能撞）
select table_name from information_schema.tables
where table_schema = 'public'
  and table_name in ('profiles','friendships','friend_requests','blocks','qr_tokens',
                     'orgs','org_members','profile_reports','friend_daily_limits');
select proname from pg_proc join pg_namespace n on n.oid = pronamespace
where nspname = 'public'
  and (proname like 'friends\_%' or proname in ('are_friends','friend_count','touch_friendship',
       'is_my_friend','get_friends','avatar_upload_allowed','can_read_avatar'));
select id from storage.buckets where id = 'avatars';

-- 2. 健康數據表的 RLS：每張表都要開 RLS，政策只能是「自己的資料」
select c.relname, c.relrowsecurity
from pg_class c join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public' and c.relkind = 'r';
select tablename, policyname, cmd, roles, qual, with_check
from pg_policies where schemaname in ('public', 'storage') order by tablename;

-- 3. pg_cron、pgcrypto 用不到；gen_random_uuid()、sha256() 是內建的
```

看結果的重點：

- 第 1 段應該全部是空的。如果有任何一筆，先不要套。migration 用的是 `create table`，沒有加 `if not exists`，撞名會直接失敗，不會蓋掉原本的表。
- 第 2 段裡，`silversole_record_data`、`devices`、`device_locations` 的政策只能是 `auth.uid()` 對自己的資料。看到 `true`，或任何「別人也讀得到」的條件，要先跟安東尼修好。好友系統沒有開健康數據的讀取權，但這一段要親眼看過才算數。

## 套用順序（每一步都要先問 user）

1. 跑上面的比對。
2. 在 **Supabase 分支**套這支 migration（不是正式庫）。
3. 跑 Supabase advisors（security、performance），處理所有警告。
4. 在分支上用兩個測試帳號實測：
   - 規格 §10 的並行情況。
   - App 真機走一遍：取名、QR、好友碼、據點、封鎖、上傳照片、好友看得到照片。
5. 測過、user 同意後才套正式庫。
6. 菜園的 SQL（主資料夾 `supabase/farm/`，在 feat/farm-redesign 分支）要排在這支後面，因為它會呼叫 `are_friends`、`is_my_friend`、`touch_friendship`。之後兩邊要統一放在 `supabase/migrations/`。

## 跟規格書不一樣的地方

| # | 規格書 | 這裡 | 為什麼 |
|---|---|---|---|
| 1 | `friend_requests` 開放 select 自己送或收的那封 | 不開，一律走 `get_friend_requests()` | 送的人直接讀表會看到 `status = 'declined'`，「按不要不通知」就破功了 |
| 2 | 照片由 RPC 產生 1 小時的簽名網址；avatars 不加 SELECT 政策 | RPC 只回照片路徑，App 用 `createSignedUrls(…, 3600)` 換網址；avatars 加一條 SELECT 政策，只放行「自己的資料夾」和「好友目前那一張照片」 | Postgres 產生不了 Storage 的簽名網址。這條政策下，非好友、換掉的舊照片、被抽掉的照片都簽不出網址，不能列出別人的資料夾 |
| 3 | — | 多了這些欄位：`profiles.nickname_removed`、`avatar_removed`（「被抽掉了」的提示）、`nickname_changed_on`（配合 `nickname_changed_today` 換日）、`friend_daily_limits.previewed_codes`、`profile_reports.handled_by` | 規格裡的行為需要這些欄位才做得出來 |
| 4 | 8.2 沒有列 | 多了 `acknowledge_removals()` | App 顯示過「照片被移除了」之後要清掉提示（介面原本就有這個方法） |
| 5 | 預覽：找不到、過期、被封鎖一律回 `not_found` | QR 過期回 `qr_expired`；找不到、是自己、有封鎖還是回 `not_found`，而且先判斷這三種 | App 要顯示「條碼過期了，請對方重新打開」（規格 3.1）；被封鎖的人看到的仍然跟亂掃一樣 |
| 6 | 好友上限 100 | 互邀直接成立、或按同意時，**對方**滿 100 回 `other_friend_limit`（自己滿了才是 `friend_limit`） | 不然對方會變成 101 位。分成兩個代碼，App 才能說「對方的朋友已經滿了」，不會叫他去刪自己的朋友。代價是透露「對方滿了」這件小事 |
| 7 | 防亂猜：查好友碼與據點代碼共用額度 | 沒預覽過就直接送出邀請或加入據點，也扣一次查號；今天預覽過的號碼不再扣 | 不然可以拿送出或加入來白猜號碼 |
| 8 | — | 會動到查號次數的函式（preview_by_code、preview_by_qr、preview_org、join_org、send_friend_request）回傳 `{"error": code}`，其他函式用 `raise exception` | raise 會讓交易回滾，猜錯的次數就記不住了 |
| 9 | — | 「今天」用台灣時間；連錯 5 次的鎖跨過午夜也有效 | 跟菜園的 `farm_today()` 一致 |
| 10 | 被拒 30 天冷卻，期間再邀回 `cooldown` | 冷卻期間再邀（拒絕的那封過期後、或自己取消後再送）**照常回 `sent`**，但這封直接存成 `declined`、不送到對方那裡。送的人看到的跟一般邀請一模一樣：「等回覆」7 天、可以取消、算在 20 封裡、據點名單顯示「等回覆」；對方的邀請、紅點、據點名單都看不到。`responded_at` 沿用原本那次拒絕，冷卻不會因為一直重送而延長 | 回 `cooldown` 等於告訴他「你被拒絕了」，「按不要不通知」就破功（2026-10-23 user 決定）。`friend_requests` 本來就不開 select，App 讀不到 status |
| 11 | QR 5 分鐘失效 | 過期前預覽過的人，過期後 60 秒內還能用同一個 QR 送出邀請（預覽過的 QR 記在 `friend_daily_limits.previewed_codes`，前面加 `qr:`）。沒預覽過、或超過 60 秒，照樣 `qr_expired` | 掃到 4:59、還在看名字就過期，長輩會以為按壞了。App 也改成過一半（2.5 分鐘）就換新的 QR |
| 12 | 第一次呼叫就建 profiles | `get_friend_requests()`、`get_friends()` 不建 profiles（沒有就回空的）；還沒取名字的 profile 查好友碼查不到 | 廣場的紅點、遊戲大廳的好友卡每次都會讀這兩支，不該替沒打開過好友的人配好友碼。取名字之前也還沒決定要用好友 |
| 13 | 同意後只結掉那一封 | 成為好友時，兩人之間所有還開著的邀請（反方向在等的、被悄悄拒絕或暫扣的）一起改成 accepted | 不然送的人那邊會一直顯示「等回覆」給已經是好友的人 |
| 14 | 頭像一律 JPEG | 接受 JPEG、PNG、WebP，副檔名照檔案實際格式（App 讀檔頭判斷），bucket 的 `allowed_mime_types` 同步 | image_picker 縮圖時保留原本格式，PNG 硬標成 JPEG 會壞掉 |

## 效能

- `profiles (avatar_path) where avatar_path is not null` 有部分索引：`can_read_avatar()` 每次簽網址都用照片路徑反查。
- storage 政策與 `avatar_upload_allowed()`、`can_read_avatar()` 判斷「自己的資料夾」寫成 `name like auth.uid()::text || '/%'`（不用 `storage.foldername()`），`storage.objects` 的 name 索引用得上。uuid 裡沒有 `%`、`_`，前綴比對不會誤中。

## Edge Function `delete-account`（App 內刪除帳號）

`functions/delete-account/index.ts`：App 個人頁的「刪除帳號」呼叫它（App Store 審核 5.1.1(v)）。只收 POST；用呼叫者自己的 JWT（`Authorization` 標頭）向 Auth 查出是誰，不看 request body，所以刪不到別人。接著用 service role：先刪 `avatars/{user_id}/` 下的照片，再刪這個人的 `user_devices` 列（正式庫 `user_devices.user_id` 參照 auth.users 是 **ON DELETE NO ACTION**，有列就刪不掉帳號），最後 `auth.admin.deleteUser`，好友系統的表都從 auth.users 連帶刪除。好友 migration 和 avatars bucket 還沒套到正式庫也沒關係：找不到 bucket 或表會記 log、跳過，帳號照樣刪。回 `{ ok: true }`（200）或 `{ error }`（401 / 405 / 500）。App 把 401、404 當成「帳號已經不在」直接登出。

部署（不需要額外 secret，`SUPABASE_URL`、`SUPABASE_SERVICE_ROLE_KEY` 是平台內建的）：

```bash
supabase functions deploy delete-account --project-ref <ref>
```

函式自己驗 token，所以有沒有加 `--no-verify-jwt` 都能用。

## Edge Function `daily-missions`（每日任務的 AI 文字，**未部署**）

`functions/daily-missions/`：首頁的每日任務面板，App 把「昨天玩的遊戲與秒數、最近 7 天各遊戲次數、上次健檢是幾天前與結果、（步態開關開時）昨天的步數／步頻／走路分鐘／行動力等級」送來，函式請 Claude Haiku 5.5（`claude-haiku-5-5`）從 11 個任務 id 挑 3 個，寫一句 greeting（≤ 30 字）與每個任務的 reason（≤ 20 字）。App 端的開關是 `--dart-define=AI_MISSIONS=on`，預設關。

- 只收 POST；身分從呼叫者的 JWT 查（寫法同 `delete-account`），不看 body；沒登入回 401。
- `ANTHROPIC_API_KEY` 沒設：回 `{mode: "fallback", reason: "not_configured"}`（200），**不寫任何資料**。
- body 只認 `day` 與 `stats` 裡列出的欄位，型別與範圍都檢查（`logic.ts` 的 `validateInput`），其他欄位丟掉；**沒有任何使用者輸入的文字欄位**。slug／stage 只能是 `[a-z0-9_-]`，而且 prompt 裡只寫認得的任務名，不認得的 slug 併成「其他遊戲」。`day` 與伺服器的 UTC 日期相差要在 1 天內。
- 全站當天（UTC，看 `created_at`）`daily_mission_plans` 已有 ≥ 5000 列：回 `reason: "daily_cap"`（只對還沒有列的人檢查）。
- 請求本文先看 `Content-Length` 標頭，超過 20000 就回 400、不讀；讀完再量一次。
- 一人一天最多呼叫一次 Claude：**先讀自己那天的列**（`logic.ts` 的 `classifyRow`）：`done` 回同一份文字、`failed` 回 `failed`、`pending` 不到 60 秒回 `busy`、`pending` 超過 60 秒（上一個請求死掉了）就用條件式 update（`status='pending' and created_at < now() - 60 秒`，並把 `created_at` 改成現在）接手，同時間只有一個請求接得到。**沒有列才**檢查全站上限，再用 `insert ... on conflict do nothing` 搶位，搶到的才呼叫 Claude；沒搶到回 `busy`（App 用規則排任務）。
- 呼叫 Claude：`client.messages.parse`，`output_config: {effort: "low", format: zodOutputFormat(schema)}`，不送 temperature／top_p／top_k，不用 prefill，逾時 8 秒、不重試。`stop_reason` 為 `refusal`、`parsed_output` 為空、或 `validateOutput` 不合格（不是剛好 3 個不重複 id、超長、含禁用字，清單見下一條）都標 `failed` 回規則版。
- 模型原文與金鑰資訊不回給客戶端；log 只記錯誤名稱與狀態碼。資料表只存寫好的文字，不存 App 送來的數字。
- 提示詞要求 greeting ≤ 24 字、reason ≤ 16 字，驗證放寬到 30／20（模型數不準字數）。禁用字：治療、診斷、處方、風險、異常、安全、沒問題、病、跌、復健、預防、退化、失智、改善（提示詞與輸出驗證用同一份清單）。
- 套件版本釘死：`npm:@anthropic-ai/sdk@1.3.0`（含 `/helpers/zod`）、`npm:zod@4.6.7`（SDK 的 peer dependency 是 `zod ^3.25.0 || ^4.0.0`，這組相容；2026-11-01 用 `npm view` 查的最新版）。`npm:@supabase/supabase-js@2` 沿用 `delete-account` 的寫法。
- 測試：`cd supabase/tests && npm run test:missions`（Node 24 直接跑 TypeScript，測 `logic.ts`）與 `npm run test:missions-db`（PGlite：RLS 開著且沒有政策、anon／authenticated 沒有任何權限、搶位只有一人拿到、接手過期 pending 剛好動一列）。`index.ts` 沒有在本機執行過，因為這台沒有 Deno。

**部署（每一步都要先問 user，目前一步都還沒做）：**

0. **部署前一定要做**：`deno check supabase/functions/daily-missions/index.ts`（本機沒跑過），以及用**沙盒金鑰**實際呼叫一次（確認 `messages.parse`、`output_config`、`zodOutputFormat` 在釘住的版本上能跑、回來的 `parsed_output` 過得了 `validateOutput`）。
1. 套 migration `20261101130000_daily_mission_plans.sql`（建議先在 Supabase 分支，再正式庫）。
2. 設 secret：`supabase secrets set ANTHROPIC_API_KEY=<金鑰> --project-ref <ref>`（金鑰只放 Supabase secret，不進 repo）。
3. `supabase functions deploy daily-missions --project-ref <ref>`（函式自己驗 token，有沒有 `--no-verify-jwt` 都能用）。
4. 之後 App 用 `--dart-define=AI_MISSIONS=on` 打包的版本才會問使用者同意並呼叫它。

## 給菜園與之後功能的保證

- `are_friends(a, b, lock)`、`friend_count(u)`、`touch_friendship(a, b)` 對 `public`、`anon`、`authenticated` 都收回了執行權，只有 security definer 函式能呼叫。
- `touch_friendship` 每次都真的執行 UPDATE（不節流），不是好友時更新 0 列。菜園拿它當好友那一列的獨佔鎖用。
- `remove_friend` 會 DELETE 那一列；`block_user` 會先記下封鎖，再 DELETE 那一列與雙方之間的邀請。所以偷菜鎖住那一列的時候，解除好友和封鎖都要排隊等它結束。
- `is_my_friend(other)` 開放給 App 呼叫，宣告成 stable、不加鎖，菜園的 RLS 政策也用它。

## 還沒做

- **綁定裝置的 RPC**：`user_devices` 現在沒有任何寫入路徑。之後要做 security definer 的綁定 RPC，要求證明人拿著那隻鞋墊（驗證鞋墊簽的狀態封包，對 `devices_secret`），加上限流與每台裝置的綁定人數上限。
- **中控台後台**（規格 8.5）：建據點、換代碼、停用據點、移出成員、處理檢舉（抽掉照片或暱稱）。建議做法是 Edge Function `friends-admin` 加上一組只放在 Cloudflare Secret 的金鑰，要跟安東尼確認。現在要測試就用 SQL editor 直接 insert `orgs`。
  - 抽掉照片：`avatar_path = null`、`avatar_removed = true`、`avatar_removed_count + 1`，滿 3 次設 `avatar_upload_banned_until = now() + 30 days`；檔案要用 Storage API 刪（Postgres 不能直接刪 storage.objects）。
  - 抽掉暱稱：`nickname = '銀足朋友'`、`nickname_removed = true`。
- **換掉的舊照片**留在 Storage（好友已經讀不到），之後由後台清。
- App 端的照片裁切：現在上傳的是 image_picker 縮到 512 以內的原格式照片，還沒裁成正方形（`profile_page.dart` 的 TODO）。

## 銀足照護站（2026-12-02，**未套用**，要先問 user）

長照機構照服員看住民每日走路彙總的第一版。App：`lib/core/care/`、`lib/shared/pages/care/`（「我的」頁隱藏入口，只有 `org_staff` 名單上的帳號看得到）。App 端開關：`--dart-define=CARE_BACKEND=supabase`（沒開時 release 版完全不顯示、不上傳；debug 版用假資料）。

| 檔案 | 內容 |
|---|---|
| `migrations/20261202150000_care_station.sql` | 表 `org_staff`、`care_daily_stats`、`care_fall_events`（含 `handled_by`、`handled_at`）；`org_members` 多 `share_with_staff`、`share_consented_at`；RPC `care_set_share`、`care_my_shares`、`care_upload_daily`（住民端）、`am_i_staff`、`care_org_overview`、`care_member_week`、`care_fall_handle`（照服員端）；清理函式 `care_cleanup()`＋pg_cron（04:20，12 個月）。新表全部 RLS 全關、只走 security definer RPC，每支第一行 `friends_me()`／`friends_uid()` 限流 |
| `tests/care_station_test.mjs` | 15 個案例（PGlite）：同意預設關、直接讀寫被擋、無同意不存、欄位範圍、同一天 upsert 不縮、跌倒去重與上限、非 staff／別機構 staff 被擋、撤銷同意或退出立刻看不到、處理人與時間、清理。`npm run test:care` |

**部署步驟（每一步先問 user）：**

1. 前提：好友兩支 migration（`20261019120000`、`20261026120000`）與 `20261202120000_weekly_gait_summaries.sql` 已在正式庫（本支用到 `orgs`、`org_members`、`friends_me()`、`friends_lock_user()`、`friends_today()`、`weekly_gait_summaries`）。
2. 套用前比對：`select to_regclass('public.org_staff'), to_regclass('public.care_daily_stats'), to_regclass('public.care_fall_events');` 三個都要是 null；`select proname from pg_proc where proname like 'care\_%' or proname = 'am_i_staff';` 要沒有結果。
3. 先在 Supabase 分支套用並跑 `npm run test:care`（本機 PGlite 通過；並發情境沒測，上傳先鎖「這個人」所以同人同時送會排隊）。
4. 套正式庫；pg_cron 要已啟用（`ai_text_cleanup` 同款）。
5. 新版 App 用 `CARE_BACKEND=supabase` 打包發版。

**怎麼把某帳號設為某機構照服員**（在 SQL editor 以擁有者身分執行；機構要先存在於 `orgs`）：

```sql
-- 找機構與帳號
select id, name, join_code from public.orgs where name like '%三峽%';
select id, email from auth.users where email = 'caregiver@example.com';

-- 加入名單（role：caregiver 或 manager，第一版看到的一樣）
insert into public.org_staff (org_id, user_id, role)
values ('<orgs.id>', '<auth.users.id>', 'caregiver')
on conflict (org_id, user_id) do update set role = excluded.role;

-- 移除
delete from public.org_staff where org_id = '<orgs.id>' and user_id = '<auth.users.id>';
```

加入後該帳號重新開 App（或重新登入）「我的」頁就會出現「銀足照護站」。照服員看得到的人 = 在這個機構、而且在機構頁或加入時勾了分享的人。

**第一版沒做：**推播給照服員（只有開著頁面時每分鐘更新）、照服員申請流程、manager 與 caregiver 的差別、一個住民對多個機構分別看到不同內容（旗標是各機構各自的，但上傳的彙總只有一份）。
