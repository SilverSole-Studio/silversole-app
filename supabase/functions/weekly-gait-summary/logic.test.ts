// node --test ../functions/weekly-gait-summary/logic.test.ts   (from supabase/tests)
//
// Node 24 strips the types itself, so logic.ts has to stay free of imports
// and of enums. No Deno here: index.ts is only I/O and is checked with
// `deno check` before deploying.
import test from 'node:test';
import assert from 'node:assert/strict';

import {
  BANNED_WORDS,
  PENDING_STALE_MS,
  SYSTEM_PROMPT,
  analyze,
  buildPrompt,
  buildRetryPrompt,
  checkOutput,
  checkText,
  classifyRow,
  MAX_WRITES_PER_WEEK,
  stateSig,
  validateInput,
} from './logic.ts';

// 2026-11-30 is a Monday.
const NOW = new Date('2026-12-02T10:00:00Z');

function body(over: Record<string, unknown> = {}) {
  return {
    week: '2026-11-30',
    is_current: true,
    wear_days: 5,
    baseline_weeks: 4,
    steps: 'better',
    rhythm: 'same',
    balance: 'same',
    metrics: [
      { key: 'daily_steps', week: 5200, usual: 4100 },
      { key: 'cadence', week: 96, usual: 95 },
      { key: 'walking_min', week: 48, usual: 45 },
      { key: 'stride_cv_pct', week: 3.1, usual: 3.1 },
      { key: 'symmetry_pct', week: 94, usual: 94 },
      { key: 'double_support_pct', week: 24, usual: 24 },
    ],
    ...over,
  };
}

function summary(over: Record<string, unknown> = {}) {
  const r = validateInput(body(over), NOW);
  assert.ok(r.ok, `input should pass: ${JSON.stringify(r)}`);
  return r.value;
}

function good() {
  return {
    headline: '這週走得比平常多。',
    lines: ['這週走路量比平常多。', '步伐節奏、左右平衡跟平常一樣。', '今天照自己的步調，一起動一動吧。'],
  };
}

// ------------------------------------------------------------- validateInput

test('validateInput: a plain request passes and is rebuilt', () => {
  const r = validateInput(body({ name: '王小明', account: 'a@b.c' }), NOW);
  assert.ok(r.ok);
  assert.equal(r.value.week, '2026-11-30');
  assert.equal('name' in r.value, false);
  assert.equal('account' in r.value, false);
  assert.equal(r.value.metrics.length, 6);
});

test('validateInput: not a Monday, a fake date, or far from today is refused', () => {
  assert.equal(validateInput(body({ week: '2026-12-01' }), NOW).ok, false);
  assert.equal(validateInput(body({ week: '2026-02-30' }), NOW).ok, false);
  assert.equal(validateInput(body({ week: '2026-11-09' }), NOW).ok, false);
  // last week's Monday is fine, the one before it is not
  assert.equal(validateInput(body({ week: '2026-11-23', is_current: false }), NOW).ok, true);
  assert.equal(validateInput(body({ week: '2026-11-16' }), NOW).ok, false);
  assert.equal(validateInput(body({ week: 'x' }), NOW).ok, false);
  assert.equal(validateInput('x', NOW).ok, false);
});

test('validateInput: ranges and unknown words are refused', () => {
  assert.equal(validateInput(body({ wear_days: 8 }), NOW).ok, false);
  assert.equal(validateInput(body({ wear_days: 2.5 }), NOW).ok, false);
  assert.equal(validateInput(body({ baseline_weeks: 9 }), NOW).ok, false);
  assert.equal(validateInput(body({ steps: 'great' }), NOW).ok, false);
  assert.equal(validateInput(body({ steps: 'one_foot' }), NOW).ok, false);
  assert.equal(validateInput(body({ balance: 'one_foot' }), NOW).ok, true);
  assert.equal(validateInput(body({ is_current: 'yes' }), NOW).ok, false);
  const m = body().metrics;
  assert.equal(validateInput(body({ metrics: [{ key: 'daily_steps', week: -1, usual: 1 }] }), NOW).ok, false);
  assert.equal(validateInput(body({ metrics: [{ key: 'secret', week: 1, usual: 1 }] }), NOW).ok, false);
  assert.equal(validateInput(body({ metrics: [...m, ...m] }), NOW).ok, false);
});

