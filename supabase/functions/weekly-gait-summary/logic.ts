// supabase/functions/weekly-gait-summary/logic.ts
//
// 純函式，不 import 任何東西：Deno 的 index.ts 與 Node（node --test）都能直接載入。
// 所有「可以檢查的事」都放在這裡，index.ts 只做 I/O。
// 型別剝除（Node 24）不支援 enum、namespace、參數屬性，所以只用一般的型別標註。
//
// 這支函式是 iLink 生成式 AI PoC（動域科技總倉庫
// 02_產品/鞋墊_SilverSole/參賽/2026_實踐大學iLink生成式AI創意應用大賽/poc/）的 TypeScript 移植：
//   rules.py   → 下面「規則」：個人基準、偏離才算變化、穿戴天數不足不下結論
//   safety.py  → 下面「安全檢查」：禁用詞、數字一致（含國字）、字數、方向與稱讚要跟資料一致
//   prompts.py → 下面「提示詞」：只留給長輩的一句話那一種角色
// 跟 PoC 不同的地方都寫在該段註解裡（主要是：這裡連「建議就醫」也擋，不留 PoC 的例外）。

// ---------------------------------------------------------------- 常數

export const MAX_BODY_CHARS = 4000;
/** 「處理中」超過這麼久就當作上一個請求死掉了，可以接手。 */
export const PENDING_STALE_MS = 60_000;

/** 一句話的字數：叫模型守 ASK，超過 MAX 才算不合格（模型數不準中文字數）。 */
export const HEADLINE_ASK_CHARS = 22;
export const HEADLINE_MAX_CHARS = 25;
export const LINE_ASK_CHARS = 26;
export const LINE_MAX_CHARS = 30;
export const LINES_COUNT = 3;

/**
 * rules.py：基準至少要幾週、一週至少穿幾天才下結論。
 * PoC 的穿戴門檻是 4 天（看連續兩週）；App 的步態分級（MobilityGradeConfig.minWornDays）
 * 是 3 天，這裡跟 App 一致，不然卡片有狀態、一句話卻說資料不足。
 */
export const MIN_BASELINE_WEEKS = 2;
export const MIN_WEAR_DAYS = 3;

export const STATE_VALUES = ['better', 'same', 'worse', 'pending', 'one_foot'] as const;
export type State = (typeof STATE_VALUES)[number];

export const METRIC_KEYS = [
  'daily_steps',
  'cadence',
  'walking_min',
  'stride_cv_pct',
  'symmetry_pct',
  'double_support_pct',
] as const;
export type MetricKey = (typeof METRIC_KEYS)[number];

const METRIC_MAX: Record<MetricKey, number> = {
  daily_steps: 100000,
  cadence: 250,
  walking_min: 1440,
  stride_cv_pct: 100,
  symmetry_pct: 100,
  double_support_pct: 100,
};

const DAY_PATTERN = /^\d{4}-\d{2}-\d{2}$/;
const MS_PER_DAY = 86_400_000;

// ---------------------------------------------------------------- 輸入

export type Metric = { key: MetricKey; week: number | null; usual: number | null };
export type Summary = {
  /** 這份摘要說的那一週的星期一，yyyy-MM-dd。 */
  week: string;
  /** 那一週是不是還沒過完的這一週（否則是上一週）。 */
  is_current: boolean;
  wear_days: number;
  baseline_weeks: number;
  /** 三張狀態卡的狀態詞：走路量、步伐節奏、左右平衡。 */
  steps: State;
  rhythm: State;
  balance: State;
  metrics: Metric[];
};
export type InputResult = { ok: true; value: Summary } | { ok: false; error: string };

type Bag = Record<string, unknown>;

function isBag(v: unknown): v is Bag {
  return typeof v === 'object' && v !== null && !Array.isArray(v);
}
function isNumberIn(v: unknown, min: number, max: number): v is number {
  return typeof v === 'number' && Number.isFinite(v) && v >= min && v <= max;
}
function isIntIn(v: unknown, min: number, max: number): v is number {
  return isNumberIn(v, min, max) && Number.isInteger(v);
}
function isState(v: unknown): v is State {
  return typeof v === 'string' && (STATE_VALUES as readonly string[]).includes(v);
}

