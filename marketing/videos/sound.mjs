// 効果音を合成して WAV にする（音源ファイルなし）。
// アプリと同じく、1手目 C3 → 最終手 C7 へ音が上がっていく。
import fs from 'node:fs';

const SR = 44100;

function tone(buf, t0, { freq, dur, vol = 0.3, type = 'sine', attack = 0.004, decay, slideTo }) {
  const start = Math.floor(t0 * SR), n = Math.floor(dur * SR);
  let phase = 0;
  for (let i = 0; i < n && start + i < buf.length; i++) {
    const x = i / n;
    const f = slideTo ? freq * Math.pow(slideTo / freq, x) : freq;
    phase += 2 * Math.PI * f / SR;
    let s;
    if (type === 'square') s = Math.sign(Math.sin(phase)) * 0.6;
    else if (type === 'triangle') s = 2 / Math.PI * Math.asin(Math.sin(phase));
    else s = Math.sin(phase);
    const env = Math.min(1, i / (attack * SR)) * Math.exp(-(decay ?? 4 / dur) * i / SR);
    buf[start + i] += s * env * vol;
  }
}

const NOTE = m => 440 * Math.pow(2, (m - 69) / 12);

export function renderSounds(sounds, duration, outPath) {
  const buf = new Float32Array(Math.ceil(duration * SR));
  for (const s of sounds) {
    switch (s.kind) {
      case 'step':
      case 'stepWrong': {
        // C3(48) → C7(96)
        const m = 48 + 48 * (s.idx / Math.max(1, s.n - 1));
        const f = s.kind === 'stepWrong' ? NOTE(m) * 0.94 : NOTE(m);
        tone(buf, s.t, { freq: f, dur: 0.09, vol: 0.22, type: 'triangle' });
        tone(buf, s.t, { freq: f * 2, dur: 0.05, vol: 0.05 });
        break;
      }
      case 'buzz':
        tone(buf, s.t, { freq: 110, dur: 0.32, vol: 0.18, type: 'square', decay: 6 });
        tone(buf, s.t, { freq: 104, dur: 0.32, vol: 0.14, type: 'square', decay: 6 });
        break;
      case 'rewind':
        tone(buf, s.t, { freq: 900, slideTo: 220, dur: 0.6, vol: 0.12, type: 'triangle', decay: 2 });
        break;
      case 'question':
        tone(buf, s.t, { freq: NOTE(76), dur: 0.12, vol: 0.2 });
        tone(buf, s.t + 0.11, { freq: NOTE(81), dur: 0.2, vol: 0.2 });
        break;
      case 'count':
        tone(buf, s.t, { freq: 1046, dur: 0.08, vol: 0.18, type: 'triangle' });
        break;
      case 'answer':
        [72, 76, 79, 84].forEach((m, i) => tone(buf, s.t + i * 0.07, { freq: NOTE(m), dur: 0.35, vol: 0.16, type: 'triangle' }));
        break;
      case 'tomorrow':
        [79, 74].forEach((m, i) => tone(buf, s.t + i * 0.14, { freq: NOTE(m), dur: 0.35, vol: 0.16, type: 'triangle' }));
        break;
      case 'complete':
        [84, 88, 91, 96].forEach(m => tone(buf, s.t, { freq: NOTE(m), dur: 1.2, vol: 0.09, decay: 2.5 }));
        break;
      case 'cta':
        tone(buf, s.t, { freq: NOTE(84), dur: 0.15, vol: 0.12 });
        break;
    }
  }
  // 音割れ防止
  let peak = 0;
  for (const v of buf) peak = Math.max(peak, Math.abs(v));
  const g = peak > 0.9 ? 0.9 / peak : 1;
  const pcm = Buffer.alloc(buf.length * 2);
  buf.forEach((v, i) => pcm.writeInt16LE(Math.round(Math.max(-1, Math.min(1, v * g)) * 32767), i * 2));
  const h = Buffer.alloc(44);
  h.write('RIFF', 0); h.writeUInt32LE(36 + pcm.length, 4); h.write('WAVE', 8);
  h.write('fmt ', 12); h.writeUInt32LE(16, 16); h.writeUInt16LE(1, 20); h.writeUInt16LE(1, 22);
  h.writeUInt32LE(SR, 24); h.writeUInt32LE(SR * 2, 28); h.writeUInt16LE(2, 32); h.writeUInt16LE(16, 34);
  h.write('data', 36); h.writeUInt32LE(pcm.length, 40);
  fs.writeFileSync(outPath, Buffer.concat([h, pcm]));
}
