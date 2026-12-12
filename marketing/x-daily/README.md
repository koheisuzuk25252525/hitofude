# Xの「きょうの1問」画像

`node marketing/x-daily/make-x-image.mjs 2026-12-14 2026-12-20` で、日付ごとの画像（960×1200）と投稿文を `output/` に作る。

- 問題はアプリ・Web版と同じ生成器（`ios/Hitofude/Resources/Generator.js`、6×6・medium・seed は日付 YYYYMMDD）。投稿文の遊ぶリンク `#c-d-YYYYMMDD-300` と同じ問題になる
- 12/12から、2枚目の「前日のこたえ」はやめた（フォロワーが少ないうちは役に立たず、今日の答えに見えて紛らわしいため）。画像は1枚だけ
- 第何問かは 12/9 を第1問として数える
