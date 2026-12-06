import React from 'react';
import {Island} from '../island/Island';
import {SCREEN_H, SCREEN_W, txt} from '../island/parts';
import {F, NOTCH} from '../island/tokens';
import {Pointer} from '../island/icons';
import {FileThumb, TRAY_TILE_CENTRE} from '../island/panels';
import {easeInOutStrong, easeOutCubic, easeOutStrong, lerp, ramp} from '../island/spring';
import {T} from '../timeline';

/**
 * An original wallpaper: a dark sky with warm light rising from behind a horizon, the same
 * orange → pink → violet as the Zenith icon. Drawn with gradients only.
 */
const Wallpaper: React.FC = () => (
  <div style={{position: 'absolute', inset: 0, background: '#06060b', overflow: 'hidden'}}>
    <div
      style={{
        position: 'absolute',
        inset: 0,
        background:
          'radial-gradient(52% 46% at 50% 30%, rgba(255,146,92,0.95) 0%, rgba(238,86,128,0.62) 42%, rgba(110,60,230,0) 78%),' +
          'radial-gradient(42% 52% at 16% 42%, rgba(214,62,128,0.5) 0%, rgba(214,62,128,0) 70%),' +
          'radial-gradient(46% 56% at 85% 38%, rgba(112,74,255,0.62) 0%, rgba(112,74,255,0) 72%),' +
          'linear-gradient(180deg, #120c26 0%, #08070f 100%)',
      }}
    />
    {/* The horizon: a vast dark sphere rimmed with light. */}
    <div
      style={{
        position: 'absolute',
        left: SCREEN_W / 2 - 1500,
        top: 640,
        width: 3000,
        height: 3000,
        borderRadius: '50%',
        background: 'radial-gradient(50% 50% at 50% 50%, #05050a 92%, #0b0912 100%)',
        boxShadow: '0 -2px 0 0 rgba(255,214,190,0.55), 0 -18px 60px 0 rgba(255,140,100,0.55), 0 -80px 200px 40px rgba(240,90,140,0.35)',
      }}
    />
    {/* Soft ribbons of light. */}
    <div style={{position: 'absolute', left: -200, top: 380, width: 1100, height: 260, borderRadius: '50%', transform: 'rotate(-14deg)', background: 'radial-gradient(closest-side, rgba(255,170,120,0.22), rgba(255,170,120,0))'}} />
    <div style={{position: 'absolute', left: 700, top: 300, width: 1000, height: 240, borderRadius: '50%', transform: 'rotate(12deg)', background: 'radial-gradient(closest-side, rgba(150,110,255,0.25), rgba(150,110,255,0))'}} />
    {/* Fine grain so the gradients never band in the encode. */}
    <svg width={SCREEN_W} height={SCREEN_H} style={{position: 'absolute', inset: 0, opacity: 0.07, mixBlendMode: 'overlay'}}>
      <filter id="grain"><feTurbulence type="fractalNoise" baseFrequency="0.9" numOctaves={2} stitchTiles="stitch" /></filter>
      <rect width="100%" height="100%" filter="url(#grain)" />
    </svg>
  </div>
);

const WifiGlyph: React.FC = () => (
  <svg width={16} height={12} viewBox="0 0 24 18" style={{display: 'block'}}>
    <path d="M12 16.8l2.6-3.1a4 4 0 0 0-5.2 0z" fill="#fff" />
    <path d="M5.6 9.6a9.6 9.6 0 0 1 12.8 0" stroke="#fff" strokeWidth={2.4} fill="none" strokeLinecap="round" />
    <path d="M1.8 5.4a15.4 15.4 0 0 1 20.4 0" stroke="#fff" strokeWidth={2.4} fill="none" strokeLinecap="round" />
  </svg>
);

const MenuBar: React.FC<{opacity: number}> = ({opacity}) => {
  const item = (s: string, bold = false) => (
    <span key={s} style={txt(F.body, 'rgba(255,255,255,0.94)', {fontWeight: bold ? 700 : 500})}>{s}</span>
  );
  return (
    <div style={{position: 'absolute', left: 0, top: 0, width: SCREEN_W, height: NOTCH.height, opacity}}>
      <div style={{position: 'absolute', left: 22, top: 0, height: NOTCH.height, display: 'flex', alignItems: 'center', gap: 21}}>
        <div style={{width: 13, height: 13, borderRadius: 4, background: 'linear-gradient(135deg, #ffb08a, #b26bff)'}} />
        {item('Notes', true)}
        {['File', 'Edit', 'Format', 'View', 'Window', 'Help'].map((s) => item(s))}
      </div>
      <div style={{position: 'absolute', right: 18, top: 0, height: NOTCH.height, display: 'flex', alignItems: 'center', gap: 18}}>
        <div style={{display: 'flex', alignItems: 'center', gap: 1}}>
          <div style={{width: 22, height: 11, borderRadius: 3.2, boxShadow: 'inset 0 0 0 1px rgba(255,255,255,0.5)', padding: 1.8, boxSizing: 'border-box'}}>
            <div style={{width: '86%', height: '100%', borderRadius: 1.6, background: '#fff'}} />
          </div>
          <div style={{width: 1.5, height: 4, borderRadius: 1, background: 'rgba(255,255,255,0.5)'}} />
        </div>
        <WifiGlyph />
        {item('Sun 29 Nov  09:41')}
      </div>
    </div>
  );
};