/** 是不是真的存在的 yyyy-MM-dd；回傳那天 UTC 午夜的毫秒數，不是則 null。 */
function parseDay(day: unknown): number | null {
  if (typeof day !== 'string' || !DAY_PATTERN.test(day)) return null;
  const y = Number(day.slice(0, 4));
  const m = Number(day.slice(5, 7));
  const d = Number(day.slice(8, 10));
  const ms = Date.UTC(y, m - 1, d);
  const back = new Date(ms);
  if (back.getUTCFullYear() !== y || back.getUTCMonth() !== m - 1 || back.getUTCDate() !== d) {
    return null;
  }
  return ms;
}

function fail(error: string): InputResult {
  return { ok: false, error };
}

/** 哪些指標的「變大」是變好；其餘（每步時間差異、雙腳同時著地）變小才是變好。 */
const HIGHER_IS_BETTER: Record<MetricKey, boolean> = {
  daily_steps: true,
  cadence: true,
  walking_min: true,
  stride_cv_pct: false,
  symmetry_pct: true,
  double_support_pct: false,
};

type Field = 'steps' | 'rhythm' | 'balance';

/** 三個狀態詞各自看哪個指標（跟 App 的三張狀態卡一致）。 */
const STATE_METRIC: Record<Field, MetricKey> = {
  steps: 'daily_steps',
  rhythm: 'stride_cv_pct',
  balance: 'symmetry_pct',
};

/**
 * 檢查請求本文。只認列出的欄位，型別與範圍都檢查，其他欄位一律丟掉（回傳的 value 是重組的新物件）。
 * 沒有任何文字欄位：姓名、帳號、裝置代號、原始感測資料都收不進來。
 *
 * 另外檢查「狀態詞跟數字對得上」（rules.py 的個人基準精神）：說某項比平常好或差，
 * 那一項的本週值與平常值都要在，而且方向要對。對不上就拒絕，不是修正。
 * 偏離多少才算變化的門檻在 App 端（MobilityGradeConfig）：各指標的單位不同（步數用比例、
 * 左右平衡用百分點），PoC 那條「一律偏離 10%」套不上去，所以這裡只驗方向。
 *
 * `now` 給測試用。說的是這一週或上一週（App 不會送更早的）：這週的週一在今天往前 6 天內，
 * 上週的週一在 7 到 13 天前；週一是 App 的本地日期，跟 UTC 最多差一天，所以放寬到
 * 「今天往前 14 天到往後 1 天」。
 */
