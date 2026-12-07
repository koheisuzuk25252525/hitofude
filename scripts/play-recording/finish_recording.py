#!/usr/bin/env python3
"""録画と画面写真を、X に載せやすい形に整える。

使い方: finish_recording.py <出力フォルダ> <iphone|ipad> <ソースのコミット> <テストの終了コード>

- raw.mp4（シミュレーターの録画そのまま）から、解き始める少し前〜クリア画面までを切り出す
- 縦 1920 × 横 1080 に収まる大きさ、H.264・30fps・無音の音声付きの mp4 にする
- テストの添付ファイルから、画面写真を「iphone-01-before.png」のような名前で写す
"""
import datetime
import json
import pathlib
import re
import shutil
import struct
import subprocess
import sys

out = pathlib.Path(sys.argv[1])
family = sys.argv[2]
source_commit = sys.argv[3]
test_passed = sys.argv[4] == "0"
day = datetime.datetime.now(datetime.timezone(datetime.timedelta(hours=9))).strftime("%Y%m%d")
problems = []


def probe_duration(path):
    try:
        text = subprocess.check_output(["ffprobe", "-v", "error", "-show_entries", "format=duration",
                                        "-of", "default=nw=1:nk=1", str(path)], text=True)
        return float(text.strip())
    except Exception:
        return None


# --- 画面写真
screenshots = []
named = out / "screenshots"
named.mkdir(exist_ok=True)


def visit(value):
    if isinstance(value, dict):
        exported = value.get("exportedFileName")
        suggested = value.get("suggestedHumanReadableName", value.get("name", ""))
        match = re.search(r"(0[1-3]-[a-z]+|99-[a-z-]+)", suggested or "")
        if exported and match:
            found = list((out / "attachments").rglob(pathlib.Path(exported).name))
            if found and found[0].suffix.lower() == ".png":
                target = named / f"{family}-{match.group(1)}.png"
                shutil.copy2(found[0], target)
                data = target.read_bytes()
                width, height = struct.unpack(">II", data[16:24])
                screenshots.append({"file": str(target.relative_to(out)), "width": width, "height": height})
        for child in value.values():
            visit(child)
    elif isinstance(value, list):
        for child in value:
            visit(child)


for manifest in (out / "attachments").rglob("manifest.json") if (out / "attachments").exists() else []:
    visit(json.loads(manifest.read_text()))
names = {pathlib.Path(s["file"]).stem.split("-", 1)[1] for s in screenshots}
for expected in ["01-before", "02-midway", "03-clear"]:
    if expected not in names:
        problems.append(f"画面写真 {expected} がありません")

# --- 動画
raw = out / "raw.mp4"
raw_duration = probe_duration(raw) if raw.exists() else None
if not raw.exists() or raw.stat().st_size < 50_000:
    problems.append("録画ファイル raw.mp4 が無いか、小さすぎます")

marks = []
if (out / "marks.jsonl").exists():
    marks = [json.loads(line) for line in (out / "marks.jsonl").read_text().splitlines() if line.strip()]
times = {m["name"]: m["time"] for m in marks if m["name"] in ("start", "end")}
started_at = float((out / "recording-started-at.txt").read_text()) if (out / "recording-started-at.txt").exists() else None

clip_from, clip_length = 0.0, raw_duration
if started_at and "start" in times and "end" in times and raw_duration:
    clip_from = max(0.0, times["start"] - started_at - 0.8)
    clip_to = min(raw_duration, times["end"] - started_at + 0.3)
    if clip_to - clip_from > 3:
        clip_length = clip_to - clip_from
    else:
        clip_from, clip_length = 0.0, raw_duration
        problems.append("切り出し位置がおかしいので、録画全体を使いました")
else:
    problems.append("解き始めの時刻がわからないので、録画全体を使いました")

x_video = out / f"hitofude-{family}-{day}.mp4"
if raw_duration and shutil.which("ffmpeg"):
    command = [
        "ffmpeg", "-y", "-v", "error",
        "-ss", f"{clip_from:.2f}", "-t", f"{clip_length:.2f}", "-i", str(raw),
        "-f", "lavfi", "-i", "anullsrc=r=44100:cl=stereo",
        "-map", "0:v:0", "-map", "1:a:0", "-shortest",
        "-vf", "scale=w=1080:h=1920:force_original_aspect_ratio=decrease:force_divisible_by=2,fps=30,format=yuv420p",
        "-c:v", "libx264", "-profile:v", "high", "-preset", "medium", "-crf", "20",
        "-c:a", "aac", "-b:a", "128k", "-movflags", "+faststart", str(x_video),
    ]
    result = subprocess.run(command, capture_output=True, text=True)
    if result.returncode != 0:
        problems.append("X 用の動画を作れませんでした: " + result.stderr[-500:])
elif raw_duration:
    problems.append("ffmpeg が無いので、X 用の動画は作れませんでした（raw.mp4 はあります）")

video = None
if x_video.exists():
    info = json.loads(subprocess.check_output([
        "ffprobe", "-v", "error", "-select_streams", "v:0",
        "-show_entries", "stream=width,height,codec_name:format=duration,size", "-of", "json", str(x_video)]))
    stream = info["streams"][0]
    video = {"file": x_video.name, "width": stream["width"], "height": stream["height"],
             "codec": stream["codec_name"], "seconds": round(float(info["format"]["duration"]), 1),
             "megabytes": round(int(info["format"]["size"]) / 1_000_000, 1)}
    if video["seconds"] > 140:
        problems.append("動画が 2分20秒より長いので、X にはそのまま載せられません")

summary = {
    "機種": family,
    "テスト成功": test_passed,
    "収録した日（日本時間）": day,
    "ソースのコミット": source_commit,
    "シミュレーター": (out / "device-choice.txt").read_text().splitlines()[2:4] if (out / "device-choice.txt").exists() else None,
    "X用の動画": video,
    "録画そのまま（秒）": round(raw_duration, 1) if raw_duration else None,
    "切り出し開始（秒）": round(clip_from, 1),
    "画面写真": screenshots,
    "気になる点": problems,
}
(out / "summary.json").write_text(json.dumps(summary, ensure_ascii=False, indent=2))
print(json.dumps(summary, ensure_ascii=False, indent=2))
if test_passed and (video is None or any("画面写真" in p for p in problems)):
    raise SystemExit("テストは成功しましたが、動画か画面写真がそろっていません")
