#!/usr/bin/env node
// The film's soundtrack, composed and synthesised in code: no samples, no downloads, nothing to license.
//
//   node scripts/compose-music.mjs            → public/music.wav      (the launch film, src/timeline.ts)
//   node scripts/compose-music.mjs day        → public/music-day.wav  (A day with Zenith, src/day/timeline.ts)
// npm run music / npm run music:day also convert them to m4a.
//
// Launch film, locked to src/timeline.ts:
//   0.0 – 7.1   intro: a warm pad swells as the laptop opens; a riser pulls into the zoom
//   7.1         the beat lands on the frame Now Playing appears
//   7.1 – 47.1  16 bars at 96 BPM (2.5 s a bar): Dmaj7 · Bm7 · Gmaj7 · Asus4→A, four times,
//               building from kick and bass to the full groove with arps and bells
//   47.1        the camera pulls back: drums fall away
//   49.4 – 56   end card: a last D chord with shimmer, fading to silence
//
// A day with Zenith (34.5 s), locked to src/day/timeline.ts: a short dawn intro under the title, the beat on
// 2.6 s, then 10 bars where every chapter starts on a bar line; a whoosh rides each time-lapse, and the drums
// stop at 27.6 s for bedtime and the end card.

import {writeFileSync} from 'node:fs';
import {dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';

const SR = 44100;
const CUT = process.argv[2] === 'day' ? 'day' : 'launch';
const DAY = CUT === 'day';
const DURATION = DAY ? 34.5 : 56;
const N = Math.ceil(SR * DURATION);
const BPM = 96;
const BEAT = 60 / BPM; // 0.625 s
const BAR = 4 * BEAT; // 2.5 s
const DROP = DAY ? 2.6 : 7.1; // first downbeat
const BARS = DAY ? 10 : 16;
const OUTRO = DROP + BARS * BAR; // launch 47.1 (the pull-back), day 27.6 (bedtime)
/** When the end card lands, after the drums stop. */
const END_HIT = DAY ? OUTRO + 0.6 : OUTRO + 2.3;

// Deterministic noise so every render is identical.
let seed = 0x2f6e2b1;
const rnd = () => ((seed = (seed * 1664525 + 1013904223) >>> 0) / 4294967296) * 2 - 1;

const L = new Float32Array(N), R = new Float32Array(N);
// Buses that get reverb, and a sidechain envelope the kick writes into.
const revL = new Float32Array(N), revR = new Float32Array(N);
const duck = new Float32Array(N).fill(1);

const midi = (m) => 440 * 2 ** ((m - 69) / 12);
const clamp = (x, a, b) => Math.min(b, Math.max(a, x));
const smooth = (t, a, b) => { const x = clamp((t - a) / (b - a), 0, 1); return x * x * (3 - 2 * x); };

// ── Harmony ──
// D major: Dmaj7 (D F# A C#), Bm7 (B D F# A), Gmaj7 (G B D F#), Asus4 → A (A D E → A C# E).
const CHORDS = [
  {root: 38, pad: [62, 66, 69, 73], arp: [62, 66, 69, 73, 74, 73, 69, 66]},
  {root: 35, pad: [59, 62, 66, 69], arp: [59, 62, 66, 69, 71, 69, 66, 62]},
  {root: 31, pad: [59, 62, 66, 67], arp: [55, 59, 62, 66, 67, 66, 62, 59]},
  {root: 33, pad: [57, 62, 64, 69], arp: [57, 62, 64, 69, 73, 69, 64, 61], resolve: [57, 61, 64, 69]},
];

// ── Tiny DSP kit ──
/** polyBLEP sawtooth, band-limited enough for pads and bass. */
function saw(phase, dt) {
  let v = 2 * phase - 1;
  if (phase < dt) { const t = phase / dt; v -= t + t - t * t - 1; }
  else if (phase > 1 - dt) { const t = (phase - 1) / dt; v -= t * t + t + t + 1; }
  return v;
}
/** State-variable low-pass, per voice. */
function makeLP() {
  let low = 0, band = 0;
  return (x, cutoff, q = 0.7) => {
    const f = 2 * Math.sin((Math.PI * Math.min(cutoff, SR / 6)) / SR);
    low += f * band;
    const high = x - low - (1 / q) * band;
    band += f * high;
    return low;
  };
}
function makeHP() {
  let low = 0, band = 0;
  return (x, cutoff, q = 0.7) => {
    const f = 2 * Math.sin((Math.PI * Math.min(cutoff, SR / 6)) / SR);
    low += f * band;
    const high = x - low - (1 / q) * band;
    band += f * high;
    return high;
  };
}
const add = (i, l, r, send = 0) => {
  if (i < 0 || i >= N) return;
  L[i] += l; R[i] += r;
  if (send) { revL[i] += l * send; revR[i] += r * send; }
};

// ── Instruments ──

/** A soft supersaw pad: three detuned voices per note, slow attack, filter that opens with `bright`. */
function pad(notes, start, len, gain, bright = 1, send = 0.55) {
  const s0 = Math.floor(start * SR), n = Math.floor((len + 1.2) * SR);
  notes.forEach((m, k) => {
    const voices = [-0.09, 0, 0.1].map((det, v) => ({f: midi(m + det), ph: (k * 0.31 + v * 0.17) % 1, lp: makeLP(), pan: (v - 1) * 0.5 + (k % 2 ? 0.15 : -0.15)}));
    for (let j = 0; j < n; j++) {
      const t = j / SR;
      const env = smooth(t, 0, 0.6) * (t > len ? Math.exp(-(t - len) * 4) : 1);
      if (env < 1e-4 && t > len) break;
      let l = 0, r = 0;
      for (const vo of voices) {
        const dt = vo.f / SR;
        vo.ph = (vo.ph + dt) % 1;
        const x = vo.lp(saw(vo.ph, dt), 800 + 2400 * bright + 300 * Math.sin(t * 0.7 + k), 0.8);
        l += x * (0.5 - vo.pan * 0.5); r += x * (0.5 + vo.pan * 0.5);
      }
      const g = (gain * env) / voices.length / notes.length * 2.2;
      add(s0 + j, l * g, r * g, send);
    }
  });
}

/** Round sub bass with a little bite, plucked on eighths. */
function bass(m, start, len, gain) {
  const s0 = Math.floor(start * SR), n = Math.floor((len + 0.05) * SR);
  const f = midi(m), lp = makeLP();
  let ph = 0;
  for (let j = 0; j < n; j++) {
    const t = j / SR;
    const env = smooth(t, 0, 0.006) * Math.exp(-t * 2.2) * (1 - smooth(t, len - 0.03, len + 0.05));
    ph = (ph + f / SR) % 1;
    const x = Math.sin(2 * Math.PI * ph) * 0.7 + lp(saw(ph, f / SR), 420 + 1400 * Math.exp(-t * 12), 1.1) * 0.7;
    const v = Math.tanh(x * 1.4) * gain * env;
    add(s0 + j, v, v);
  }
}

function kick(start, gain) {
  const s0 = Math.floor(start * SR), n = Math.floor(0.5 * SR);
  let ph = 0;
  for (let j = 0; j < n; j++) {
    const t = j / SR;
    const f = 44 + 120 * Math.exp(-t * 38);
    ph += f / SR;
    const v = (Math.sin(2 * Math.PI * ph) * Math.exp(-t * 7.5) + (t < 0.004 ? rnd() * 0.25 * (1 - t / 0.004) : 0)) * gain;
    add(s0 + j, v, v);
  }
  // Duck the pad and bass under each kick, a gentle pump.
  const dn = Math.floor(0.42 * SR);
  for (let j = 0; j < dn && s0 + j < N; j++) {
    const t = j / SR;
    duck[s0 + j] = Math.min(duck[s0 + j], 1 - 0.42 * Math.exp(-t * 9) * smooth(t, 0, 0.004) - 0.42 * (t < 0.004 ? 1 - t / 0.004 : 0));
  }
}

function hat(start, gain, open = false) {
  const s0 = Math.floor(start * SR), n = Math.floor((open ? 0.32 : 0.07) * SR);
  const hp = makeHP();
  const pan = open ? 0.25 : -0.2;
  for (let j = 0; j < n; j++) {
    const t = j / SR;
    const v = hp(rnd(), 8000, 0.9) * Math.exp(-t * (open ? 11 : 60)) * gain;
    add(s0 + j, v * (1 - pan), v * (1 + pan), 0.08);
  }
}

/** A soft clap: three quick noise bursts and a tail, band-passed. */
function clap(start, gain) {
  const s0 = Math.floor(start * SR), n = Math.floor(0.35 * SR);
  const hp = makeHP(), lp = makeLP();
  for (let j = 0; j < n; j++) {
    const t = j / SR;
    const bursts = [0, 0.011, 0.023].reduce((a, o) => a + (t >= o ? Math.exp(-(t - o) * 180) : 0), 0);
    const env = bursts * 0.7 + Math.exp(-t * 16) * 0.5;
    const v = lp(hp(rnd(), 900), 3200) * env * gain;
    add(s0 + j, v, v, 0.35);
  }
}

/** Glassy pluck for the arps: triangle plus a fifth partial, quick filter decay. */
function pluck(m, start, gain, pan = 0, send = 0.4) {
  const s0 = Math.floor(start * SR), n = Math.floor(0.9 * SR);
  const f = midi(m), lp = makeLP();
  let ph = 0;
  for (let j = 0; j < n; j++) {
    const t = j / SR;
    ph = (ph + f / SR) % 1;
    const tri = 1 - 4 * Math.abs(ph - 0.5);
    const x = lp(tri + 0.3 * Math.sin(2 * Math.PI * ph * 3), 900 + 4200 * Math.exp(-t * 18));
    const v = x * Math.exp(-t * 6) * smooth(t, 0, 0.002) * gain;
    add(s0 + j, v * (1 - pan), v * (1 + pan), send);
  }
}

/** Bell: two inharmonic sines, long ring. For the top line and the end card shimmer. */
function bell(m, start, gain, pan = 0, decay = 2.2) {
  const s0 = Math.floor(start * SR), n = Math.floor(decay * 2.2 * SR);
  const f = midi(m);
  for (let j = 0; j < n; j++) {
    const t = j / SR;
    const x = Math.sin(2 * Math.PI * f * t) + 0.35 * Math.sin(2 * Math.PI * f * 2.76 * t) * Math.exp(-t * 3) + 0.15 * Math.sin(2 * Math.PI * f * 5.4 * t) * Math.exp(-t * 7);
    const v = x * Math.exp(-t / decay * 1.6) * smooth(t, 0, 0.003) * gain;
    add(s0 + j, v * (1 - pan), v * (1 + pan), 0.6);
  }
}

/** Filtered noise sweeping up into the drop. */
function riser(start, end, gain) {
  const s0 = Math.floor(start * SR), n = Math.floor((end - start) * SR);
  const lp = makeLP(), hp = makeHP();
  for (let j = 0; j < n; j++) {
    const u = j / n;
    const v = hp(lp(rnd(), 400 + 9000 * u ** 2, 1.4), 200 + 2000 * u) * u ** 2.2 * gain;
    const w = Math.sin(u * Math.PI * 6) * 0.3;
    add(s0 + j, v * (1 - w), v * (1 + w), 0.5);
  }
}

/** A soft low swell for the very start, as the laptop rises out of black. */
function swell(start, len, gain) {
  const s0 = Math.floor(start * SR), n = Math.floor(len * SR);
  for (let j = 0; j < n; j++) {
    const t = j / SR;
    const env = smooth(t, 0, len * 0.6) * (1 - smooth(t, len * 0.7, len));
    const v = (Math.sin(2 * Math.PI * midi(26) * t) * 0.6 + Math.sin(2 * Math.PI * midi(38) * t) * 0.3) * env * gain;
    add(s0 + j, v, v);
  }
}

// ── The arrangement ──

// Intro: pad swells (bright opens as the screen wakes), riser into the drop.
if (DAY) {
  // Dawn under the title: one bell per word as "A day with Zenith" rises in.
  swell(0, 2.8, 0.1);
  pad([57, 62, 64, 69], 0.1, DROP - 0.25, 0.26, 0.45);
  [69, 74, 76, 81].forEach((m, i) => bell(m, 0.38 + i * 0.12, 0.055, (i - 1.5) * 0.25, 1.6));
  riser(1.1, DROP, 0.15);
  // A soft whoosh rides each time-lapse, cresting as the new hour arrives.
  [[7.05, 7.6], [12.15, 12.6], [17.15, 17.6], [22.15, 22.6], [24.75, 25.1], [27.3, 27.9]].forEach(([a, b]) => riser(a - 0.25, b, 0.09));
} else {
  swell(0, 4.5, 0.12);
  pad(CHORDS[0].pad, 0.2, 3.3, 0.22, 0.15);
  pad([59, 62, 66, 69], 3.5, 2.0, 0.24, 0.35);
  pad([57, 62, 64, 69], 5.5, DROP - 5.5 - 0.15, 0.26, 0.6);
  [74, 76, 78, 81].forEach((m, i) => bell(m, 2.6 + i * 0.32, 0.05, i % 2 ? 0.4 : -0.4, 1.4)); // the screen waking
  riser(4.3, DROP, 0.16);
}

for (let bar = 0; bar < BARS; bar++) {
  const t0 = DROP + bar * BAR;
  const ch = CHORDS[bar % 4];
  const section = DAY ? (bar < 2 ? 0 : bar < 8 ? 1 : 2) : bar < 4 ? 0 : bar < 12 ? 1 : 2;
  const last = bar === BARS - 1;

  // Pad: whole bar; the A chord resolves halfway.
  if (ch.resolve) {
    pad(ch.pad, t0, BAR / 2, 0.24, 0.8 + 0.1 * section);
    pad(ch.resolve, t0 + BAR / 2, BAR / 2, 0.24, 0.8 + 0.1 * section);
  } else {
    pad(ch.pad, t0, BAR, 0.24, 0.8 + 0.1 * section);
  }

  // Kick on every beat (four on the floor, but soft), clap on 2 and 4 from section 1.
  for (let b = 0; b < 4; b++) {
    if (last && b === 3) break; // a breath before the pull-back
    kick(t0 + b * BEAT, section === 0 ? 0.4 : 0.46);
    if (section >= 1 && (b === 1 || b === 3)) clap(t0 + b * BEAT, 0.3);
  }

  // Bass: root on eighths with a little syncopation; up a fifth on the "and" of 4.
  const pattern = [0, 0.5, 1.5, 2, 2.5, 3.5];
  pattern.forEach((p, i) => {
    const m = p === 3.5 ? ch.root + 7 : ch.root;
    bass(m, t0 + p * BEAT, BEAT * (i === 1 || i === 4 ? 0.85 : 0.45), section === 0 ? 0.2 : 0.23);
  });

  // Hats: offbeat eighths, then sixteenths in the full section; an open hat to end each 4 bars.
  if (bar >= 2) {
    for (let s = 0; s < 16; s++) {
      const off = s % 4 === 2;
      if (section === 0 && !off) continue;
      if (section >= 1 && s % 2 === 1 && section < 2) continue;
      hat(t0 + s * BEAT / 4, off ? 0.12 : 0.06);
    }
    if (bar % 4 === 3 && !last) hat(t0 + 3.5 * BEAT, 0.1, true);
  }

  // Arp: sixteenths through the chord, panned across, from section 1.
  if (section >= 1) {
    const notes = ch.resolve ? [...ch.arp.slice(0, 4), ...[57, 61, 64, 69]] : ch.arp;
    for (let s = 0; s < 16; s++) {
      const m = notes[s % 8] + (s >= 8 && section === 2 ? 12 : 0);
      pluck(m, t0 + s * BEAT / 4, s % 4 === 0 ? 0.12 : 0.09, Math.sin(s * 0.9) * 0.6);
    }
  }

  // Bells: a simple top line in the last four bars.
  if (section === 2) {
    const line = [[[81, 0], [78, 1.5], [76, 2.5]], [[78, 0], [74, 1.5], [73, 3]], [[74, 0], [76, 1], [78, 2]], [[76, 0], [73, 2]]][bar % 4];
    line.forEach(([m, b]) => bell(m, t0 + b * BEAT, 0.085, b > 1 ? 0.3 : -0.3));
  }
}

// Outro: the drums fall away as the camera pulls back; the pad carries a last D chord into the end card.
pad([62, 66, 69, 73], OUTRO, END_HIT - OUTRO, 0.26, 0.7, 0.7);
pad([50, 57, 62, 66, 69, 76], END_HIT, DURATION - END_HIT - 0.4, 0.3, 0.55, 0.75);
bass(26, END_HIT, 3.5, 0.22);
kick(END_HIT, 0.35); // one soft hit as the end card lands
[74, 78, 81, 86].forEach((m, i) => bell(m, END_HIT + 0.15 + i * 0.18, 0.055, (i - 1.5) * 0.3, 2.6));
[69, 74].forEach((m, i) => pluck(m, OUTRO + i * BEAT * 2, 0.06, i ? 0.4 : -0.4, 0.8));

// ── Mix ──
// Sidechain: pad, bass and bells all breathe with the kick. (Applied to the dry mix, before reverb.)
for (let i = 0; i < N; i++) { L[i] *= 0.6 + 0.4 * duck[i]; R[i] *= 0.6 + 0.4 * duck[i]; }

// Reverb: a small Freeverb (8 combs and 4 all-passes per side), pre-delay 18 ms.
function freeverb(inp, spread) {
  const combs = [1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617].map((d) => ({buf: new Float32Array(d + spread), i: 0, store: 0}));
  const aps = [556, 441, 341, 225].map((d) => ({buf: new Float32Array(d + spread), i: 0}));
  const out = new Float32Array(N);
  const pre = Math.floor(0.018 * SR);
  const feedback = 0.86, damp = 0.32;
  for (let n = 0; n < N; n++) {
    const x = (n >= pre ? inp[n - pre] : 0) * 0.015;
    let y = 0;
    for (const c of combs) {
      const o = c.buf[c.i];
      c.store = o * (1 - damp) + c.store * damp;
      c.buf[c.i] = x + c.store * feedback;
      c.i = (c.i + 1) % c.buf.length;
      y += o;
    }
    for (const a of aps) {
      const b = a.buf[a.i];
      a.buf[a.i] = y + b * 0.5;
      a.i = (a.i + 1) % a.buf.length;
      y = b - y;
    }
    out[n] = y;
  }
  return out;
}
const wetL = freeverb(revL, 0), wetR = freeverb(revR, 23);
for (let i = 0; i < N; i++) { L[i] += wetL[i] * 0.9; R[i] += wetR[i] * 0.9; }

// Fades: in over the first 0.4 s, out over the last 3.5 s.
for (let i = 0; i < N; i++) {
  const t = i / SR;
  const g = smooth(t, 0, 0.4) * (1 - smooth(t, DURATION - 3.5, DURATION - 0.1));
  L[i] *= g; R[i] *= g;
}

// Master: gentle saturation, then normalise to −1 dBFS peak (loudness is set in ffmpeg).
let peak = 0;
for (let i = 0; i < N; i++) {
  L[i] = Math.tanh(L[i] * 1.1); R[i] = Math.tanh(R[i] * 1.1);
  peak = Math.max(peak, Math.abs(L[i]), Math.abs(R[i]));
}
const norm = 0.89 / peak;

// 16-bit stereo WAV.
const data = Buffer.alloc(N * 4);
for (let i = 0; i < N; i++) {
  data.writeInt16LE(Math.round(clamp(L[i] * norm, -1, 1) * 32767), i * 4);
  data.writeInt16LE(Math.round(clamp(R[i] * norm, -1, 1) * 32767), i * 4 + 2);
}
const header = Buffer.alloc(44);
header.write('RIFF', 0); header.writeUInt32LE(36 + data.length, 4); header.write('WAVE', 8);
header.write('fmt ', 12); header.writeUInt32LE(16, 16); header.writeUInt16LE(1, 20); header.writeUInt16LE(2, 22);
header.writeUInt32LE(SR, 24); header.writeUInt32LE(SR * 4, 28); header.writeUInt16LE(4, 32); header.writeUInt16LE(16, 34);
header.write('data', 36); header.writeUInt32LE(data.length, 40);
const out = join(dirname(fileURLToPath(import.meta.url)), '..', 'public', DAY ? 'music-day.wav' : 'music.wav');
writeFileSync(out, Buffer.concat([header, data]));
console.log(`Wrote ${out} (${DURATION} s, peak normalised from ${peak.toFixed(2)})`);