export function validateInput(body: unknown, now: Date = new Date()): InputResult {
  if (!isBag(body)) return fail('body');

  const weekMs = parseDay(body.week);
  if (weekMs === null) return fail('week');
  if (new Date(weekMs).getUTCDay() !== 1) return fail('week_not_monday');
  const todayMs = Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate());
  const diff = (weekMs - todayMs) / MS_PER_DAY;
  if (diff < -14 || diff > 1) return fail('week_range');

  if (typeof body.is_current !== 'boolean') return fail('is_current');
  if (!isIntIn(body.wear_days, 0, 7)) return fail('wear_days');
  if (!isIntIn(body.baseline_weeks, 0, 8)) return fail('baseline_weeks');
  if (!isState(body.steps) || body.steps === 'one_foot') return fail('steps');
  if (!isState(body.rhythm) || body.rhythm === 'one_foot') return fail('rhythm');
  if (!isState(body.balance)) return fail('balance');

  if (!Array.isArray(body.metrics) || body.metrics.length > METRIC_KEYS.length) {
    return fail('metrics');
  }
  const metrics: Metric[] = [];
  const seen = new Set<string>();
  for (const m of body.metrics) {
    if (!isBag(m)) return fail('metrics');
    const key = (METRIC_KEYS as readonly string[]).find((k) => k === m.key) as
      | MetricKey
      | undefined;
    if (key === undefined || seen.has(key)) return fail('metrics.key');
    seen.add(key);
    const max = METRIC_MAX[key];
    const week = m.week === null || m.week === undefined ? null : m.week;
    const usual = m.usual === null || m.usual === undefined ? null : m.usual;
    if (week !== null && !isNumberIn(week, 0, max)) return fail('metrics.week');
    if (usual !== null && !isNumberIn(usual, 0, max)) return fail('metrics.usual');
    metrics.push({ key, week, usual });
  }

  const value: Summary = {
    week: body.week as string,
    is_current: body.is_current,
    wear_days: body.wear_days,
    baseline_weeks: body.baseline_weeks,
    steps: body.steps,
    rhythm: body.rhythm,
    balance: body.balance,
    metrics,
  };

  for (const field of ['steps', 'rhythm', 'balance'] as const) {
    const state = value[field];
    if (state !== 'better' && state !== 'worse') continue;
    const key = STATE_METRIC[field];
    const m = metrics.find((x) => x.key === key);
    if (!m || m.week === null || m.usual === null) return fail(`${field}_without_numbers`);
    const up = m.week > m.usual;
    const down = m.week < m.usual;
    const goodDirection = HIGHER_IS_BETTER[key] ? up : down;
    const badDirection = HIGHER_IS_BETTER[key] ? down : up;
    if (state === 'better' && !goodDirection) return fail(`${field}_direction`);
    if (state === 'worse' && !badDirection) return fail(`${field}_direction`);
  }
  return { ok: true, value };
}

// ---------------------------------------------------------------- 規則（rules.py）

export type Finding = { code: string; type: 'better' | 'worse'; change_text: string };
export type Analysis = {
  /** 資料夠不夠下結論；不夠就不呼叫模型，直接回備援。 */
  dataOk: boolean;
  reason?: 'few_wear_days' | 'few_baseline_weeks' | 'all_pending';
  findings: Finding[];
  /** 能判斷的項目都沒有變化。 */
  allSame: boolean;
};

/**
 * 方向由規則寫死，模型照用不改（PoC 的教訓：v2 出現過把「變長」寫成「降」）。
 * 用語跟 App 三張狀態卡的狀態詞一樣。
 */
const CHANGE_TEXT: Record<Field, Record<'better' | 'worse', string>> = {
  steps: { better: '走路量比平常多', worse: '走路量比平常少一點' },
  rhythm: { better: '步伐節奏比較穩', worse: '步伐節奏比較不穩' },
  balance: { better: '左右平衡比較平均', worse: '左右腳的差距大一點' },
};
const CODE: Record<Field, string> = { steps: 'W1', rhythm: 'W2', balance: 'W3' };

/** 個人基準：基準週數不夠、穿得太少、三項都沒有狀態，都不下結論。 */
export function analyze(s: Summary): Analysis {
  const empty = { findings: [], allSame: false };
  if (s.wear_days < MIN_WEAR_DAYS) return { dataOk: false, reason: 'few_wear_days', ...empty };
  if (s.baseline_weeks < MIN_BASELINE_WEEKS) {
    return { dataOk: false, reason: 'few_baseline_weeks', ...empty };
  }
  const fields = ['steps', 'rhythm', 'balance'] as const;
  const usable = fields.filter((f) => s[f] !== 'pending' && s[f] !== 'one_foot');
  if (usable.length === 0) return { dataOk: false, reason: 'all_pending', ...empty };

  const findings: Finding[] = [];
  for (const f of usable) {
    const state = s[f];
    if (state === 'better' || state === 'worse') {
      findings.push({ code: CODE[f], type: state, change_text: CHANGE_TEXT[f][state] });
    }
  }
  return { dataOk: true, findings, allSame: findings.length === 0 };
}

// ---------------------------------------------------------------- 安全檢查（safety.py）

/**
 * 禁用詞。PoC 的清單全收，再加三批：
 * 1. 這個專案的用語紅線：治療／診斷／處方／風險／預測／預防／退化、疾病名稱、建議就醫、
 *    不說戴了會少跌倒（所以連「跌」「摔」都不准出現）。
 * 2. PoC 允許的例外「醫療專業人員」拿掉：App 的一句話不建議就醫。
 * 3. 每日任務函式的禁用字裡跟健康宣稱有關的（安全、沒問題、復健、改善）。
 */
