import React from 'react';

// Original glyphs drawn for the video, sized like the app's symbols. All fill with currentColor.
type P = {size?: number; color?: string; style?: React.CSSProperties};

const Svg: React.FC<P & {vb?: number; children: React.ReactNode}> = ({size = 14, color, style, vb = 24, children}) => (
  <svg width={size} height={size} viewBox={`0 0 ${vb} ${vb}`} style={{display: 'block', color, overflow: 'visible', ...style}}>
    {children}
  </svg>
);

export const SpeakerWaves: React.FC<P & {waves?: number}> = ({waves = 3, ...p}) => (
  <Svg {...p}>
    <path d="M2.2 9.2c0-.8.6-1.4 1.4-1.4h3.1l4.6-4c.8-.7 2-.1 2 .9v14.6c0 1-1.2 1.6-2 .9l-4.6-4H3.6c-.8 0-1.4-.6-1.4-1.4z" fill="currentColor" />
    {waves >= 1 && <path d="M16 9.3c.8.7 1.2 1.6 1.2 2.7s-.4 2-1.2 2.7" stroke="currentColor" strokeWidth={1.9} strokeLinecap="round" fill="none" />}
    {waves >= 2 && <path d="M18.4 6.9c1.4 1.3 2.2 3.1 2.2 5.1s-.8 3.8-2.2 5.1" stroke="currentColor" strokeWidth={1.9} strokeLinecap="round" fill="none" />}
    {waves >= 3 && <path d="M20.8 4.5c2 1.9 3.2 4.6 3.2 7.5s-1.2 5.6-3.2 7.5" stroke="currentColor" strokeWidth={1.9} strokeLinecap="round" fill="none" />}
  </Svg>
);

export const SpeakerSmall: React.FC<P> = (p) => (
  <Svg {...p}>
    <path d="M4 9.2c0-.8.6-1.4 1.4-1.4h3.1l4.6-4c.8-.7 2-.1 2 .9v14.6c0 1-1.2 1.6-2 .9l-4.6-4H5.4c-.8 0-1.4-.6-1.4-1.4z" fill="currentColor" />
  </Svg>
);

export const Sun: React.FC<P> = (p) => (
  <Svg {...p}>
    <circle cx={12} cy={12} r={4.6} fill="currentColor" />
    {Array.from({length: 8}).map((_, i) => {
      const a = (i * Math.PI) / 4;
      const r1 = 7.6, r2 = 10.4;
      return (
        <line key={i} x1={12 + Math.cos(a) * r1} y1={12 + Math.sin(a) * r1} x2={12 + Math.cos(a) * r2} y2={12 + Math.sin(a) * r2}
          stroke="currentColor" strokeWidth={2.1} strokeLinecap="round" />
      );
    })}
  </Svg>
);

export const Play: React.FC<P> = (p) => (
  <Svg {...p}><path d="M6 4.6c0-1.1 1.2-1.8 2.1-1.2l11.6 7.4c.9.6.9 1.8 0 2.4L8.1 20.6c-.9.6-2.1-.1-2.1-1.2z" fill="currentColor" /></Svg>
);
export const Pause: React.FC<P> = (p) => (
  <Svg {...p}>
    <rect x={5} y={3} width={5} height={18} rx={1.6} fill="currentColor" />
    <rect x={14} y={3} width={5} height={18} rx={1.6} fill="currentColor" />
  </Svg>
);
const Tri: React.FC<{x: number; flip?: boolean}> = ({x, flip}) => (
  <path transform={flip ? `translate(24 0) scale(-1 1)` : undefined}
    d={`M${x} 6.3c0-.9 1-1.4 1.7-.9l8.2 5.7c.6.4.6 1.4 0 1.8l-8.2 5.7c-.7.5-1.7 0-1.7-.9z`} fill="currentColor" />
);
export const Forward: React.FC<P> = (p) => (<Svg {...p}><Tri x={1.5} /><Tri x={11.5} /></Svg>);
export const Backward: React.FC<P> = (p) => (<Svg {...p}><Tri x={1.5} flip /><Tri x={11.5} flip /></Svg>);

