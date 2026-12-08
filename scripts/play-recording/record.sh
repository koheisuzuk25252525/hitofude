#!/usr/bin/env bash
# ヒトフデ（iOS）の「きょうの1問」を解くプレイ動画と画面写真を、シミュレーターで収録する。
#
# 使い方: record.sh <取り出したソースのフォルダ> <iphone|ipad> <出力フォルダ> [light|dark]
#
# ソースは収録専用に取り出したコピーを渡すこと（UI テスト用ターゲットを書き足すため）。
# アプリ本体（ios/Hitofude）のファイルは変更しない。最後にそれを確かめる。
set -euo pipefail

source_dir="${1:?取り出したソースのフォルダを指定してください}"
family="${2:?iphone か ipad を指定してください}"
output="${3:?出力フォルダを指定してください}"
appearance="${4:-light}"
tools="$(cd "$(dirname "$0")" && pwd)"
case "$family" in iphone|ipad) ;; *) echo "iphone か ipad を指定してください" >&2; exit 2 ;; esac
case "$appearance" in light|dark) ;; *) echo "light か dark を指定してください" >&2; exit 2 ;; esac

mkdir -p "$output"
source_dir="$(cd "$source_dir" && pwd)"
output="$(cd "$output" && pwd)"
derived="${RUNNER_TEMP:-${TMPDIR:-/tmp}}/hitofude-recording-$family"
note() { echo "::notice title=収録 ($family)::$*"; }

test -z "$(git -C "$source_dir" status --porcelain -- ios/Hitofude)"
source_commit="$(git -C "$source_dir" rev-parse HEAD)"
python3 "$tools/prepare_recording.py" "$source_dir"

# --- シミュレーターを選ぶ（大きい画面を優先し、なければ同じ種類の別の機種）
xcodebuild -version > "$output/xcode-version.txt"
xcrun simctl list --json > "$output/simulators.json"
python3 - "$output/simulators.json" "$family" > "$output/device-choice.txt" <<'PY'
import json, sys
data = json.load(open(sys.argv[1])); family = sys.argv[2]
types = {t['name']: t for t in data['devicetypes']}
runtimes = [r for r in data['runtimes'] if r.get('isAvailable') and '.iOS-' in r['identifier']]
def version(r): return tuple(int(n) for n in r['version'].split('.'))
def prefer(name):
    if family == 'iphone':
        return name.startswith('iPhone'), 'Pro Max' in name
    return name.startswith('iPad'), name.startswith('iPad Pro') and '13-inch' in name
choices = []
for runtime in runtimes:
    for device in data['devices'].get(runtime['identifier'], []):
        name = device['name']
        if device.get('isAvailable') and name in types and prefer(name)[0]:
            choices.append((prefer(name)[1], version(runtime), name, runtime))
if not choices: raise SystemExit('使える ' + family + ' のシミュレーターがありません')
best = max(choices, key=lambda c: (c[0], c[1], c[2]))
print(types[best[2]]['identifier']); print(best[3]['identifier']); print(best[2]); print(best[3]['version'])
PY
device_type="$(sed -n 1p "$output/device-choice.txt")"
runtime="$(sed -n 2p "$output/device-choice.txt")"
note "機種: $(sed -n 3p "$output/device-choice.txt") / iOS $(sed -n 4p "$output/device-choice.txt")"
device="$(xcrun simctl create "Hitofude Recording $family" "$device_type" "$runtime")"
recorder_pid=""
cleanup() {
  local status=$?
  if [ -n "$recorder_pid" ]; then kill -INT "$recorder_pid" 2>/dev/null || true; wait "$recorder_pid" 2>/dev/null || true; fi
  xcrun simctl shutdown "$device" >/dev/null 2>&1 || true
  xcrun simctl delete "$device" >/dev/null 2>&1 || true
  exit "$status" # 後片付けで終了コードが 0 に変わらないようにする
}
trap cleanup EXIT
destination="platform=iOS Simulator,id=$device,arch=$(uname -m)"

# --- ビルド（リリース設定。署名なし）
note "アプリと収録用テストをビルドしています"
cd "$source_dir"
xcodebuild -project ios/Hitofude.xcodeproj -scheme PlayRecording \
  -configuration Release -destination "$destination" \
  -derivedDataPath "$derived" CODE_SIGNING_ALLOWED=NO \
  build-for-testing > "$output/build.log" 2>&1 || { tail -60 "$output/build.log"; exit 1; }

# --- シミュレーターを起動し、見た目をそろえる
xcrun simctl boot "$device"
xcrun simctl bootstatus "$device" -b > /dev/null
xcrun simctl ui "$device" appearance "$appearance"
xcrun simctl status_bar "$device" override --time '9:41' --dataNetwork wifi --wifiMode active \
  --wifiBars 3 --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100
sleep 5 # 起動直後の読み込みが落ち着くのを待つ

# --- 録画しながら UI テストを動かす
note "録画を始めて、きょうの1問を解きます"
marks="$output/marks.jsonl"
rm -f "$marks" "$output/raw.mp4"
xcrun simctl io "$device" recordVideo --codec=h264 --force "$output/raw.mp4" > "$output/record.log" 2>&1 &
recorder_pid=$!
for _ in $(seq 1 60); do grep -q "Recording started" "$output/record.log" 2>/dev/null && break; sleep 0.5; done
python3 -c 'import time; print(time.time())' > "$output/recording-started-at.txt"

set +e
TEST_RUNNER_HITOFUDE_RECORDING_MARKS="$marks" \
xcodebuild -project ios/Hitofude.xcodeproj -scheme PlayRecording \
  -configuration Release -destination "$destination" \
  -derivedDataPath "$derived" -parallel-testing-enabled NO \
  -test-timeouts-enabled YES -default-test-execution-time-allowance 300 \
  -maximum-test-execution-time-allowance 300 \
  -resultBundlePath "$output/Recording.xcresult" \
  CODE_SIGNING_ALLOWED=NO test-without-building > "$output/test.log" 2>&1
test_status=$?
set -e
kill -INT "$recorder_pid" 2>/dev/null || true
wait "$recorder_pid" 2>/dev/null || true
recorder_pid=""
note "テストの結果: ${test_status}（0 なら成功）"
echo "::group::テストの記録（最後の 40 行）"
tail -40 "$output/test.log" || true
echo "::endgroup::"

# --- 画面写真（テストの添付ファイル）を取り出す
if [ -d "$output/Recording.xcresult" ]; then
  xcrun xcresulttool export attachments --path "$output/Recording.xcresult" \
    --output-path "$output/attachments" || true
fi

# --- X 投稿用の動画を作る（ffmpeg が無ければ入れる）
if ! command -v ffmpeg > /dev/null; then
  note "ffmpeg を入れています"
  HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1 brew install --quiet ffmpeg > "$output/brew.log" 2>&1 || true
fi
python3 "$tools/finish_recording.py" "$output" "$family" "$source_commit" "$test_status"

# アプリ本体が1バイトも変わっていないこと
git -C "$source_dir" diff --exit-code "$source_commit" -- ios/Hitofude
exit "$test_status"