export const BANNED_WORDS: readonly string[] = [
  // 醫療判斷（PoC）
  '診斷', '治療', '處方', '藥', '病', '症', '風險', '預測', '預防', '失智', '帕金森', '中風', '骨折',
  '肌少', '退化', '惡化', '異常', '危險', '跌倒機率',
  // 責備（PoC）
  '又', '怎麼還', '為什麼不', '都不', '應該要',
  // 就醫與跌倒（本專案紅線）
  '就醫', '看醫', '醫生', '醫師', '醫院', '醫療', '門診', '就診', '專業人員', '諮詢', '跌', '摔',
  // 健康宣稱（每日任務函式的清單）
  '安全', '沒問題', '復健', '改善',
];

const NUM = /\d+(?:\.\d+)?/g;
const CN_DIGIT: Record<string, number> = {
  零: 0, 一: 1, 二: 2, 兩: 2, 三: 3, 四: 4, 五: 5, 六: 6, 七: 7, 八: 8, 九: 9,
};
const CN_NUM_RE =
  /(?:百分之)?([零一二兩三四五六七八九十]+)(?=\s*(?:場|週|周|次|天|成|個|%|分鐘|步))|百分之([零一二兩三四五六七八九十]+)/g;
const KINSHIP = ['阿公', '阿嬤', '阿媽', '爺爺', '奶奶', '外公', '外婆', '爸', '媽'];

function cn2int(s: string | undefined): number | null {
  if (!s) return null;
  if (!s.includes('十')) return s.length === 1 ? (CN_DIGIT[s] ?? null) : null;
  const i = s.indexOf('十');
  const a = s.slice(0, i);
  const b = s.slice(i + 1);
  return (a ? (CN_DIGIT[a] ?? 1) : 1) * 10 + (b ? (CN_DIGIT[b] ?? 0) : 0);
}

function charCount(s: string): number {
  return [...s].length;
}

/** 句子數：「」裡的引語算一句，只剩標點的碎片不算（safety.py sentences）。 */
function sentenceCount(text: string): number {
  const t = text.replace(/「[^」]*」/g, '「引語」');
  return t.split(/(?<=[。！？])/).filter((x) => /[一-鿿A-Za-z0-9]/.test(x)).length;
}

/**
 * 模型沒收到任何數字（見 buildPrompt），所以 safety.py 的「輸出的每個數字都要在輸入找得到」
 * 在這裡就是：一個數字都不准有，阿拉伯數字、國字數字加單位、百分比都算。
 * `allowedNumbers` 留著，要放行數字時（目前沒有）從輸入收集再傳進來。
 */
function numberErrors(text: string, allowedNumbers: ReadonlySet<number>): string[] {
  const errs: string[] = [];
  for (const n of text.match(NUM) ?? []) {
    if (!allowedNumbers.has(Number(n))) errs.push(`輸入沒有的數字 ${n}`);
  }
  for (const m of text.matchAll(CN_NUM_RE)) {
    const v = cn2int(m[1] ?? m[2]);
    if (v !== null && !allowedNumbers.has(v)) errs.push(`輸入沒有的數字 ${m[0]}`);
  }
  if (text.includes('%') || text.includes('％') || text.includes('百分')) {
    errs.push('對長輩不提百分比');
  }
  return errs;
}

/** 各項狀態是某個方向時，句子不准出現相反方向的說法。 */
const OPPOSITE_WORDS: Record<Field, Record<'better' | 'worse', string[]>> = {
  steps: {
    better: ['步數變少', '走得比平常少', '走路量比平常少', '步數減少', '走少了', '走得少'],
    worse: ['步數變多', '走得比平常多', '走路量比平常多', '步數增加', '走多了', '走得多', '多走了'],
  },
  rhythm: {
    better: ['不穩', '不太穩', '不平均', '亂'],
    worse: ['比較穩', '更穩', '變穩', '很穩', '穩穩', '越來越穩'],
  },
  balance: {
    better: ['差距大', '不平均', '不太平均', '歪'],
    worse: ['比較平均', '更平均', '變平均', '很平均', '兩腳一樣'],
  },
};