export const AirPlayAudio: React.FC<P> = (p) => (
  <Svg {...p}>
    <path d="M6.3 17.2A8.6 8.6 0 1 1 17.7 17.2" stroke="currentColor" strokeWidth={1.7} fill="none" strokeLinecap="round" />
    <path d="M8.8 14.6a5 5 0 1 1 6.4 0" stroke="currentColor" strokeWidth={1.7} fill="none" strokeLinecap="round" />
    <circle cx={12} cy={11} r={1.9} fill="currentColor" />
    <path d="M12 15.2l4.4 5.6c.3.4 0 1-.5 1H8.1c-.5 0-.8-.6-.5-1z" fill="currentColor" />
  </Svg>
);

export const MusicNote: React.FC<P> = (p) => (
  <Svg {...p}>
    <path d="M9 17.5V5.6c0-.6.4-1.1 1-1.2l8.4-1.6c.6-.1 1.1.3 1.1.9V15" stroke="currentColor" strokeWidth={2} fill="none" strokeLinecap="round" />
    <ellipse cx={6.4} cy={17.6} rx={3} ry={2.5} fill="currentColor" />
    <ellipse cx={16.9} cy={15.2} rx={3} ry={2.5} fill="currentColor" />
  </Svg>
);

export const TrayFill: React.FC<P> = (p) => (
  <Svg {...p}>
    <path d="M5.6 4h12.8c1 0 1.8.6 2.1 1.5L23 13v5.2c0 1.5-1.2 2.8-2.8 2.8H3.8C2.2 21 1 19.7 1 18.2V13l2.5-7.5C3.8 4.6 4.6 4 5.6 4zm-1.8 9h4.6c.5 0 .9.4 1 .8.3 1.2 1.3 2 2.6 2h0c1.3 0 2.3-.8 2.6-2 .1-.4.5-.8 1-.8h4.6l-2.1-6.6c-.1-.2-.3-.4-.6-.4H6.5c-.3 0-.5.2-.6.4z" fill="currentColor" fillRule="evenodd" />
  </Svg>
);
export const House: React.FC<P> = (p) => (
  <Svg {...p}>
    <path d="M12.9 2.9l9.2 8c.6.5.2 1.6-.6 1.6H20v7.6c0 .8-.6 1.4-1.4 1.4h-3.7v-6h-5.8v6H5.4c-.8 0-1.4-.6-1.4-1.4v-7.6H2.5c-.8 0-1.2-1.1-.6-1.6l9.2-8c.5-.5 1.3-.5 1.8 0z" fill="currentColor" />
  </Svg>
);
export const TrayArrowDown: React.FC<P & {filled?: boolean}> = ({filled, ...p}) => (
  <Svg {...p}>
    <path d="M12 2.5v9.2m0 0l-3.6-3.6M12 11.7l3.6-3.6" stroke="currentColor" strokeWidth={2} strokeLinecap="round" strokeLinejoin="round" fill="none" />
    <path d="M4.8 9H3.9L1.8 15.2v4c0 1.2 1 2.3 2.3 2.3h15.8c1.3 0 2.3-1 2.3-2.3v-4L20.1 9h-.9" stroke="currentColor" strokeWidth={1.9} fill={filled ? 'currentColor' : 'none'} strokeLinejoin="round" />
    <path d="M1.9 15.1h5.6c.4 1.5 2.4 2.6 4.5 2.6s4.1-1.1 4.5-2.6h5.6" stroke={filled ? '#000' : 'currentColor'} strokeWidth={1.7} fill="none" strokeLinejoin="round" />
  </Svg>
);

export const TimerGlyph: React.FC<P> = (p) => (
  <Svg {...p}>
    <circle cx={12} cy={13.2} r={8.6} stroke="currentColor" strokeWidth={2.2} fill="none" />
    <path d="M12 13.2V8.6" stroke="currentColor" strokeWidth={2.2} strokeLinecap="round" />
    <path d="M9.4 2.2h5.2" stroke="currentColor" strokeWidth={2.2} strokeLinecap="round" />
    <path d="M19.2 5.2l1.6 1.6" stroke="currentColor" strokeWidth={2.2} strokeLinecap="round" />
  </Svg>
);