type Pt = {x: number; y: number};
const mix = (a: Pt, b: Pt, t: number): Pt => ({x: lerp(a.x, b.x, t), y: lerp(a.y, b.y, t)});
/** A gentle arc between two points, so the pointer never travels in a ruler-straight line. */
const arc = (a: Pt, b: Pt, t: number, bend = 0.12): Pt => {
  const m = mix(a, b, t);
  const k = Math.sin(t * Math.PI) * bend;
  return {x: m.x + (b.y - a.y) * k, y: m.y - (b.x - a.x) * k};
};

const SWITCH = {x: 611, y: 17};
const P0 = {x: 1040, y: 540};
const HOVER = {x: 802, y: 18};
const AWAY = {x: 1110, y: 470};
/** The Up next glyph in the open player (panel left 536 + 375, art row top 40 + 14). */
const QUEUE = {x: 913, y: 55};
const CLAUDE_FROM = {x: 1080, y: 430};
const CLAUDE_HOVER = {x: 838, y: 17};
const DRAG_FROM = {x: 1060, y: 600};
const DRAG_TO = {x: 918, y: 104};
const AFTER_DROP = {x: 860, y: 110};
const REST = {x: 700, y: 140};

function pointerAt(now: number): {p: Pt; visible: number; press: number} {
  if (now < T.dragStart - 0.2) {
    let p = P0;
    if (now >= T.pointerToIsland[0]) p = arc(P0, HOVER, easeInOutStrong(ramp(now, T.pointerToIsland[0], T.pointerToIsland[1])));
    if (now >= T.pointerToQueue[0]) p = arc(HOVER, QUEUE, easeInOutStrong(ramp(now, T.pointerToQueue[0], T.pointerToQueue[1])), 0.08);
    if (now >= T.pointerAway[0]) p = arc(QUEUE, AWAY, easeInOutStrong(ramp(now, T.pointerAway[0], T.pointerAway[1])), -0.1);
    const visible = now < T.pointerAway[1] + 0.2 ? 1 : 0;
    const press = Math.max(0, 1 - Math.abs(now - (T.queueOpen - 0.06)) / 0.08);
    return {p, visible, press};
  }
  if (now >= T.claude) {
    let p = arc(CLAUDE_FROM, CLAUDE_HOVER, easeInOutStrong(ramp(now, T.pointerToClaude[0], T.pointerToClaude[1])), -0.08);
    if (now >= T.pointerAwayClaude[0]) p = arc(CLAUDE_HOVER, AWAY, easeInOutStrong(ramp(now, T.pointerAwayClaude[0], T.pointerAwayClaude[1])), 0.1);
    const visible = now >= T.pointerToClaude[0] - 0.3 && now < T.pointerAwayClaude[1] + 0.2 ? 1 : 0;
    return {p, visible, press: 0};
  }
  let p = arc(DRAG_FROM, DRAG_TO, easeInOutStrong(ramp(now, T.dragStart, T.dropOver - 0.05)), 0.08);
  if (now >= T.drop + 0.25) p = arc(DRAG_TO, AFTER_DROP, easeInOutStrong(ramp(now, T.drop + 0.25, T.drop + 0.9)));
  if (now >= T.calendar - 1.25) p = arc(AFTER_DROP, SWITCH, easeInOutStrong(ramp(now, T.calendar - 1.25, T.calendar - 0.45)), -0.1);
  if (now >= T.calendar + 0.15) p = arc(SWITCH, REST, easeInOutStrong(ramp(now, T.calendar + 0.15, T.calendar + 0.9)), 0.1);
  if (now >= T.calendarEnd - 0.4) p = arc(REST, AWAY, easeInOutStrong(ramp(now, T.calendarEnd - 0.4, T.calendarEnd + 0.35)), 0.1);
  const press = Math.max(0, 1 - Math.abs(now - (T.calendar - 0.06)) / 0.08);
  return {p, visible: now < T.calendarEnd + 0.45 ? 1 : 0, press};
}

export const Screen: React.FC<{now: number; wake: number}> = ({now, wake}) => {
  const {p, visible, press} = pointerAt(now);
  const dragging = now >= T.dragStart && now < T.drop + 0.4;
  // On release the file shrinks into its tile.
  const fly = easeOutStrong(ramp(now, T.drop, T.drop + 0.32));
  const filePos = mix({x: p.x - 14, y: p.y + 2}, {x: TRAY_TILE_CENTRE.x, y: TRAY_TILE_CENTRE.y}, now >= T.drop ? fly : 0);
  const fileScale = now >= T.drop ? lerp(1.35, 1, fly) : 1.35;
  const fileOpacity = (now >= T.drop ? 1 - ramp(now, T.drop + 0.22, T.drop + 0.36) : 0.92) * easeOutCubic(ramp(now, T.dragStart, T.dragStart + 0.2));

  return (
    <div style={{position: 'absolute', left: 0, top: 0, width: SCREEN_W, height: SCREEN_H, overflow: 'hidden', background: '#000'}}>
      <div style={{position: 'absolute', inset: 0, opacity: wake, filter: `brightness(${0.4 + 0.6 * wake})`}}>
        <Wallpaper />
      </div>
      <MenuBar opacity={easeOutCubic(ramp(wake, 0.55, 1))} />
      <Island now={now} />
      {dragging && (
        <div style={{position: 'absolute', left: filePos.x - 22, top: filePos.y - 22, width: 44, height: 44, display: 'flex', justifyContent: 'center', transform: `scale(${fileScale})`, opacity: fileOpacity}}>
          <FileThumb size={44} />
        </div>
      )}
      {visible > 0 && wake > 0.9 && (
        <div style={{position: 'absolute', left: p.x - 2, top: p.y - 2, transform: `scale(${1 - 0.08 * press})`, transformOrigin: '2px 2px'}}>
          <Pointer size={17} />
        </div>
      )}
    </div>
  );
};
