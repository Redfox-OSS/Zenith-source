import React from 'react';
import {lerp} from '../island/spring';

type RGB = [number, number, number];
const hex = (h: string): RGB => [parseInt(h.slice(1, 3), 16), parseInt(h.slice(3, 5), 16), parseInt(h.slice(5, 7), 16)];
const mixRGB = (a: RGB, b: RGB, t: number): RGB => [lerp(a[0], b[0], t), lerp(a[1], b[1], t), lerp(a[2], b[2], t)];
const css = (c: RGB, a = 1) => `rgba(${c[0].toFixed(0)},${c[1].toFixed(0)},${c[2].toFixed(0)},${a})`;

/** Sky colours through the day (hour → zenith, middle, horizon), in the Zenith icon's warm-to-violet family. */
const KEYS: {h: number; top: string; mid: string; hor: string}[] = [
  {h: 0, top: '#05050c', mid: '#0b0a1c', hor: '#1c1436'},
  {h: 6.5, top: '#0d1030', mid: '#2a2456', hor: '#6b3f6e'},
  {h: 7.9, top: '#1d2a5e', mid: '#5b4f8e', hor: '#f0957a'},
  {h: 8.6, top: '#2f58a8', mid: '#7f8fd0', hor: '#f6c09a'},
  {h: 10.3, top: '#2a62c4', mid: '#5f97e0', hor: '#b9d6f2'},
  {h: 13.7, top: '#235bbf', mid: '#4f8fe0', hor: '#a9d0f6'},
  {h: 15.4, top: '#2c5cb5', mid: '#6a90d6', hor: '#f0d2a6'},
  {h: 18.5, top: '#2b2a6e', mid: '#9a4f8e', hor: '#ff8a5c'},
  {h: 19.6, top: '#181845', mid: '#4b2f72', hor: '#c2507a'},
  {h: 21.8, top: '#0a0a22', mid: '#1b1640', hor: '#3a2263'},
  {h: 24, top: '#05050c', mid: '#0b0a1c', hor: '#1c1436'},
];

function skyAt(h: number) {
  let i = 0;
  while (i < KEYS.length - 2 && KEYS[i + 1].h <= h) i++;
  const a = KEYS[i], b = KEYS[i + 1];
  const t = Math.min(1, Math.max(0, (h - a.h) / (b.h - a.h)));
  const s = t * t * (3 - 2 * t);
  return {top: mixRGB(hex(a.top), hex(b.top), s), mid: mixRGB(hex(a.mid), hex(b.mid), s), hor: mixRGB(hex(a.hor), hex(b.hor), s)};
}

/** 0 by day, 1 at night. */
export const nightness = (h: number) => {
  const dusk = Math.min(1, Math.max(0, (h - 19.2) / 1.8));
  const dawn = 1 - Math.min(1, Math.max(0, (h - 6.8) / 1.4));
  return Math.max(dusk, dawn);
};

// Deterministic stars.
const STARS = Array.from({length: 90}, (_, i) => {
  const r = (n: number) => ((Math.sin(i * 127.1 + n * 311.7) * 43758.5453) % 1 + 1) % 1;
  return {x: r(1), y: r(2) ** 1.4, s: 0.8 + r(3) * 1.8, tw: r(4) * 6.28, sp: 0.6 + r(5) * 1.6};
});

/**
 * The backdrop: a full-bleed sky for the hour, a sun (or moon) on its arc, and a dark curved horizon
 * the headlines sit on. `horizon` is the y of the horizon's crest in px.
 */
export const Sky: React.FC<{hour: number; now: number; width: number; height: number; horizon: number}> = ({hour, now, width, height, horizon}) => {
  const c = skyAt(hour);
  const night = nightness(hour);
  // The sun's arc: rises at 7:00 on the left (just clearing the horizon under the title), sets at 20:00 on the right.
  const day = (hour - 7) / 13;
  const sunUp = day > -0.05 && day < 1.05;
  const sx = width * (0.1 + 0.8 * day);
  const sy = horizon + 40 - Math.sin(Math.min(1, Math.max(0, day)) * Math.PI) * (horizon - 170);
  const sunWarm = 1 - Math.sin(Math.min(1, Math.max(0, day)) * Math.PI); // warmer near the horizon
  const sunCol = mixRGB([255, 244, 222], [255, 150, 90], sunWarm);
  // The moon rises after dusk on the left.
  const moonT = Math.min(1, Math.max(0, (hour - 19.8) / 4));
  const mx = width * (0.16 + 0.22 * moonT);
  const my = horizon - 60 - moonT * (horizon - 260);

  return (
    <div style={{position: 'absolute', inset: 0, overflow: 'hidden'}}>
      <div style={{position: 'absolute', inset: 0, background: `linear-gradient(180deg, ${css(c.top)} 0%, ${css(c.mid)} 52%, ${css(c.hor)} ${(horizon / height) * 100}%)`}} />
      {/* Stars come out at night, each on its own twinkle. */}
      {night > 0.01 && (
        <svg width={width} height={horizon} style={{position: 'absolute', left: 0, top: 0, opacity: night}}>
          {STARS.map((s, i) => (
            <circle key={i} cx={s.x * width} cy={s.y * (horizon - 40)} r={s.s} fill="#fff" opacity={0.35 + 0.45 * (0.5 + 0.5 * Math.sin(now * s.sp + s.tw))} />
          ))}
        </svg>
      )}
      {sunUp && (
        <>
          <div style={{position: 'absolute', left: sx - 340, top: sy - 340, width: 680, height: 680, borderRadius: '50%',
            background: `radial-gradient(closest-side, ${css(sunCol, 0.55)}, ${css(sunCol, 0.12)} 45%, ${css(sunCol, 0)} 100%)`}} />
          <div style={{position: 'absolute', left: sx - 46, top: sy - 46, width: 92, height: 92, borderRadius: '50%',
            background: `radial-gradient(circle at 50% 45%, rgb(255,252,244), ${css(sunCol)} 70%)`, boxShadow: `0 0 60px 10px ${css(sunCol, 0.6)}`}} />
        </>
      )}
      {moonT > 0 && (
        <div style={{position: 'absolute', left: mx - 30, top: my - 30, width: 60, height: 60, borderRadius: '50%', opacity: Math.min(1, moonT * 3),
          background: 'radial-gradient(circle at 38% 38%, #f4f1ea, #c9c4d6 75%)', boxShadow: '0 0 50px 8px rgba(200,200,255,0.25)'}} />
      )}
      {/* The horizon: a vast dark sphere rimmed with the sky's own light. */}
      <div style={{position: 'absolute', left: width / 2 - 2600, top: horizon, width: 5200, height: 5200, borderRadius: '50%',
        background: 'radial-gradient(50% 50% at 50% 50%, #05050a 96%, #0c0b14 100%)',
        boxShadow: `0 -2px 0 0 ${css(mixRGB(c.hor, [255, 255, 255], 0.35), 0.7)}, 0 -24px 80px 0 ${css(c.hor, 0.55)}, 0 -110px 240px 40px ${css(c.hor, 0.35)}`}} />
      {/* Fine grain so the gradients never band in the encode. */}
      <svg width={width} height={height} style={{position: 'absolute', inset: 0, opacity: 0.06, mixBlendMode: 'overlay'}}>
        <filter id="daygrain"><feTurbulence type="fractalNoise" baseFrequency="0.9" numOctaves={2} stitchTiles="stitch" /></filter>
        <rect width="100%" height="100%" filter="url(#daygrain)" />
      </svg>
    </div>
  );
};