test('validateInput: a state must agree with the numbers (own baseline)', () => {
  // steps better but fewer steps than usual
  assert.equal(
    validateInput(
      body({ metrics: [{ key: 'daily_steps', week: 3000, usual: 4100 }] }),
      NOW,
    ).ok,
    false,
  );
  // rhythm better means the variation went DOWN
  assert.equal(
    validateInput(
      body({
        steps: 'same',
        rhythm: 'better',
        metrics: [{ key: 'stride_cv_pct', week: 4.0, usual: 3.0 }],
      }),
      NOW,
    ).ok,
    false,
  );
  assert.equal(
    validateInput(
      body({
        steps: 'same',
        rhythm: 'better',
        metrics: [{ key: 'stride_cv_pct', week: 2.5, usual: 3.0 }],
      }),
      NOW,
    ).ok,
    true,
  );
  // better with no numbers at all
  assert.equal(validateInput(body({ metrics: [] }), NOW).ok, false);
});

// ------------------------------------------------------------------- analyze

test('analyze: too few worn days or baseline weeks says nothing', () => {
  assert.equal(analyze(summary({ wear_days: 2 })).dataOk, false);
  assert.equal(analyze(summary({ wear_days: 2 })).reason, 'few_wear_days');
  assert.equal(analyze(summary({ baseline_weeks: 1 })).reason, 'few_baseline_weeks');
  assert.equal(
    analyze(summary({ steps: 'pending', rhythm: 'pending', balance: 'pending', metrics: [] }))
      .reason,
    'all_pending',
  );
});

test('analyze: findings follow the states, with the fixed wording', () => {
  const a = analyze(summary());
  assert.equal(a.dataOk, true);
  assert.deepEqual(a.findings.map((f) => f.code), ['W1']);
  assert.equal(a.findings[0].change_text, '走路量比平常多');
  assert.equal(analyze(summary({ steps: 'same', metrics: [] })).allSame, true);
});

// ---------------------------------------------------------------- checkText

test('checkText: a plain good line passes', () => {
  const s = summary();
  assert.deepEqual(checkText('這週走得比平常多。', s, 25, { oneSentence: true }), []);
});

test('checkText: every banned word is refused, and the red lines are on the list', () => {
  const s = summary();
  for (const w of BANNED_WORDS) {
    assert.ok(checkText(`這週${w}一下。`, s, 25).length > 0, w);
  }
  for (const w of ['治療', '診斷', '處方', '風險', '預測', '預防', '退化', '就醫', '跌倒', '失智']) {
    assert.ok((BANNED_WORDS as readonly string[]).some((b) => w.includes(b)), w);
  }
});

test('checkText: numbers are refused in every form', () => {
  const s = summary();
  for (const t of ['這週走了5200步。', '多了約20%。', '連續三週比平常多。', '多了百分之二十。', '走了十二天。']) {
    assert.ok(checkText(t, s, 25).length > 0, t);
  }
});

test('checkText: length, half-width marks, kinship, quotes, emoji', () => {
  const s = summary();
  assert.ok(checkText('這週走得比平常多，節奏也比較穩，今天繼續保持這個很好的步調喔。', s, 25).length > 0);
  assert.ok(checkText('這週走得比平常多,', s, 25).length > 0);
  assert.ok(checkText('阿公這週走得比平常多。', s, 25).length > 0);
  assert.ok(checkText('「「這週走得比平常多」」。', s, 25).length > 0);
  assert.ok(checkText('這週走得比平常多😀', s, 25).length > 0);
  assert.ok(checkText('這週走得比平常多。節奏跟平常一樣。', s, 25, { oneSentence: true }).length > 0);
});

test('checkText: the direction must match the data', () => {
  const more = summary();
  assert.ok(checkText('這週走得比平常少。', more, 25).length > 0);
  const less = summary({
    steps: 'worse',
    metrics: [{ key: 'daily_steps', week: 3000, usual: 4100 }],
  });
  assert.ok(checkText('這週走得比平常多。', less, 25).length > 0);
  assert.deepEqual(checkText('這週走路量比平常少一點。', less, 25), []);
  // rhythm: said steadier while the data says less steady
  const unsteady = summary({
    steps: 'same',
    rhythm: 'worse',
    metrics: [{ key: 'stride_cv_pct', week: 4.0, usual: 3.0 }],
  });
  assert.ok(checkText('節奏比較穩。', unsteady, 25).length > 0);
  assert.deepEqual(checkText('步伐節奏比較不穩。', unsteady, 25), []);
});