/** 左右平衡沒有資料（沒穿兩隻、資料不夠）時，句子不能提到它。 */
const BALANCE_MENTION = /左右|平衡|平均|兩腳|雙腳|差距/;

/** 稱讚的字眼：沒有任何一項 better 時不准出現（PoC v3「對長輩的稱讚與資料不符」）。 */
const PRAISE_WORDS = ['進步', '很棒', '真棒', '更好', '變好', '好棒', '厲害', '俐落'];
/** 變差的字眼：沒有任何一項 worse 時不准出現。 */
const WORSE_WORDS = ['變差', '退步', '下降', '變慢', '少一點', '變少'];

/**
 * 一段文字（一句話或白話的一行）不合格的原因；空陣列就是合格。
 * `maxChars` 由呼叫端依一句話或白話決定。
 */
export function checkText(
  text: string,
  s: Summary,
  maxChars: number,
  opts: { oneSentence?: boolean } = {},
): string[] {
  const errs: string[] = [];
  const plain = text.trim();
  if (plain.length === 0) return ['空白'];

  for (const w of BANNED_WORDS) {
    if (plain.includes(w)) errs.push(`禁用詞「${w}」`);
  }
  errs.push(...numberErrors(plain, new Set<number>()));
  if (charCount(plain) > maxChars) errs.push(`太長 ${charCount(plain)} 字`);
  if (opts.oneSentence && sentenceCount(plain) > 1) errs.push(`句數 ${sentenceCount(plain)} 超過 1`);
  if (/[,;:?!()]/.test(plain)) errs.push('半形標點');
  if (plain.includes('「「') || plain.includes('」」')) errs.push('引號重複');
  for (const w of KINSHIP) {
    if (plain.includes(w)) {
      errs.push(`猜測稱謂「${w}」`);
      break;
    }
  }
  if (/[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}]/u.test(plain)) errs.push('表情符號');

  // 方向與稱讚要跟資料一致
  const fields: Field[] = ['steps', 'rhythm', 'balance'];
  const anyBetter = fields.some((f) => s[f] === 'better');
  const anyWorse = fields.some((f) => s[f] === 'worse');
  if (!anyBetter) {
    for (const w of PRAISE_WORDS) if (plain.includes(w)) errs.push(`稱讚與資料不符「${w}」`);
  }
  if (!anyWorse) {
    for (const w of WORSE_WORDS) if (plain.includes(w)) errs.push(`說變差但資料沒有「${w}」`);
  }
  for (const f of fields) {
    const state = s[f];
    if (state === 'better' || state === 'worse') {
      for (const w of OPPOSITE_WORDS[f][state]) {
        if (plain.includes(w)) errs.push(`方向跟資料相反（${f}）「${w}」`);
      }
    }
  }
  if ((s.balance === 'pending' || s.balance === 'one_foot') && BALANCE_MENTION.test(plain)) {
    errs.push('提到沒有資料的左右平衡');
  }
  // 時間用語：上一週的摘要不能寫成「這週」
  if (!s.is_current && /這週|本週|這個禮拜|這禮拜/.test(plain)) errs.push('上一週的資料寫成這週');
  if (s.is_current && /上週|上個禮拜|上禮拜/.test(plain)) errs.push('這一週的資料寫成上週');
  return errs;
}

export type WeeklyOutput = { headline: string; lines: string[] };

