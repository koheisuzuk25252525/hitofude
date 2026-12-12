// Usage: node shot.mjs <html> <outprefix>  — opens page at phone size and saves first screenshot + text dump
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const { chromium } = require('playwright');
const [,, file, out] = process.argv;
const b = await chromium.launch();
const p = await b.newPage({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 2.77, hasTouch: true, locale: 'ja-JP' });
p.on('pageerror', e => console.log('ERR', e.message));
await p.route(/^https?:\/\//, r => r.abort());
await p.goto('file://' + file);
await p.waitForTimeout(1500);
await p.screenshot({ path: out + '_0.png' });
const txt = await p.evaluate(() => document.body.innerText.slice(0, 600));
console.log(txt);
const btns = await p.evaluate(() => [...document.querySelectorAll('button')].filter(b=>b.offsetParent).map(b=>b.innerText.trim().replace(/\s+/g,' ')).slice(0,20));
console.log('BUTTONS', JSON.stringify(btns));
await b.close();
