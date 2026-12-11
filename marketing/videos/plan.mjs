// 動画1本ぶんの「台本」を作る：問題・分かれ道・まちがいの道・時間割・効果音の予定
// 問題はアプリと同じ生成器（ios/Hitofude/Resources/Generator.js）で、同じ seed なら同じ問題になる。
import fs from 'node:fs';
import vm from 'node:vm';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const GENERATOR = path.join(here, '../../ios/Hitofude/Resources/Generator.js');

export const FPS = 30;
export const DURATION = 12; // 秒

const DEFAULT_TEXT = {
  question: { hook: '1から36まで\n全部一筆でつなげる？' },
  fail: { hook: 'ここで詰んだ…', retry: 'どこで間違えた？' },
  choice: '次は A？ B？',
  answer: '正解は {ans}！',
  reason: '{wrong}だと、残りのマスを\n一筆で回れない',
  tomorrow: '正解は明日の動画で！',
  tomorrowSub: 'A か B か、コメントで',
  deadEnd: '行き止まり',
  cta: 'きょうの1問は\nチャンネルのリンクから無料で',
  brand: 'ヒトフデ',
};

function loadGenerator() {
  const ctx = {};
  vm.createContext(ctx);
  vm.runInContext(fs.readFileSync(GENERATOR, 'utf8') + ';this.nativePuzzle=nativePuzzle;', ctx);
  return ctx.nativePuzzle;
}

const key = (r, c) => r + ',' + c;

// 分かれ道を探す：j 番目（0始まり）の手前で、正しいマス以外にも進めそうなマスがあるところ
function findChoice(p, wantFail) {
  const N = p.path.length;
  const clueAt = new Map(p.clues.map(c => [key(c.row, c.column), c.value]));
  const cells = p.path.map(q => [q.row, q.column]);
  const nb = (r, c) => [[r + 1, c], [r - 1, c], [r, c + 1], [r, c - 1]].filter(([a, b]) => a >= 0 && b >= 0 && a < p.size && b < p.size);
  // まちがいの道：clue に矛盾しない範囲で、行き先の少ないマスから選んで進み、詰まるまで
  const wrongRoute = (j, first) => {
    const used = new Set(cells.slice(0, j).map(([r, c]) => key(r, c)));
    const ok = (r, c, step) => !used.has(key(r, c)) && (!clueAt.has(key(r, c)) || clueAt.get(key(r, c)) === step);
    const route = [first];
    used.add(key(...first));
    for (;;) {
      const step = j + route.length + 1; // 次に置く数（1始まり）
      const [r, c] = route[route.length - 1];
      const opts = nb(r, c).filter(([a, b]) => ok(a, b, step));
      if (!opts.length || step > N) break;
      opts.sort((x, y) => nb(...x).filter(([a, b]) => ok(a, b, step + 1)).length - nb(...y).filter(([a, b]) => ok(a, b, step + 1)).length);
      route.push(opts[0]);
      used.add(key(...opts[0]));
    }
    return route;
  };
  const order = [];
  const mid = Math.round(N * 0.6);
  for (let d = 0; d < N; d++) for (const j of [mid + d, mid - d]) if (j >= Math.round(N * 0.4) && j <= Math.round(N * 0.8) && !order.includes(j)) order.push(j);
  for (const j of order) {
    const [nr, nc] = cells[j];
    if (clueAt.has(key(nr, nc))) continue; // 正解のマスに数字があると答えが見えてしまう
    const visited = new Set(cells.slice(0, j).map(([r, c]) => key(r, c)));
    const [r, c] = cells[j - 1];
    const wrongs = nb(r, c).filter(([a, b]) => !visited.has(key(a, b)) && !(a === nr && b === nc) && !clueAt.has(key(a, b)));
    for (const w of wrongs) {
      const route = wrongRoute(j, w);
      if (j + route.length >= N) continue; // 念のため：最後まで行けてしまう道は使わない
      if (wantFail && (route.length < 2 || route.length > 8)) continue;
      return { j, wrong: w, wrongRoute: route };
    }
  }
  throw new Error('この seed では分かれ道が見つかりませんでした。seed を変えてください');
}

