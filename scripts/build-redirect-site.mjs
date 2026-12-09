// 古いURL（このリポジトリの GitHub Pages）を開いた人を、新しいサイトへ移すページだけを作る。
// 使い方：node scripts/build-redirect-site.mjs _site
// ?s= や #c-…（挑戦リンク）、手紙の #… はそのまま引き継ぐ。
import { mkdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

export const NEW_BASE = 'https://minnano-idea.github.io/hitofude/';
export const PAGES = {
  'index.html': '',
  'letter.html': 'letter.html',
  'support.html': 'support.html',
  'privacy.html': 'privacy.html',
  '404.html': '',
};

export function redirectPage(target) {
  const url = NEW_BASE + target;
  return `<!doctype html>
<html lang="ja">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="robots" content="noindex">
<link rel="canonical" href="${url}">
<title>ヒトフデは引っ越しました</title>
<script>location.replace(${JSON.stringify(url)}+location.search+location.hash)</script>
<meta http-equiv="refresh" content="0;url=${url}">
<style>body{font-family:system-ui,sans-serif;margin:40px 20px;line-height:1.7;color:#2b2722;background:#f6f1e8}@media(prefers-color-scheme:dark){body{color:#eee6da;background:#1c1a17}a{color:#f08a5d}}</style>
</head>
<body>
<p>ヒトフデは新しい場所に引っ越しました。</p>
<p><a href="${url}">新しいページを開く</a></p>
</body>
</html>
`;
}

const out = process.argv[2];
if (out) {
  mkdirSync(out, { recursive: true });
  for (const [name, target] of Object.entries(PAGES)) writeFileSync(join(out, name), redirectPage(target));
  console.log(`wrote ${Object.keys(PAGES).length} redirect pages to ${out}`);
}