/** 模型的整份輸出：不合格的原因（空陣列＝合格），合格時一併回傳整理過（去頭尾空白）的內容。 */
export function checkOutput(
  obj: unknown,
  s: Summary,
): { errors: string[]; output: WeeklyOutput | null } {
  if (!isBag(obj)) return { errors: ['格式不對'], output: null };
  const { headline, lines } = obj;
  if (typeof headline !== 'string') return { errors: ['沒有 headline'], output: null };
  if (
    !Array.isArray(lines) ||
    lines.length !== LINES_COUNT ||
    lines.some((l) => typeof l !== 'string')
  ) {
    return { errors: [`白話要剛好 ${LINES_COUNT} 行`], output: null };
  }
  const out: WeeklyOutput = {
    headline: headline.trim(),
    lines: (lines as string[]).map((l) => l.trim()),
  };
  const errors = [
    ...checkText(out.headline, s, HEADLINE_MAX_CHARS, { oneSentence: true }).map(
      (e) => `一句話：${e}`,
    ),
    ...out.lines.flatMap((l, i) =>
      checkText(l, s, LINE_MAX_CHARS).map((e) => `白話第 ${i + 1} 行：${e}`),
    ),
  ];
  return { errors, output: errors.length === 0 ? out : null };
}

// ---------------------------------------------------------------- 提示詞（prompts.py）

const STATE_WORD: Record<Field, Record<State, string>> = {
  steps: {
    better: '比平常多',
    same: '跟平常一樣',
    worse: '比平常少一點',
    pending: '資料不夠（完全不要提）',
    one_foot: '資料不夠（完全不要提）',
  },
  rhythm: {
    better: '比較穩',
    same: '跟平常一樣',
    worse: '比較不穩',
    pending: '資料不夠（完全不要提）',
    one_foot: '資料不夠（完全不要提）',
  },
  balance: {
    better: '比較平均',
    same: '跟平常一樣',
    worse: '差距大一點',
    pending: '資料不夠（完全不要提）',
    one_foot: '只穿一隻鞋墊，沒有這項（完全不要提）',
  },
};

export const SYSTEM_PROMPT = `你是「銀足」的走路小幫手。每週用一句話，告訴長輩這週走路跟「他自己平常」比，有什麼不一樣。
你只能根據〈本週摘要〉寫，摘要沒有的事一律不寫，不得自己加任何數字、原因或推測。

輸出兩樣東西：
1. headline：一句話，${HEADLINE_ASK_CHARS} 個字以內，只能一句，口語、親切，像晚輩跟長輩說話。
2. lines：剛好三行白話，每行 ${LINE_ASK_CHARS} 個字以內。
   第一行說走路量；第二行說步伐節奏與左右平衡；第三行是一句溫和的邀請，請長輩照平常的步調動一動，不給壓力、不下指令。

硬性規則：
1. 只能用這幾種說法描述：走路量「比平常多／比平常少一點」、步伐節奏「比較穩／比較不穩」、左右平衡「比較平均／差距大一點」、「跟平常一樣」。一律是跟他自己平常比，不跟別人比，不評分、不分等級。
2. 摘要裡標「完全不要提」的項目，整段文字都不能提到它。
3. 三項都「跟平常一樣」時，就說這週跟平常差不多。
4. 不寫任何數字：阿拉伯數字、國字數字（例如三天、兩週）、百分比都不行。
5. 不得出現治療、診斷、處方、風險、預測、預防、退化、惡化、異常、危險、疾病名稱、藥物。不建議看醫生或就醫，不要提醫療。不說戴鞋墊會比較不容易跌倒，也不要出現「跌」「摔」這兩個字。
6. 語氣溫和，不責備、不嚇人、不誇大。不要用「又」「怎麼還」「都不」「應該要」。「比平常少一點」「比較不穩」只是平靜地說，不加感嘆。
7. 摘要沒有任何一項變好時，不要稱讚（不要寫進步、很棒、厲害）。
8. 用台灣慣用的繁體中文，標點一律全形，不用表情符號。不問問題。
9. 沒有性別與親屬關係的資料：不要寫阿公、阿嬤、爺爺、奶奶、爸、媽。要稱呼就用「您」，也可以不稱呼。
10. 時間用語照摘要的「說的是」：寫「這週」就用「這週」，寫「上週」就用「上週」。

範例（摘要：說的是這週；走路量比平常多、步伐節奏比較穩、左右平衡跟平常一樣）：
{"headline":"這週走得比平常多，節奏也比較穩。","lines":["這週走路量比平常多。","步伐節奏比較穩，左右平衡跟平常一樣。","今天照自己的步調，一起動一動吧。"]}
範例（摘要：說的是這週；三項都跟平常一樣）：
{"headline":"這週跟平常差不多。","lines":["這週走路量跟平常一樣。","步伐節奏、左右平衡也跟平常一樣。","維持自己的步調就好，一起動一動吧。"]}`;

