import React from 'react';
import {AbsoluteFill, Audio, Img, staticFile, useCurrentFrame, useVideoConfig} from 'remotion';
import {BASE, BEZEL, K, Laptop, LID, LID_OPEN_TILT} from './scene/Laptop';
import {Screen} from './scene/Screen';
import {CAPTIONS, FRAMING, T} from './timeline';
import {easeInOutStrong, easeOutCubic, easeOutStrong, lerp, ramp} from './island/spring';
import {FONT_ROUNDED, FONT_TEXT} from './island/tokens';
import {loadFonts} from './fonts';

loadFonts();

export type FilmProps = {layout: 'wide' | 'square'; /** Thumbnail mode: no captions. */ bare?: boolean};

type Cam = {pitch: number; yaw: number; s: number; x: number; y: number; z: number};

/** World position (points) of a point on the open screen. */
function onScreen(sx: number, sy: number): {x: number; y: number; z: number} {
  const a = (LID_OPEN_TILT * Math.PI) / 180;
  const ly = -LID.h + BEZEL.top + sy;
  return {x: sx - 756, y: ly * Math.cos(a) - 1, z: ly * Math.sin(a) + 4};
}

function mixCam(a: Cam, b: Cam, t: number): Cam {
  return {
    pitch: lerp(a.pitch, b.pitch, t),
    yaw: lerp(a.yaw, b.yaw, t),
    // Zoom in log space so the dolly feels even all the way in.
    s: Math.exp(lerp(Math.log(a.s), Math.log(b.s), t)),
    x: lerp(a.x, b.x, t),
    y: lerp(a.y, b.y, t),
    z: lerp(a.z, b.z, t),
  };
}

const PERSPECTIVE = 1900;

function camera(now: number, layout: FilmProps['layout']): Cam {
  const wide = layout === 'wide';
  const deck = {x: 0, y: 0, z: BASE.d * 0.45};
  const lidMid = onScreen(756, 470);
  // Compact shapes get a tighter shot than open panels; the camera eases between the two.
  let p = 0;
  for (const f of FRAMING) p = lerp(p, f.panel ? 1 : 0, easeInOutStrong(ramp(now, f.at - 0.2, f.at + 0.7)));
  const sC = wide ? 3.1 : 2.15, sP = wide ? 2.35 : 1.9;
  const sClose = Math.exp(lerp(Math.log(sC), Math.log(sP), p));
  // Keep the screen's top edge about 100 px from the top of the frame.
  const close = onScreen(756, (540 - 100) / sClose);
  const A: Cam = {pitch: -34, yaw: -30, s: wide ? 0.43 : 0.37, ...deck};
  const B: Cam = {pitch: -16, yaw: -9, s: wide ? 0.52 : 0.44, x: lerp(deck.x, lidMid.x, 0.75) - (wide ? 173 : 170), y: lerp(deck.y, lidMid.y, 0.75) + (wide ? 135 : 0), z: lerp(deck.z, lidMid.z, 0.75)};
  const C: Cam = {pitch: -LID_OPEN_TILT, yaw: 0, s: sClose, ...close};
  const D: Cam = {pitch: -21, yaw: 20, s: wide ? 0.5 : 0.42, x: lidMid.x, y: lidMid.y + 140, z: lidMid.z + 200};
  let c = mixCam(A, B, easeInOutStrong(ramp(now, T.orbit[0], T.orbit[1])));
  c = mixCam(c, C, easeInOutStrong(ramp(now, T.zoomIn[0], T.zoomIn[1])));
  c = mixCam(c, D, easeInOutStrong(ramp(now, T.pullBack[0], T.pullBack[1])));
  // A slow drift across the end card keeps the laptop alive behind it.
  c.yaw += 6 * easeOutCubic(ramp(now, T.pullBack[1], T.endCard[1]));
  return c;
}

const Caption: React.FC<{now: number; layout: FilmProps['layout']}> = ({now, layout}) => {
  const c = CAPTIONS.find((x) => now >= x.from && now <= x.to + 0.3);
  if (!c) return null;
  const inP = easeOutStrong(ramp(now, c.from, c.from + 0.5));
  const outP = easeOutCubic(ramp(now, c.to, c.to + 0.25));
  return (
    <div
      style={{
        position: 'absolute', left: 0, right: 0, bottom: layout === 'wide' ? 140 : 112, textAlign: 'center',
        fontFamily: FONT_TEXT, fontWeight: 600, fontSize: layout === 'wide' ? 44 : 40, letterSpacing: 0, color: 'white',
        opacity: inP * (1 - outP), transform: `translateY(${(1 - inP) * 14}px)`, textShadow: '0 2px 24px rgba(0,0,0,0.45)',
      }}
    >
      {c.text}
    </div>
  );
};