export function makePlan(ep) {
  const nativePuzzle = loadGenerator();
  const size = ep.size || 6;
  const p = JSON.parse(nativePuzzle(size, ep.difficulty || 'medium', ep.seed));
  const type = ep.type || 'question'; // question（問いかけ型）/ fail（失敗から型）
  const ending = ep.ending || 'answer'; // answer（動画の中で正解）/ tomorrow（正解は明日）
  const ch = findChoice(p, type === 'fail');
  const N = p.path.length;
  const correctLabel = ep.answer || 'A';
  const wrongLabel = correctLabel === 'A' ? 'B' : 'A';
  const text = JSON.parse(JSON.stringify(DEFAULT_TEXT));
  for (const [k, v] of Object.entries(ep.text || {})) text[k] = v;
  const fill = s => s.replaceAll('{ans}', correctLabel).replaceAll('{wrong}', wrongLabel);

  // 時間割（秒）
  const T = {};
  const steps = []; // {t, kind:'add'|'remove', cell, idx, wrong}
  const sounds = []; // {t, kind, idx?}
  const cells = p.path.map(q => [q.row, q.column]);
  if (type === 'question') {
    T.hookEnd = 5.8;
    const a = 0.7, b = 5.5;
    for (let k = 0; k < ch.j; k++) steps.push({ t: a + (b - a) * k / Math.max(1, ch.j - 1), kind: 'add', cell: cells[k], idx: k });
  } else {
    T.hookEnd = 4.8;
    const route = [...cells.slice(0, ch.j), ...ch.wrongRoute];
    const a = 0.5, b = 3.4;
    route.forEach((cell, k) => steps.push({ t: a + (b - a) * k / (route.length - 1), kind: 'add', cell, idx: k, wrong: k >= ch.j }));
    T.deadEnd = 3.7;
    sounds.push({ t: T.deadEnd, kind: 'buzz' });
    const r0 = 4.3, r1 = 4.9;
    for (let k = ch.wrongRoute.length - 1; k >= 0; k--) steps.push({ t: r0 + (r1 - r0) * (ch.wrongRoute.length - 1 - k) / Math.max(1, ch.wrongRoute.length - 1), kind: 'remove', idx: ch.j + k });
    sounds.push({ t: r0, kind: 'rewind' });
  }
  T.choice = 5.9;
  T.count = [6.3, 7.1, 7.9];
  sounds.push({ t: T.choice, kind: 'question' });
  T.count.forEach(t => sounds.push({ t, kind: 'count' }));
  T.reveal = 8.8;
  if (ending === 'answer') {
    sounds.push({ t: T.reveal, kind: 'answer' });
    const a = 9.2, b = 10.5;
    for (let k = ch.j; k < N; k++) steps.push({ t: a + (b - a) * (k - ch.j) / Math.max(1, N - 1 - ch.j), kind: 'add', cell: cells[k], idx: k, fast: true });
    T.complete = 10.6;
    sounds.push({ t: T.complete, kind: 'complete' });
  } else {
    sounds.push({ t: T.reveal, kind: 'tomorrow' });
  }
  T.cta = 11.0;
  sounds.push({ t: T.cta, kind: 'cta' });
  for (const s of steps) if (s.kind === 'add') sounds.push({ t: s.t, kind: s.wrong ? 'stepWrong' : 'step', idx: s.idx, n: N });

  return {
    size, N, type, ending, theme: ep.theme || 'light',
    clues: p.clues.map(c => ({ cell: [c.row, c.column], value: c.value })),
    choice: {
      j: ch.j, from: cells[ch.j - 1],
      correct: { cell: cells[ch.j], label: correctLabel },
      wrong: { cell: ch.wrong, label: wrongLabel },
    },
    steps: steps.sort((x, y) => x.t - y.t),
    sounds: sounds.sort((x, y) => x.t - y.t),
    T,
    text: {
      hook: type === 'question' ? text.question.hook : text.fail.hook,
      retry: text.fail.retry,
      choice: text.choice,
      answer: fill(text.answer),
      reason: fill(text.reason),
      tomorrow: text.tomorrow,
      tomorrowSub: text.tomorrowSub,
      deadEnd: text.deadEnd,
      cta: text.cta,
      brand: text.brand,
    },
  };
}
