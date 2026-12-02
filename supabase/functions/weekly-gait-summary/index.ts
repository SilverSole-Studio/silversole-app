// supabase/functions/weekly-gait-summary/index.ts
//
// Writes the one-line weekly gait summary (and three plain lines behind it) with
// Claude Haiku 5.5, for the card at the top of the gait tab.
//
//   POST /functions/v1/weekly-gait-summary   Authorization: Bearer <user JWT>
//   body { week, is_current, wear_days, baseline_weeks, steps, rhythm, balance,
//          metrics: [{ key, week, usual }] }                   (see logic.ts)
//
//   200 { fallback: false, headline, lines: [3 strings] }
//   200 { fallback: true, reason: "not_configured" | "not_enough_data" | "daily_cap"
//                                | "busy" | "failed" | "blocked" | "error" }
//        the app then shows its own fallback sentence
//   400 { error }   the body is not what logic.ts accepts
//   401 { error }   no valid user token
//   405 { error }   not a POST
//   500 { error }   the function itself is not set up
//
// NOT DEPLOYED. Deploying needs, from the owner: the ANTHROPIC_API_KEY secret
// (already set if `daily-missions` was deployed), the `weekly_gait_summaries`
// migration, `deno check`, one call against a sandbox key, and
// `supabase functions deploy weekly-gait-summary`. See supabase/README.md.
//
// The same shape as daily-missions, one row per person per week instead of per
// day, so one person costs at most one Claude conversation (two calls: the
// second only when the first is turned back by the safety check) a week
// however many requests arrive.
//   1. Who is asking comes from the caller's JWT, never from the body.
//   2. No ANTHROPIC_API_KEY → fallback, before anything is read or written.
//   3. The body is checked (Content-Length first, then logic.ts).
//   4. Not enough data to say anything (rules.ts part of logic.ts: too few worn
//      days or baseline weeks, nothing to compare) → fallback, no row, no call.
//   5. The caller's own row for the week first (classifyRow): done → its payload
//      (checked again); failed → fallback; pending for under a minute → busy;
//      pending for longer → taken over with a conditional update.
//   6. Only when there is no row: the site-wide daily cap, then the claim insert
//      (INSERT ... ON CONFLICT DO NOTHING). Only the winner may call Claude.
//   7. Call Claude with only the three state words. The answer goes through the
//      ported safety check (banned words, numbers, length, direction). Not
//      passing → one rewrite with the reasons; still not passing → the row is
//      marked failed and the app gets `fallback: true, reason: "blocked"`.
//   8. Nothing from the model's raw text or from the key leaves this function
//      except a checked answer; errors are logged by name and status only.
//
// Mobile only, so no CORS. The function checks the token itself.

import { createClient } from 'npm:@supabase/supabase-js@2';
import Anthropic from 'npm:@anthropic-ai/sdk@1.3.0';
import { zodOutputFormat } from 'npm:@anthropic-ai/sdk@1.3.0/helpers/zod';
import { z } from 'npm:zod@4.6.7';

import {
  MAX_BODY_CHARS,
  PENDING_STALE_MS,
  analyze,
  buildPrompt,
  buildRetryPrompt,
  checkOutput,
  classifyRow,
  stateSig,
  validateInput,
} from './logic.ts';
import type { WeeklyOutput } from './logic.ts';

const MODEL = 'claude-haiku-5-5';
const GEMINI_MODEL = Deno.env.get('GEMINI_MODEL') ?? 'gemini-3.5-flash-lite';
const TIMEOUT_MS = 8000;
// 2026-12-02 user「每天打 api 的次數要鎖定起來」：全站每天最多寫幾份（新的＋重寫都算；每份最多 2 次模型呼叫），
// 預設 500＝最多約 1,000 次呼叫，壓在 Gemini 免費版每日請求額度以內。可用 secret AI_DAILY_CAP 調整（只能調低到 1 以上）。
const DAILY_CAP = (() => {
  const n = Number(Deno.env.get('AI_DAILY_CAP'));
  return Number.isInteger(n) && n >= 1 && n <= 5000 ? n : 500;
})();
const TABLE = 'weekly_gait_summaries';

// The answer is checked again by checkOutput, so the schema only gives it a shape.
const Schema = z.object({
  headline: z.string(),
  lines: z.array(z.string()),
});

function json(body: Record<string, unknown>, status: number): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

function fallback(reason: string): Response {
  return json({ fallback: true, reason }, 200);
}

function ok(output: WeeklyOutput): Response {
  return json({ fallback: false, headline: output.headline, lines: output.lines }, 200);
}

/**
 * 全站今天寫了幾份：新列與重寫都會把 created_at 設成現在，所以「created_at 是今天」的列數＝今天寫過的份數
 * （同一人一天最多一份，見 daily_limit）。true＝到上限、false＝還可以、null＝查不到（當作不能寫）。
 */
