# プレイ動画の自動収録（iOS）

GitHub Actions のクラウドの Mac で、iPhone と iPad のシミュレーターを使い、
「きょうの1問」を解くプレイ動画と画面写真を自動で作ります。X への投稿用です。

## 動かし方

- **自動**：毎週月曜 10:17（日本時間）に動きます（main に入っているときだけ）
- **手動**：GitHub の「Actions」→「iOS play recording」→「Run workflow」
  - 収録する機種：all（両方）／iphone／ipad
  - 収録するアプリのソース：ふだんは `ci/xcode-cloud-build6`（審査に出した 1.0（6））。
    新しい版を出したら、そのブランチ名に変えてください（ワークフローの既定値も直すと楽です）
  - 画面の明るさ：light／dark
- このフォルダかワークフローのファイルを変えてプッシュすると、そのブランチで試し撮りします

1回あたり 15〜20 分ほどかかります。

## できあがるもの

実行結果のページ下の「Artifacts」に、機種ごとに `hitofude-play-iphone-番号` のような zip ができます。

| ファイル | 中身 |
| --- | --- |
| `hitofude-iphone-日付.mp4` | X 投稿用の動画。解き始めの少し前からクリア画面まで。縦 1920 に収まる大きさ・H.264・30fps |
| `raw.mp4` | シミュレーターの録画そのまま（切り出し前） |
| `screenshots/iphone-01-before.png` | 解く前 |
| `screenshots/iphone-02-midway.png` | 途中（半分ほど進んだところ） |
| `screenshots/iphone-03-clear.png` | クリア |
| `summary.json` | 機種・日付・動画の長さなど |

シミュレーターの録画には**音が入りません**（動画には無音の音声が付いています）。
効果音を入れたいときは、編集アプリで足してください。

## しくみ

1. `source_ref` のソースを取り出し、そのコピーにだけ `prepare_recording.py` で
   UI テスト用ターゲット（PlayRecordingUITests）と PlayRecording スキームを足す
2. `record.sh` がシミュレーターを作って起動し、時計を 9:41 にそろえ、
   `xcrun simctl io … recordVideo` で録画しながら UI テストを動かす
3. UI テスト（`PlayRecordingUITests.swift`）は
   - 起動引数で UserDefaults を上書きして説明画面を飛ばす
     （`-hitofude.tutorialCompleted YES` と `-hitofude.onboarding.v2.stage`）
   - 難易度ボタンから「きょうの1問」を選ぶ
   - マスの読み上げラベル（例：「3行2列、数字7」）から手がかりを読み取り、答えを計算する
   - まっすぐ進めるところはまとめて、指でなぞるようにドラッグして解く
   - ヒントや広告は使わない
4. `finish_recording.py` が、テストが知らせた時刻をもとに動画を切り出し、X 用に変換する
5. 最後に、アプリ本体（`ios/Hitofude`）が1バイトも変わっていないことを確かめる

「きょうの1問」は端末の日付で決まるので、アプリは日本時間（`TZ=Asia/Tokyo`）で起動します。

## うまくいかないとき

- 実行結果のページの「Summary」に、テストの成否と気になる点が出ます
- `screenshots/` に `99-failure-…` があれば、失敗したときの画面です
- `test.log`・`build.log` に詳しい記録があります
