// SNS用の縦動画（1080×1920・12秒）を作る。
// 使い方：node marketing/videos/make-video.mjs marketing/videos/episodes/<名前>.json [出力先.mp4]
// 必要なもの：Node.js、Playwright（Chromium）、ffmpeg
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawn } from 'node:child_process';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { createRequire } from 'node:module';
import { makePlan, FPS, DURATION } from './plan.mjs';
import { renderSounds } from './sound.mjs';

const require = createRequire(import.meta.url);
const { chromium } = require('playwright');
const here = path.dirname(fileURLToPath(import.meta.url));

const epPath = process.argv[2];
if (!epPath) {
  console.error('使い方：node marketing/videos/make-video.mjs <episodes/〇〇.json> [出力先.mp4]');
  process.exit(1);
}
const ep = JSON.parse(fs.readFileSync(epPath, 'utf8'));
const out = process.argv[3] || path.join(here, 'output', path.basename(epPath, '.json') + '.mp4');
fs.mkdirSync(path.dirname(out), { recursive: true });

const plan = makePlan(ep);
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'hitofude-video-'));
const wav = path.join(tmp, 'audio.wav');
renderSounds(plan.sounds, DURATION, wav);

const browser = await chromium.launch();
const page = await browser.newPage({ viewport: { width: 1080, height: 1920 }, deviceScaleFactor: 1 });
await page.goto(pathToFileURL(path.join(here, 'render.html')).href);
await page.evaluate(async () => { await document.fonts.ready; });
await page.evaluate(p => window.setup(p), plan);

const ff = spawn('ffmpeg', [
  '-y', '-loglevel', 'error',
  '-framerate', String(FPS), '-f', 'image2pipe', '-c:v', 'png', '-i', '-',
  '-i', wav,
  '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '18', '-pix_fmt', 'yuv420p',
  '-c:a', 'aac', '-b:a', '160k', '-shortest', '-movflags', '+faststart',
  out,
], { stdio: ['pipe', 'inherit', 'inherit'] });

const frames = Math.round(FPS * DURATION);
const canvas = await page.$('#c');
for (let i = 0; i < frames; i++) {
  await page.evaluate(t => window.draw(t), i / FPS);
  const png = await canvas.screenshot({ type: 'png' });
  if (!ff.stdin.write(png)) await new Promise(r => ff.stdin.once('drain', r));
  if (ep.poster === i / FPS) fs.writeFileSync(out.replace(/\.mp4$/, '.png'), png);
}
ff.stdin.end();
await new Promise((res, rej) => ff.on('close', c => (c === 0 ? res() : rej(new Error('ffmpeg が失敗しました：' + c)))));
await browser.close();
fs.rmSync(tmp, { recursive: true, force: true });
console.log(`できました：${out}（問題 seed ${ep.seed}・${plan.type === 'fail' ? '失敗から型' : '問いかけ型'}・${plan.ending === 'answer' ? '動画の中で正解' : '正解は明日'}・分かれ道は${plan.choice.j}手目のあと）`);