// deno-lint-ignore no-explicit-any
async function siteCapReached(admin: any): Promise<boolean | null> {
  const { count, error } = await admin
    .from(TABLE)
    .select('user_id', { count: 'exact', head: true })
    .gte('created_at', startOfUtcDay());
  if (error) {
    console.error(`weekly-gait-summary: cap check failed: ${error.code ?? 'error'}`);
    return null;
  }
  return (count ?? 0) >= DAILY_CAP;
}

/** Midnight UTC today, as an ISO string. */
function startOfUtcDay(): string {
  const now = new Date();
  return new Date(
    Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate()),
  ).toISOString();
}

function logError(what: string, e: unknown): void {
  // An error's message can quote the request; log only what it is.
  const status = (e as { status?: number } | null)?.status;
  console.error(
    `weekly-gait-summary: ${what}: ${(e as Error)?.name ?? 'Error'} ${status ?? ''}`.trim(),
  );
}

Deno.serve(async (req: Request) => {
  try {
    return await handle(req);
  } catch (e) {
    logError('unhandled', e);
    return json({ error: 'internal' }, 500);
  }
});

async function handle(req: Request): Promise<Response> {
  if (req.method !== 'POST') return json({ error: 'method_not_allowed' }, 405);

  // 1. Who is asking.
  const token = (req.headers.get('Authorization') ?? '').replace(/^Bearer\s+/i, '').trim();
  if (!token) return json({ error: 'unauthorized' }, 401);

  const url = Deno.env.get('SUPABASE_URL');
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!url || !serviceKey) {
    console.error('weekly-gait-summary: SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY missing');
    return json({ error: 'server_misconfigured' }, 500);
  }
  const admin = createClient(url, serviceKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const { data: userData, error: userError } = await admin.auth.getUser(token);
  const user = userData?.user;
  if (userError || !user) return json({ error: 'unauthorized' }, 401);

  // 2. No key, no call, no write. 2026-12-01 user「先用免費的」AI Studio：有 GEMINI_API_KEY
  //    就用 Gemini（只送三個狀態詞，沒有數字、日期、帳號），否則用 ANTHROPIC_API_KEY 的 Claude。
  const geminiKey = Deno.env.get('GEMINI_API_KEY');
  const apiKey = Deno.env.get('ANTHROPIC_API_KEY');
  if (!geminiKey && !apiKey) return fallback('not_configured');

  // 3. The body: the declared size first, so a huge one is never read.
  const declared = Number(req.headers.get('Content-Length'));
  if (Number.isFinite(declared) && declared > MAX_BODY_CHARS) {
    return json({ error: 'bad_request' }, 400);
  }
  let raw: unknown;
  try {
    const text = await req.text();
    if (text.length > MAX_BODY_CHARS) return json({ error: 'bad_request' }, 400);
    raw = JSON.parse(text);
  } catch {
    return json({ error: 'bad_request' }, 400);
  }
  const input = validateInput(raw);
  if (!input.ok) return json({ error: 'bad_request', field: input.error }, 400);
  const summary = input.value;
  const userId = user.id;
  const week = summary.week;

  // 4. Nothing to say yet: no row, no call.
  if (!analyze(summary).dataOk) return fallback('not_enough_data');

  // 5. The caller's own row first.
  const { data: row, error: readError } = await admin
    .from(TABLE)
    .select('status, payload, created_at')
    .eq('user_id', userId)
    .eq('week', week)
    .maybeSingle();
  if (readError) {
    console.error(`weekly-gait-summary: read failed: ${readError.code ?? 'error'}`);
    return fallback('error');
  }

  let writes = 1; // 這次寫好後是本週第幾次
  if (row) {
    const verdict = classifyRow(row, Date.now(), summary);
    if (verdict.kind === 'ai') return ok(verdict.output);
    if (verdict.kind === 'failed') return fallback('failed');
    if (verdict.kind === 'busy') return fallback('busy');
    if (verdict.kind === 'changed') {
      // 每人每天最多寫一次：今天已經寫過（created_at 是今天），狀態再變也等明天，先回備援。
      if (Date.parse(String(row.created_at)) >= Date.parse(startOfUtcDay())) return fallback('daily_limit');
      // 重寫也算進全站上限。
      const capped = await siteCapReached(admin);
      if (capped !== false) return fallback(capped === null ? 'error' : 'daily_cap');
      // 狀態變了：把 done 的列搶回 pending 再重寫（條件式 update，並發只有一個搶得到）。
      const { data: retaken, error: retakeError } = await admin
        .from(TABLE)
        .update({ status: 'pending', created_at: new Date().toISOString() })
        .eq('user_id', userId)
        .eq('week', week)
        .eq('status', 'done')
        .select('user_id');
      if (retakeError) {
        console.error(`weekly-gait-summary: retake failed: ${retakeError.code ?? 'error'}`);
        return fallback('error');
      }
      if (!retaken || retaken.length !== 1) return fallback('busy');
      writes = verdict.writes + 1;
    } else {
    // Stale pending: take it over. Setting created_at to now means a second
    // request racing for the same takeover no longer matches the condition.
    const { data: taken, error: takeError } = await admin
      .from(TABLE)
      .update({ created_at: new Date().toISOString() })
      .eq('user_id', userId)
      .eq('week', week)
      .eq('status', 'pending')
      .lt('created_at', new Date(Date.now() - PENDING_STALE_MS).toISOString())
      .select('user_id');
    if (takeError) {
      console.error(`weekly-gait-summary: takeover failed: ${takeError.code ?? 'error'}`);
      return fallback('error');
    }
    if (!taken || taken.length !== 1) return fallback('busy');
    }
  } else {
    // 6. No row yet: the site-wide cap, then the claim.
    const capped = await siteCapReached(admin);
    if (capped !== false) return fallback(capped === null ? 'error' : 'daily_cap');

    const { data: claimed, error: claimError } = await admin
      .from(TABLE)
      .upsert({ user_id: userId, week, status: 'pending' }, {
        onConflict: 'user_id,week',
        ignoreDuplicates: true,
      })
      .select('user_id');
    if (claimError) {
      console.error(`weekly-gait-summary: claim failed: ${claimError.code ?? 'error'}`);
      return fallback('error');
    }
    // Lost the race to a request that came in between the read and the insert.
    if (!claimed || claimed.length === 0) return fallback('busy');
  }

  // 7. Ask Claude. Whatever happens next, the row must leave "pending", and a
  //    database error while saying so must not become a 500.
  const finish = async (status: 'done' | 'failed', payload: unknown): Promise<void> => {
    try {
      const { error } = await admin
        .from(TABLE)
        .update({ status, payload: payload ?? null })
        .eq('user_id', userId)
        .eq('week', week);
      if (error) console.error(`weekly-gait-summary: update failed: ${error.code ?? 'error'}`);
    } catch (e) {
      logError('update threw', e);
    }
  };

  try {
    const askGemini = async (p: { system: string; user: string }): Promise<unknown> => {
      const res = await fetch(
        `https://generativelanguage.googleapis.com/v1beta/models/${GEMINI_MODEL}:generateContent`,
        {
          method: 'POST',
          headers: { 'Content-Type': 'application/json', 'x-goog-api-key': geminiKey! },
          signal: AbortSignal.timeout(TIMEOUT_MS),
          body: JSON.stringify({
            systemInstruction: { parts: [{ text: p.system }] },
            contents: [{ role: 'user', parts: [{ text: p.user }] }],
            generationConfig: {
              temperature: 0.4,
              maxOutputTokens: 1000,
              responseMimeType: 'application/json',
              responseSchema: {
                type: 'OBJECT',
                properties: {
                  headline: { type: 'STRING' },
                  lines: { type: 'ARRAY', items: { type: 'STRING' } },
                },
                required: ['headline', 'lines'],
              },
            },
          }),
        },
      );
      if (!res.ok) throw Object.assign(new Error('gemini'), { name: 'GeminiError', status: res.status });
      const data = await res.json();
      const parts = data?.candidates?.[0]?.content?.parts ?? [];
      const text = parts
        .filter((x: { thought?: boolean }) => !x.thought)
        .map((x: { text?: string }) => x.text ?? '')
        .join('')
        .trim();
      try {
        return JSON.parse(text);
      } catch {
        return null;
      }
    };
    const client = apiKey ? new Anthropic({ apiKey, timeout: TIMEOUT_MS, maxRetries: 0 }) : null;
    const askClaude = async (p: { system: string; user: string }): Promise<unknown> => {
      const response = await client!.messages.parse({
        model: MODEL,
        max_tokens: 1000,
        system: p.system,
        messages: [{ role: 'user', content: p.user }],
        output_config: { effort: 'low', format: zodOutputFormat(Schema) },
      });
      if (response.stop_reason === 'refusal') return null;
      return response.parsed_output;
    };
    const ask = geminiKey ? askGemini : askClaude;

    const first = checkOutput(await ask(buildPrompt(summary)), summary);
    let output = first.output;
    if (!output) {
      // Turned back by the safety check: one rewrite with the reasons.
      const second = checkOutput(
        await ask(buildRetryPrompt(summary, first.errors)),
        summary,
      );
      output = second.output;
    }
    if (!output) {
      await finish('failed', null);
      return fallback('blocked');
    }
    await finish('done', { ...output, sig: stateSig(summary), n: writes });
    return ok(output);
  } catch (e) {
    logError('model call failed', e);
    const status = (e as { status?: number } | null)?.status;
    if (status === 429 || status === 503) {
      // 免費額度限流／暫時忙：放掉這週的位子，下次打開再試，不要整週都回備援。
      try {
        await admin.from(TABLE).delete().eq('user_id', userId).eq('week', week).eq('status', 'pending');
      } catch (e2) {
        logError('release failed', e2);
      }
      return fallback('busy');
    }
    await finish('failed', null);
    return fallback('failed');
  }
}
