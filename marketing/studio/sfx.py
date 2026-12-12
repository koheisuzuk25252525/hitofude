# 効果音を合成して WAV にする（音源ファイルなし）
# 使い方：python3 sfx.py out.wav 長さ秒 '[場面の開始秒…]' '[ポンを鳴らす秒…]'
import sys, json, wave
import numpy as np

out, dur = sys.argv[1], float(sys.argv[2])
starts, pops = json.loads(sys.argv[3]), json.loads(sys.argv[4])
SR = 44100
n = int(dur * SR)
y = np.zeros(n)
rng = np.random.default_rng(7)

def add(sig, t):
    i = int(t * SR)
    if i >= n: return
    m = min(len(sig), n - i)
    y[i:i + m] += sig[:m]

# シュッ（帯域を上げていくノイズ）
L = int(0.28 * SR)
tt = np.arange(L) / SR
noise = rng.standard_normal(L)
k = np.ones(40) / 40
low = np.convolve(noise, k, 'same')
whoosh = (noise - low) * np.sin(np.pi * tt / tt[-1]) ** 2 * 0.10
for s in starts[1:]:
    add(whoosh, max(0, s - 0.12))

# ポン（短い2音）
def tone(f, d, a):
    t = np.arange(int(d * SR)) / SR
    return np.sin(2 * np.pi * f * t) * np.exp(-t * 9) * a
for p in pops:
    add(tone(880, 0.5, 0.18) + 0.5 * tone(1320, 0.5, 0.12), p)
    add(tone(1175, 0.6, 0.16), p + 0.12)

# 下に流す小さな和音（C・E・G がゆっくり揺れる）
t = np.arange(n) / SR
pad = sum(np.sin(2 * np.pi * f * t + ph) for f, ph in [(130.81, 0), (164.81, 1), (196.0, 2), (261.63, 3)])
pad *= 0.018 * (0.7 + 0.3 * np.sin(2 * np.pi * 0.25 * t))
fade = np.clip(t / 0.8, 0, 1) * np.clip((dur - t) / 1.0, 0, 1)
y += pad * fade
# 一定のリズム（軽いクリック、1秒に2回）
click = tone(2000, 0.04, 0.05)
for b in np.arange(0.5, dur - 0.5, 0.5):
    add(click, b)

y = np.clip(y, -1, 1)
st = (np.repeat(y[:, None], 2, axis=1) * 32767).astype(np.int16)
with wave.open(out, 'wb') as w:
    w.setnchannels(2); w.setsampwidth(2); w.setframerate(SR); w.writeframes(st.tobytes())
