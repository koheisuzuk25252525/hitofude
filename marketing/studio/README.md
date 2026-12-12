# 工房の紹介・「次に作るのはどれ？」の縦動画

ヒトフデ以外の作品も入る SNS 用の縦動画（1080×1920・効果音つき）を、設定ファイルから作る仕組みです。

- `episodes/intro.json` … 工房の自己紹介（29秒）。6作品を3秒ずつ見せて「次に作るのはどれ？」で終わる
- `episodes/teaser-1-hitotsunawa.json` / `teaser-2-hibun.json` / `teaser-3-wazagui.json` … 解凍投票の予告（各15秒）
- `img/` … 各ゲームの画面（Playwright でスマホの大きさ 390×844 で撮ったもの）
- `output/` … 作った動画（2026-12-12）

## 作り方

```
cd marketing/studio
node make-trailer.mjs episodes/intro.json output/intro.mp4
```

必要なもの：Node.js、Playwright（Chromium）、ffmpeg、python3（numpy）、日本語フォント（Noto Sans CJK JP）。

## 場面の種類（episodes/*.json の scenes）

| type | 中身 |
| --- | --- |
| `text` | 大きな文字だけ。`lines`（`t`・`size`・`acc`＝黄色）、`label`（上の札）、`sub`（下の小さな文） |
| `game` | ゲーム画面をスマホの枠で見せる。`title`・`caption`・`label`・`img`・`zoom`（[始め, 終わり]）・`focus`（[横, 縦] 0〜1）・`taps`（タップの印） |
| `pick` | 候補を3つ並べる。`cards`（`num`・`img`・`name`） |

`title` を `" "` にすると、`caption` を見出しの大きさで出します（予告用）。

## 画面の撮り方

ゲームのHTMLを `src/` に置き（リポジトリには入れない）、`act.mjs` で操作しながら撮ります。

```
node act.mjs $PWD/src/wazagui.html shots/waza "await clickText('すぐ戦う'); await wait(1500); await shot();"
```