export const Sparkle: React.FC<P> = (p) => (
  <Svg {...p}>
    <path d="M12 1.5c.5 0 .8.3.9.8.8 4.6 3.9 7.7 8.6 8.7.5.1.8.5.8 1s-.3.9-.8 1c-4.7 1-7.8 4.1-8.6 8.7-.1.5-.4.8-.9.8s-.8-.3-.9-.8C10.3 17.1 7.2 14 2.5 13c-.5-.1-.8-.5-.8-1s.3-.9.8-1c4.7-1 7.8-4.1 8.6-8.7.1-.5.4-.8.9-.8z" fill="currentColor" />
  </Svg>
);

export const CheckCircle: React.FC<P> = (p) => (
  <Svg {...p}>
    <circle cx={12} cy={12} r={10.5} fill="currentColor" />
    <path d="M7.3 12.4l3.1 3.1 6.3-6.8" stroke="#000" strokeWidth={2.3} strokeLinecap="round" strokeLinejoin="round" fill="none" />
  </Svg>
);

export const CalendarGlyph: React.FC<P> = (p) => (
  <Svg {...p}>
    <rect x={2.5} y={4} width={19} height={17.5} rx={3.5} fill="currentColor" />
    <rect x={4.6} y={9.6} width={14.8} height={9.8} rx={1.6} fill="#000" />
    {[0, 1, 2].map((r) => [0, 1, 2, 3].map((c) => (
      <rect key={`${r}${c}`} x={6.1 + c * 3.2} y={10.9 + r * 2.9} width={2} height={1.8} rx={0.4} fill="currentColor" />
    )))}
  </Svg>
);

export const Share: React.FC<P> = (p) => (
  <Svg {...p}>
    <path d="M12 2.5v12M8 6.3l4-3.8 4 3.8" stroke="currentColor" strokeWidth={2} strokeLinecap="round" strokeLinejoin="round" fill="none" />
    <path d="M8 9.5H6.3C5 9.5 4 10.5 4 11.8v7.4c0 1.3 1 2.3 2.3 2.3h11.4c1.3 0 2.3-1 2.3-2.3v-7.4c0-1.3-1-2.3-2.3-2.3H16" stroke="currentColor" strokeWidth={2} fill="none" strokeLinecap="round" />
  </Svg>
);
export const Copy: React.FC<P> = (p) => (
  <Svg {...p}>
    <rect x={8} y={7.5} width={12.5} height={14.5} rx={2.4} stroke="currentColor" strokeWidth={2} fill="none" />
    <path d="M16 4.6V4.4C16 3.1 15 2 13.6 2H5.9C4.6 2 3.5 3.1 3.5 4.4v11.2C3.5 17 4.6 18 5.9 18H6" stroke="currentColor" strokeWidth={2} fill="none" strokeLinecap="round" />
  </Svg>
);
export const Folder: React.FC<P> = (p) => (
  <Svg {...p}>
    <path d="M2.5 6.4C2.5 5 3.6 4 5 4h4.3c.7 0 1.3.3 1.8.8L12.6 6.4h6.5c1.4 0 2.4 1.1 2.4 2.4v9.8c0 1.4-1.1 2.4-2.4 2.4H5c-1.4 0-2.4-1.1-2.4-2.4z" stroke="currentColor" strokeWidth={2} fill="none" strokeLinejoin="round" />
    <path d="M2.8 9.4h18.4" stroke="currentColor" strokeWidth={2} />
  </Svg>
);
export const Trash: React.FC<P> = (p) => (
  <Svg {...p}>
    <path d="M3.5 6h17M9.3 6V4.3c0-.8.6-1.4 1.4-1.4h2.6c.8 0 1.4.6 1.4 1.4V6M5.6 6l1 13.4c.1 1.2 1.1 2.1 2.3 2.1h6.2c1.2 0 2.2-.9 2.3-2.1L18.4 6" stroke="currentColor" strokeWidth={2} fill="none" strokeLinecap="round" strokeLinejoin="round" />
  </Svg>
);

