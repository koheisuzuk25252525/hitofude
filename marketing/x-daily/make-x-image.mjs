// Xの「きょうの1問」用の画像（960×1200）を作る。問題はアプリ・Web版と同じ生成器で、日付のseedから作るので、
// 遊ぶリンク https://minnano-idea.github.io/hitofude/#c-d-YYYYMMDD-300 と同じ問題になる。
// 使い方：node marketing/x-daily/make-x-image.mjs 2026-12-14 [2026-12-20]
//   → marketing/x-daily/output/2026-12-14.jpg と、投稿文 2026-12-14.txt を作る（終わりの日付を付けるとその日まで毎日分）
// 必要なもの：Node.js、Playwright（Chromium）
import fs from 'node:fs';
import vm from 'node:vm';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const { chromium } = require('playwright');
const here = path.dirname(fileURLToPath(import.meta.url));
const GENERATOR = path.join(here, '../../ios/Hitofude/Resources/Generator.js');
// 第何問かの数え方：12/9 を第1問とする（12/12が第4問・12/13が第5問）
const FIRST_DAY = new Date(2026, 11, 9);

function loadGenerator() {
  const ctx = {};
  vm.createContext(ctx);
  vm.runInContext(fs.readFileSync(GENERATOR, 'utf8') + ';this.nativePuzzle=nativePuzzle;', ctx);
  return ctx.nativePuzzle;
}

const [from, to = from] = process.argv.slice(2);
if (!from) { console.error('使い方：node make-x-image.mjs 2026-12-14 [2026-12-20]'); process.exit(1); }
const parse = s => { const [y, m, d] = s.split('-').map(Number); return new Date(y, m - 1, d); };
const days = [];
for (let d = parse(from); d <= parse(to); d.setDate(d.getDate() + 1)) days.push(new Date(d));

const nativePuzzle = loadGenerator();
const outDir = path.join(here, 'output');
fs.mkdirSync(outDir, { recursive: true });
const browser = await chromium.launch();
const page = await browser.newPage({ viewport: { width: 960, height: 1200 } });

for (const d of days) {
  const y = d.getFullYear(), m = d.getMonth() + 1, day = d.getDate();
  const seed = y * 10000 + m * 100 + day;
  const p = JSON.parse(nativePuzzle(6, 'medium', seed));
  const n = Math.round((d - FIRST_DAY) / 86400000) + 1;
  const iso = `${y}-${String(m).padStart(2, '0')}-${String(day).padStart(2, '0')}`;
  const html = fs.readFileSync(path.join(here, 'template.html'), 'utf8')
    .replace('__DATA__', JSON.stringify({ label: `きょうの1問  ${m}/${day}`, size: p.size, clues: p.clues }));
  await page.setContent(html);
  await page.evaluate(async () => { await document.fonts.ready; });
  await page.screenshot({ path: path.join(outDir, iso + '.jpg'), type: 'jpeg', quality: 92 });
  const text = [
    `きょうの1問 第${n}問（${m}/${day}）`,
    '1から36まで、たて・よこのとなりのマスへ一筆でつなごう。すべてのマスを1回ずつ通ります。',
    '目標は5分。ここでそのまま遊べます👇',
    `https://minnano-idea.github.io/hitofude/#c-d-${seed}-300`,
    '解けたら、友だちに送って勝負してみて',
    '#ヒトフデ #パズル #脳トレ',
  ].join('\n');
  fs.writeFileSync(path.join(outDir, iso + '.txt'), text + '\n');
  console.log(`できました：${iso}（第${n}問・seed ${seed}・ヒント ${p.clues.map(c => c.value).sort((a, b) => a - b).join(',')}）`);
}
await browser.close();