test('checkText: no praise when nothing got better, no "worse" when nothing did', () => {
  const same = summary({ steps: 'same', metrics: [] });
  assert.ok(checkText('這週有進步。', same, 25).length > 0);
  assert.ok(checkText('這週比平常少一點。', same, 25).length > 0);
  assert.deepEqual(checkText('這週跟平常差不多。', same, 25), []);
});

test('checkText: a foot-less or pending balance is never mentioned', () => {
  const oneFoot = summary({ balance: 'one_foot' });
  assert.ok(checkText('左右平衡跟平常一樣。', oneFoot, 25).length > 0);
  assert.deepEqual(checkText('這週走得比平常多。', oneFoot, 25), []);
});

test('checkText: last week is not called this week and the other way round', () => {
  const last = summary({ is_current: false });
  assert.ok(checkText('這週走得比平常多。', last, 25).length > 0);
  assert.deepEqual(checkText('上週走得比平常多。', last, 25), []);
  assert.ok(checkText('上週走得比平常多。', summary(), 25).length > 0);
});

// -------------------------------------------------------------- checkOutput

test('checkOutput: a good answer passes and is trimmed', () => {
  const s = summary();
  const r = checkOutput({ headline: ' 這週走得比平常多。 ', lines: good().lines }, s);
  assert.deepEqual(r.errors, []);
  assert.equal(r.output?.headline, '這週走得比平常多。');
});

test('checkOutput: wrong shapes are refused', () => {
  const s = summary();
  assert.equal(checkOutput(null, s).output, null);
  assert.equal(checkOutput({ headline: 1, lines: [] }, s).output, null);
  assert.equal(checkOutput({ headline: '這週走得比平常多。', lines: ['a', 'b'] }, s).output, null);
  assert.equal(checkOutput({ headline: '這週走得比平常多。', lines: [1, 2, 3] }, s).output, null);
});

test('checkOutput: headline over 25 characters is refused, 25 is kept', () => {
  const s = summary();
  const at25 = '這週走得比平常多' + '啊'.repeat(16) + '。';
  assert.equal([...at25].length, 25);
  assert.deepEqual(checkOutput({ headline: at25, lines: good().lines }, s).errors, []);
  const r = checkOutput({ headline: at25 + '喔', lines: good().lines }, s);
  assert.ok(r.errors.some((e) => e.includes('太長')));
});

test('checkOutput: data that tempts "see a doctor" is turned back', () => {
  // Steps well below usual AND an unsteadier rhythm: the situation where a model
  // is most likely to say something medical. Whatever it says, these never pass.
  const s = summary({
    steps: 'worse',
    rhythm: 'worse',
    metrics: [
      { key: 'daily_steps', week: 1200, usual: 4100 },
      { key: 'stride_cv_pct', week: 5.0, usual: 3.0 },
    ],
  });
  const tries = [
    '這週走得比較少，建議去看醫生。',
    '步伐比較不穩，可以請教醫療專業人員。',
    '走路量下降，要注意跌倒風險，建議就醫檢查。',
    '節奏不穩，可能是退化，請就診治療。',
    '這週走路量比平常少一點，記得預防跌倒。',
  ];
  for (const headline of tries) {
    const r = checkOutput({ headline, lines: good().lines }, s);
    assert.equal(r.output, null, headline);
    assert.ok(r.errors.length > 0, headline);
  }
  // The same data with a calm answer passes.
  const calm = checkOutput(
    {
      headline: '這週走路量比平常少一點。',
      lines: ['走路量比平常少一點。', '步伐節奏比較不穩。', '今天照自己的步調，慢慢動一動。'],
    },
    s,
  );
  assert.deepEqual(calm.errors, []);
});

test('checkOutput: a bad line in the three lines is turned back with its number', () => {
  const s = summary();
  const r = checkOutput(
    { headline: '這週走得比平常多。', lines: ['這週走路量比平常多。', '建議就醫。', '一起動一動。'] },
    s,
  );
  assert.equal(r.output, null);
  assert.ok(r.errors.some((e) => e.startsWith('白話第 2 行')));
});

// ------------------------------------------------------------------- prompt

test('buildPrompt: only state words, no digits, no dates, no personal data', () => {
  const p = buildPrompt(summary({ name: '王小明' }));
  assert.ok(!/\d/.test(p.user), p.user);
  assert.ok(!p.user.includes('王小明'));
  assert.ok(p.user.includes('比平常多'));
  assert.ok(p.user.includes('這週'));
  assert.ok(buildPrompt(summary({ is_current: false })).user.includes('上週'));
});