/** In-ear earbuds drawn as an object: lit from above, like the app's device glyphs. */
export const Earbuds: React.FC<P> = ({size = 16, style}) => {
  const id = 'earbudsGrad';
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" style={{display: 'block', overflow: 'visible', filter: 'drop-shadow(0 0 3px rgba(255,255,255,0.18))', ...style}}>
      <defs>
        <linearGradient id={id} x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stopColor="#fff" />
          <stop offset="1" stopColor="rgb(168,168,168)" />
        </linearGradient>
      </defs>
      {[0, 1].map((i) => (
        <g key={i} transform={i === 1 ? 'translate(24 0) scale(-1 1)' : undefined}>
          <path d="M6 4.2c2.6-.3 4.6 1.5 4.6 3.9 0 1.8-1 3.2-2.5 3.9l-.3 5.2c-.1 1-.8 1.7-1.7 1.7s-1.6-.7-1.7-1.7l-.3-5.1C2.6 11.4 1.4 9.9 1.4 8.2 1.4 6.1 3.4 4.5 6 4.2z" fill={`url(#${id})`} />
          <ellipse cx={9} cy={8.2} rx={1.4} ry={1.7} fill="rgba(0,0,0,0.35)" />
        </g>
      ))}
    </svg>
  );
};

/** The macOS-style arrow pointer, drawn from scratch: black arrow, white rim. */
export const Pointer: React.FC<{size?: number}> = ({size = 22}) => (
  <svg width={size} height={size * 1.45} viewBox="0 0 20 29" style={{display: 'block', overflow: 'visible', filter: 'drop-shadow(0 1.5px 2px rgba(0,0,0,0.45))'}}>
    <path d="M1.5 1.6v21.6l5.2-5 3.5 8.2 3.6-1.5-3.5-8.1h7.3z" fill="#000" stroke="#fff" strokeWidth={1.6} strokeLinejoin="round" />
  </svg>
);

export const ListBullet: React.FC<P> = (p) => (
  <Svg {...p}>
    {[5, 12, 19].map((y) => (
      <React.Fragment key={y}>
        <circle cx={4} cy={y} r={1.9} fill="currentColor" />
        <path d={`M9 ${y}h12`} stroke="currentColor" strokeWidth={2.4} strokeLinecap="round" />
      </React.Fragment>
    ))}
  </Svg>
);

/** A claw hammer, head up and to the left, like the builds' symbol. */
export const Hammer: React.FC<P> = (p) => (
  <Svg {...p}>
    <path d="M3.2 6.6l4.9-4.1c1.9-1.3 4.6-1.2 6.7.4l1.6 1.2-2.3 1.1 1.8 1.8-2.7 2.7-1.9-1.9-1.6 1.4-2.3-.3-2.5 2.2z" fill="currentColor" />
    <path d="M11.5 10.6l2.4-2.4 8 8.9c.7.8.7 2-.1 2.7l-.4.4c-.7.7-1.9.7-2.6-.1z" fill="currentColor" />
  </Svg>
);

/** An open hand, palm out: Claude Code is waiting on you. */
export const HandRaised: React.FC<P> = (p) => (
  <Svg {...p}>
    <path
      d="M8.2 11.4V4.3a1.5 1.5 0 0 1 3 0v6.1-7.6a1.5 1.5 0 0 1 3 0v7.6-6a1.5 1.5 0 0 1 3 0v8.4l.9-2.3a1.5 1.5 0 0 1 2.8 1l-2.1 6.2a7.4 7.4 0 0 1-7 5h-.6a6.9 6.9 0 0 1-6.9-6.9V7.3a1.5 1.5 0 0 1 3 0z"
      fill="currentColor"
    />
  </Svg>
);