const EndCard: React.FC<{now: number; layout: FilmProps['layout']}> = ({now, layout}) => {
  const t0 = T.endCard[0] + 0.35;
  const step = (i: number) => easeOutStrong(ramp(now, t0 + [0, 0.14, 0.26, 0.36][i], t0 + [0, 0.14, 0.26, 0.36][i] + 0.7));
  const wide = layout === 'wide';
  const item = (i: number, dy: number): React.CSSProperties => ({opacity: step(i), transform: `translateY(${(1 - step(i)) * dy}px)`});
  if (now < t0) return null;
  const icon = wide ? 200 : 190;
  return (
    <AbsoluteFill style={{alignItems: 'center', justifyContent: 'center', flexDirection: 'column'}}>
      {/* The icon's own warm light, spilling onto the black stage. */}
      <div style={{position: 'absolute', left: '50%', top: '50%', width: 1200, height: 1200, marginLeft: -600, marginTop: -760, opacity: step(0),
        background: 'radial-gradient(closest-side, rgba(255,120,90,0.2), rgba(214,70,140,0.08) 55%, rgba(0,0,0,0) 100%)'}} />
      <svg width="100%" height="100%" style={{position: 'absolute', inset: 0, opacity: 0.07 * step(0), mixBlendMode: 'overlay'}}>
        <filter id="endGrain"><feTurbulence type="fractalNoise" baseFrequency="0.9" numOctaves={2} stitchTiles="stitch" /></filter>
        <rect width="100%" height="100%" filter="url(#endGrain)" />
      </svg>
      <div style={{...item(0, 18), transform: `translateY(${(1 - step(0)) * 18}px) scale(${0.94 + 0.06 * step(0)})`}}>
        <Img src={staticFile('zenith-icon.png')} style={{width: icon, height: icon, display: 'block', filter: 'drop-shadow(0 24px 60px rgba(255,110,90,0.28))'}} />
      </div>
      <div style={{...item(1, 14), marginTop: 28, fontFamily: FONT_TEXT, fontWeight: 650, fontSize: wide ? 84 : 80, letterSpacing: '-0.01em', color: 'white', lineHeight: 1}}>Zenith</div>
      <div style={{...item(2, 12), marginTop: 18, fontFamily: FONT_TEXT, fontWeight: 500, fontSize: wide ? 34 : 32, letterSpacing: '-0.01em', color: 'rgba(255,255,255,0.72)'}}>A Dynamic Island for your Mac. Free.</div>
      <div style={{...item(3, 10), marginTop: 30, fontFamily: FONT_ROUNDED, fontWeight: 600, fontSize: wide ? 26 : 25, color: 'rgba(255,255,255,0.6)'}}>
        Download at github.com/Redfox-OSS/Zenith
      </div>
    </AbsoluteFill>
  );
};

export const Film: React.FC<FilmProps> = ({layout, bare}) => {
  const frame = useCurrentFrame();
  const {fps, width, height} = useVideoConfig();
  const now = frame / fps;

  const lidAngle = lerp(-90, LID_OPEN_TILT, easeInOutStrong(ramp(now, T.lidOpen[0], T.lidOpen[1])));
  const wake = easeOutCubic(ramp(now, T.screenWake[0], T.screenWake[1]));
  const cam = camera(now, layout);
  const camZ = PERSPECTIVE - (PERSPECTIVE * K) / cam.s;

  const stageIn = easeOutCubic(ramp(now, T.laptopIn[0], T.laptopIn[1]));
  const endDim = easeInOutStrong(ramp(now, T.endCard[0], T.endCard[0] + 1.1));
  // The glass reflection is for wide shots; it would grey the island's black in the close-up.
  const glass = 1 - easeInOutStrong(ramp(now, T.zoomIn[0], T.zoomIn[0] + 1.6)) + easeInOutStrong(ramp(now, T.pullBack[0] + 0.8, T.pullBack[1]));
  const scrim = easeOutCubic(ramp(now, T.zoomIn[0] + 1.2, T.zoomIn[1])) * (1 - easeOutCubic(ramp(now, T.pullBack[0], T.pullBack[0] + 1)));

  return (
    <AbsoluteFill style={{background: '#000', overflow: 'hidden'}}>
      {/* Original soundtrack, made by scripts/compose-music.mjs and locked to the edit (the beat lands at T.music). */}
      {!bare && <Audio src={staticFile('music.m4a')} />}
      <AbsoluteFill style={{opacity: stageIn * (1 - endDim), background: 'radial-gradient(70% 70% at 50% 42%, #1a1a22 0%, #0a0a0e 55%, #000 100%)'}}>
        <div style={{position: 'absolute', inset: 0, perspective: PERSPECTIVE, perspectiveOrigin: '50% 50%'}}>
          <div
            style={{
              position: 'absolute', left: width / 2, top: height / 2, width: 0, height: 0, transformStyle: 'preserve-3d',
              transform: `translateZ(${camZ}px) rotateX(${cam.pitch}deg) rotateY(${cam.yaw}deg) translate3d(${-cam.x * K}px, ${-cam.y * K}px, ${-cam.z * K}px)`,
            }}
          >
            <Laptop lidAngle={lidAngle} glow={wake} glass={glass} screen={<Screen now={now} wake={wake} />} />
          </div>
        </div>
      </AbsoluteFill>
      <AbsoluteFill style={{opacity: scrim, background: 'linear-gradient(180deg, rgba(0,0,0,0) 62%, rgba(0,0,0,0.55) 100%)'}} />
      <AbsoluteFill style={{opacity: scrim, background: 'linear-gradient(90deg, rgba(0,0,0,0.42) 0px, rgba(0,0,0,0) 240px, rgba(0,0,0,0) calc(100% - 240px), rgba(0,0,0,0.42) 100%)'}} />
      {!bare && <Caption now={now} layout={layout} />}
      <EndCard now={now} layout={layout} />
    </AbsoluteFill>
  );
};