/** 給模型的使用者訊息：只有三個狀態詞與「說的是哪一週」，沒有任何數字、日期、帳號。 */
export function buildPrompt(s: Summary): { system: string; user: string } {
  const lines = [
    `說的是：${s.is_current ? '這週' : '上週'}`,
    `走路量（每天步數）：${STATE_WORD.steps[s.steps]}`,
    `步伐節奏：${STATE_WORD.rhythm[s.rhythm]}`,
    `左右平衡：${STATE_WORD.balance[s.balance]}`,
  ];
  return { system: SYSTEM_PROMPT, user: lines.join('\n') };
}

/**
 * 退回重寫：原本的摘要，加上上一次不合格的原因。
 * 原因都是 checkText 寫的固定句子，不含使用者資料。
 */
export function buildRetryPrompt(s: Summary, errors: string[]): { system: string; user: string } {
  const base = buildPrompt(s);
  const why = [...new Set(errors)].slice(0, 6).join('；');
  return {
    system: base.system,
    user: `${base.user}\n\n上一次的回答不合格：${why}。請照規則重寫，一樣輸出 headline 與三行 lines。`,
  };
}

// ---------------------------------------------------------------- 已存在的列

/**
 * 這份摘要的「狀態簽名」：三個狀態詞＋這週／上週。存在 payload.sig，同一週後來狀態變了
 * （週二「比平常多」、週日變「跟平常一樣」）就要重寫，不然整週都回舊句子（12/1 實測抓到）。
 */
export function stateSig(s: Summary): string {
  return `${s.steps}|${s.rhythm}|${s.balance}|${s.is_current ? 1 : 0}`;
}
/** 同一人同一週最多寫幾次（第一次＋狀態變了重寫）。 */
export const MAX_WRITES_PER_WEEK = 3;

export type ExistingRow = { status: string; payload: unknown; created_at: string };
export type RowVerdict =
  | { kind: 'ai'; output: WeeklyOutput }
  | { kind: 'changed'; writes: number }
  | { kind: 'failed' }
  | { kind: 'busy' }
  | { kind: 'stale' };

/**
 * 呼叫者這一週已有的列怎麼處理（跟 daily-missions 的 classifyRow 同一套）：
 * done 且內容還是合格 → 直接回；done 但內容不合格、failed → 備援；
 * pending 不到一分鐘 → busy；pending 超過一分鐘 → stale，index.ts 可以用條件式 update 接手。
 * 時間讀不出來的 pending 當 busy，不當 stale，壞掉的列不會造成第二次呼叫。
 * 取出已存的內容時用同一組檢查再驗一次，所以日後收緊禁用詞時不會放出舊的壞內容。
 */
export function classifyRow(row: ExistingRow, nowMs: number, s: Summary): RowVerdict {
  if (row.status === 'done') {
    const p = isBag(row.payload) ? row.payload : {};
    const writes = typeof p.n === 'number' ? p.n : 1;
    // 狀態變了：還有次數就重寫，沒次數就回備援（不回跟現在狀態不符的舊句子）。舊列沒有 sig 當作相符。
    if (typeof p.sig === 'string' && p.sig !== stateSig(s)) {
      return writes < MAX_WRITES_PER_WEEK ? { kind: 'changed', writes } : { kind: 'failed' };
    }
    const { output } = checkOutput(row.payload, s);
    return output ? { kind: 'ai', output } : { kind: 'failed' };
  }
  if (row.status === 'pending') {
    const created = Date.parse(row.created_at);
    if (Number.isNaN(created)) return { kind: 'busy' };
    return nowMs - created >= PENDING_STALE_MS ? { kind: 'stale' } : { kind: 'busy' };
  }
  return { kind: 'failed' };
}
