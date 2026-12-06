import React from 'react';
import {C, F, NOTCH} from './tokens';
import {TrayFill, House} from './icons';

/** The clock the open panel shows in its camera band (the day film moves it through the day). */
export const BandClock = React.createContext('09:41');

export const SCREEN_W = 1512;
export const SCREEN_H = 982;
export const CENTER_X = SCREEN_W / 2;

export const txt = (f: (typeof F)[string], color: string = C.primary, extra: React.CSSProperties = {}): React.CSSProperties => ({
  ...f,
  color,
  lineHeight: 1,
  whiteSpace: 'nowrap',
  letterSpacing: f.fontSize >= 20 ? '-0.01em' : '-0.003em',
  ...extra,
});

/** The left and right ears either side of the camera, `ear` points wide, at notch height. */
export const Ears: React.FC<{ear: number; left: React.ReactNode; right: React.ReactNode; align?: 'center' | 'edges'}> = ({ear, left, right, align = 'center'}) => {
  const box = (side: 'l' | 'r', node: React.ReactNode): React.CSSProperties => ({
    position: 'absolute',
    top: 0,
    height: NOTCH.height,
    width: ear,
    left: side === 'l' ? CENTER_X - NOTCH.width / 2 - ear : CENTER_X + NOTCH.width / 2,
    display: 'flex',
    alignItems: 'center',
    justifyContent: align === 'center' ? 'center' : side === 'l' ? 'flex-start' : 'flex-end',
    padding: align === 'edges' ? '0 16px' : 0,
    boxSizing: 'border-box',
  });
  return (
    <>
      <div style={box('l', left)}>{left}</div>
      <div style={box('r', right)}>{right}</div>
    </>
  );
};

/** Album art drawn for the film: warm light over a dusk gradient, echoing the Zenith icon. */
export const AlbumArt: React.FC<{size: number; radius: number; stroke?: boolean}> = ({size, radius, stroke}) => (
  <div
    style={{
      width: size,
      height: size,
      borderRadius: radius,
      position: 'relative',
      overflow: 'hidden',
      flexShrink: 0,
      background:
        'radial-gradient(120% 90% at 18% 110%, rgb(255,150,72) 0%, rgba(255,120,80,0) 55%),' +
        'radial-gradient(90% 80% at 85% 10%, rgb(120,82,255) 0%, rgba(120,82,255,0) 60%),' +
        'linear-gradient(160deg, rgb(150,70,220) 0%, rgb(226,82,140) 55%, rgb(255,128,92) 100%)',
      boxShadow: stroke ? 'inset 0 0 0 0.5px rgba(255,255,255,0.12)' : undefined,
    }}
  >
    <div
      style={{
        position: 'absolute',
        width: size * 0.5,
        height: size * 0.5,
        left: size * 0.25,
        top: size * 0.36,
        borderRadius: '50%',
        background: 'radial-gradient(circle at 50% 40%, rgba(255,236,214,0.95), rgba(255,190,150,0.0) 70%)',
      }}
    />
    <div style={{position: 'absolute', left: 0, right: 0, top: size * 0.66, height: 1, background: 'rgba(255,240,230,0.35)'}} />
  </div>
);
/** The art's accent, clamped for contrast on black (as the app does). */
export const ART_TINT = 'rgb(240,112,158)';

/** The four live music bars: 3 pt wide, radius 1.5, scaling from the centre (BarsLayer.swift). */
const BAR_KEYS = [
  {d: 1.45, k: [0.35, 0.9, 0.5, 1.0, 0.45, 0.8, 0.3, 0.7, 0.35]},
  {d: 1.7, k: [0.6, 0.3, 1.0, 0.55, 0.85, 0.4, 0.95, 0.5, 0.6]},
  {d: 1.3, k: [0.45, 1.0, 0.65, 0.3, 0.9, 0.6, 0.4, 0.85, 0.45]},
  {d: 1.6, k: [0.3, 0.7, 0.4, 0.95, 0.35, 0.75, 1.0, 0.5, 0.3]},
];
function barScale(i: number, t: number): number {
  const {d, k} = BAR_KEYS[i];
  const local = ((((t + i * 0.23) % d) + d) % d) / d;
  const seg = local * (k.length - 1);
  const j = Math.min(k.length - 2, Math.floor(seg));
  const u = seg - j;
  const s = u * u * (3 - 2 * u); // smoothstep between keyframes (cubic timing)
  return k[j] + (k[j + 1] - k[j]) * s;
}
export const Bars: React.FC<{t: number; color: string}> = ({t, color}) => (
  <div style={{width: 19, height: 16, display: 'flex', justifyContent: 'space-between', alignItems: 'center'}}>
    {[0, 1, 2, 3].map((i) => (
      <div key={i} style={{width: 3, height: 16, borderRadius: 1.5, background: color, transform: `scaleY(${barScale(i, t)})`}} />
    ))}
  </div>
);

/** Battery as the panel draws it: 25×12 body, 1 pt stroke, inset fill, small nub. */
export const Battery: React.FC<{percent: number}> = ({percent}) => (
  <div style={{display: 'flex', alignItems: 'center', gap: 5}}>
    <span style={txt(F.compact)}>{Math.round(percent * 100)}%</span>
    <div style={{display: 'flex', alignItems: 'center', gap: 1}}>
      <div style={{width: 25, height: 12, borderRadius: 3.5, boxShadow: 'inset 0 0 0 1px rgba(255,255,255,0.6)', padding: 2, boxSizing: 'border-box'}}>
        <div style={{width: 19 * percent, height: 8, borderRadius: 2, background: C.primary}} />
      </div>
      <div style={{width: 1.5, height: 4, borderRadius: 1, background: 'rgba(255,255,255,0.6)'}} />
    </div>
  </div>
);

/** The camera band: clock and Home/Tray switch left of the camera, battery right. */
export const CameraBand: React.FC<{onTray?: boolean; trayCount?: number; panelWidth?: number}> = ({onTray, trayCount = 0, panelWidth = 440}) => {
  const clock = React.useContext(BandClock);
  const side = (panelWidth - NOTCH.width) / 2 - 14;
  const left = CENTER_X - panelWidth / 2;
  return (
    <>
      <div style={{position: 'absolute', top: 0, height: NOTCH.height, left: left + 14, width: side, display: 'flex', alignItems: 'center', gap: 8}}>
        <span style={txt(F.compact)}>{clock}</span>
        <div
          style={{
            minWidth: 28,
            height: 24,
            padding: '0 7px',
            boxSizing: 'border-box',
            borderRadius: 12,
            background: 'rgba(255,255,255,0.08)',
            color: C.secondary,
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'center',
            gap: 4,
          }}
        >
          {onTray ? <House size={12} /> : <TrayFill size={12} />}
          {!onTray && trayCount > 0 && <span style={txt(F.grid, C.secondary)}>{trayCount}</span>}
        </div>
      </div>
      <div style={{position: 'absolute', top: 0, height: NOTCH.height, right: SCREEN_W - (CENTER_X + panelWidth / 2) + 14, width: side, display: 'flex', alignItems: 'center', justifyContent: 'flex-end'}}>
        <Battery percent={0.86} />
      </div>
    </>
  );
};

export const fmtTime = (s: number) => {
  const m = Math.floor(s / 60);
  const r = Math.floor(s % 60);
  return `${m}:${r.toString().padStart(2, '0')}`;
};