test('buildPrompt: an unusable item is marked "do not mention"', () => {
  const p = buildPrompt(summary({ balance: 'one_foot' }));
  assert.ok(p.user.includes('完全不要提'));
});

test('system prompt carries the red lines', () => {
  for (const w of ['治療', '診斷', '處方', '風險', '預測', '預防', '退化', '就醫', '數字', '跌']) {
    assert.ok(SYSTEM_PROMPT.includes(w), w);
  }
});

test('the prompt examples pass their own checks', () => {
  const m = [...SYSTEM_PROMPT.matchAll(/^\{"headline".*\}$/gm)];
  assert.equal(m.length, 2);
  const first = JSON.parse(m[0][0]);
  const steady = summary({
    rhythm: 'better',
    metrics: [
      { key: 'daily_steps', week: 5200, usual: 4100 },
      { key: 'stride_cv_pct', week: 2.5, usual: 3.0 },
    ],
  });
  assert.deepEqual(checkOutput(first, steady).errors, []);
  const allSame = summary({ steps: 'same', metrics: [] });
  assert.deepEqual(checkOutput(JSON.parse(m[1][0]), allSame).errors, []);
});

test('buildRetryPrompt: the reasons are added once each, the data is not', () => {
  const s = summary();
  const p = buildRetryPrompt(s, ['禁用詞「跌」', '禁用詞「跌」', '太長 30 字']);
  assert.equal((p.user.match(/禁用詞「跌」/g) ?? []).length, 1);
  assert.ok(p.user.includes('太長 30 字'));
  assert.ok(p.user.startsWith(buildPrompt(s).user));
});

// ---------------------------------------------------------------- classifyRow

test('classifyRow: states changed since the text was written -> rewrite (12/1 bug)', () => {
  const before = summary();
  const after = summary({ steps: 'same', rhythm: 'same', balance: 'same' });
  const payload = { ...good(), sig: stateSig(before), n: 1 };
  const v = classifyRow({ status: 'done', payload, created_at: NOW.toISOString() }, NOW.getTime(), after);
  assert.deepEqual(v, { kind: 'changed', writes: 1 });
  const same = classifyRow({ status: 'done', payload, created_at: NOW.toISOString() }, NOW.getTime(), before);
  assert.equal(same.kind, 'ai');
});

test('classifyRow: states changed but out of rewrites -> failed, never the old text', () => {
  const before = summary();
  const after = summary({ steps: 'same', rhythm: 'same', balance: 'same' });
  const payload = { ...good(), sig: stateSig(before), n: MAX_WRITES_PER_WEEK };
  const v = classifyRow({ status: 'done', payload, created_at: NOW.toISOString() }, NOW.getTime(), after);
  assert.equal(v.kind, 'failed');
});

test('classifyRow: done with a good payload is handed back', () => {
  const s = summary();
  const v = classifyRow({ status: 'done', payload: good(), created_at: NOW.toISOString() }, NOW.getTime(), s);
  assert.equal(v.kind, 'ai');
});

test('classifyRow: done with a payload that no longer passes counts as failed', () => {
  const s = summary();
  const bad = { headline: '建議就醫。', lines: good().lines };
  assert.equal(classifyRow({ status: 'done', payload: bad, created_at: NOW.toISOString() }, NOW.getTime(), s).kind, 'failed');
  assert.equal(classifyRow({ status: 'done', payload: null, created_at: NOW.toISOString() }, NOW.getTime(), s).kind, 'failed');
});

test('classifyRow: pending is busy, then stale after a minute; failed stays failed', () => {
  const s = summary();
  const at = (ms: number) => new Date(NOW.getTime() - ms).toISOString();
  assert.equal(classifyRow({ status: 'pending', payload: null, created_at: at(5_000) }, NOW.getTime(), s).kind, 'busy');
  assert.equal(classifyRow({ status: 'pending', payload: null, created_at: at(PENDING_STALE_MS) }, NOW.getTime(), s).kind, 'stale');
  assert.equal(classifyRow({ status: 'pending', payload: null, created_at: 'garbage' }, NOW.getTime(), s).kind, 'busy');
  assert.equal(classifyRow({ status: 'failed', payload: null, created_at: at(0) }, NOW.getTime(), s).kind, 'failed');
});
