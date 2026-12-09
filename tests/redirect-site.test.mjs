import assert from 'node:assert/strict';
import { mkdtempSync, readFileSync, readdirSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { execFileSync } from 'node:child_process';

const out = mkdtempSync(join(tmpdir(), 'redirect-'));
execFileSync('node', [new URL('../scripts/build-redirect-site.mjs', import.meta.url).pathname, out]);
const files = readdirSync(out).sort();
assert.deepEqual(files, ['404.html', 'index.html', 'letter.html', 'privacy.html', 'support.html']);
const expect = { 'index.html': '', '404.html': '', 'letter.html': 'letter.html', 'support.html': 'support.html', 'privacy.html': 'privacy.html' };
for (const f of files) {
  const html = readFileSync(join(out, f), 'utf8');
  const url = 'https://minnano-idea.github.io/hitofude/' + expect[f];
  assert.ok(html.includes(`location.replace(${JSON.stringify(url)}+location.search+location.hash)`), f);
  assert.ok(html.includes('noindex'), f);
  assert.ok(!/koheisuzuk|@gmail|nishihara/i.test(html), `${f} must not show personal info`);
}
console.log('redirect site ok');
