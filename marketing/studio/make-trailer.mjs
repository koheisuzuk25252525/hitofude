// 工房紹介・予告の縦動画を作る。
// 使い方：node make-trailer.mjs episodes/<名前>.json [出力.mp4]
// 必要なもの：Node.js、Playwright（Chromium）、ffmpeg、python3（numpy）
import fs from 'node:fs';
import path from 'node:path';
import http from 'node:http';
import { spawn, execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const { chromium } = require('playwright');
const here = path.dirname(fileURLToPath(import.meta.url));
const FPS = 30;

const epPath = process.argv[2];
const ep = JSON.parse(fs.readFileSync(epPath, 'utf8'));
const out = process.argv[3] || path.join(here, 'output', path.basename(epPath, '.json') + '.mp4');
fs.mkdirSync(path.dirname(out), { recursive: true });
const dur = ep.scenes.reduce((a, s) => a + s.dur, 0);

// 効果音：場面の切り替わりに「シュッ」、最後に「ポン」。下に小さく和音。
const starts = []; let acc = 0; for (const s of ep.scenes) { starts.push(acc); acc += s.dur; }
const wav = path.join(path.dirname(out), path.basename(out, '.mp4') + '.wav');
execFileSync('python3', [path.join(here, 'sfx.py'), wav, String(dur), JSON.stringify(starts), JSON.stringify(ep.pops || [])]);

// 画像を canvas に読み込むため、ローカルに小さなサーバーを立てる（file:// だと書き出せない）
const types = { '.html': 'text/html', '.png': 'image/png', '.jpg': 'image/jpeg' };
const srv = http.createServer((q, r) => {
  const f = path.join(here, decodeURIComponent(q.url.split('?')[0]));
  if (!f.startsWith(here) || !fs.existsSync(f)) { r.writeHead(404); return r.end(); }
  r.writeHead(200, { 'content-type': types[path.extname(f)] || 'application/octet-stream' }); fs.createReadStream(f).pipe(r);
});
await new Promise(ok => srv.listen(0, ok));
const port = srv.address().port;

const browser = await chromium.launch();
const page = await browser.newPage({ viewport: { width: 1080, height: 1920 } });
page.on('pageerror', e => console.error('ERR', e.message));
await page.goto(`http://127.0.0.1:${port}/trailer.html`);
await page.evaluate(ep => window.setup(ep), ep);

const ff = spawn('ffmpeg', ['-y', '-loglevel', 'error', '-framerate', String(FPS), '-f', 'image2pipe', '-c:v', 'mjpeg', '-i', '-',
  '-i', wav, '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '20', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-b:a', '160k', '-shortest', '-movflags', '+faststart', out],
  { stdio: ['pipe', 'inherit', 'inherit'] });
const n = Math.round(dur * FPS);
for (let i = 0; i < n; i++) {
  const url = await page.evaluate(t => window.draw(t), i / FPS);
  const buf = Buffer.from(url.split(',')[1], 'base64');
  if (!ff.stdin.write(buf)) await new Promise(ok => ff.stdin.once('drain', ok));
}
ff.stdin.end();
await new Promise(ok => ff.on('close', ok));
await browser.close(); srv.close(); fs.unlinkSync(wav);
console.log(`できました：${out}（${dur}秒）`);
