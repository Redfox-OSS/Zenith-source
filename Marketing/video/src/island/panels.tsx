import React from 'react';
import {C, F, NOTCH, RADIUS} from './tokens';
import {AlbumArt, ART_TINT, Bars, CameraBand, CENTER_X, Ears, fmtTime, txt} from './parts';
import {
  AirPlayAudio, Backward, CalendarGlyph, CheckCircle, Copy, Earbuds, Folder, Forward, MusicNote, Pause, Share,
  Sparkle, SpeakerSmall, SpeakerWaves, Sun, TimerGlyph, TrayArrowDown, Trash, ListBullet, Hammer, HandRaised,
} from './icons';
import {easeOutCubic, easeOutStrong, ramp, springAt} from './spring';
import {T} from '../timeline';

export type ContentProps = {now: number};

// ───────────────────────────── Now Playing ─────────────────────────────

export const MusicCompact: React.FC<ContentProps> = ({now}) => (
  <Ears ear={40} left={<AlbumArt size={20} radius={5} />} right={<Bars t={now} color={ART_TINT} />} />
);

const TRACK = {title: 'Afterglow', artist: 'Harbour Lights · Long Summer', length: 214, startAt: 71};

/** Where the song is (seconds), as the player sees it. */
const songAt = (now: number) => TRACK.startAt + (now - T.music);

/** Original lyrics written for the film, timed to the song. */
const LYRICS: {time: number; text: string}[] = [
  {time: 68.4, text: 'Streetlights fading in the mirror'},
  {time: 70.0, text: 'Windows down, the radio low'},
  {time: 71.6, text: 'The sky turns gold above the harbour'},
  {time: 73.3, text: 'And I don’t ever want to go'},
  {time: 75.0, text: 'So hold on to the afterglow'},
  {time: 76.8, text: 'Hold on to the afterglow'},
  {time: 78.6, text: '♪'},
];

/** LyricsRules, ported: which line has started, the smooth scroll position, and the word-by-word fill. */
function lineIndex(t: number): number {
  let i = -1;
  LYRICS.forEach((l, k) => { if (l.time <= t) i = k; });
  return i;
}
function scrollPosition(t: number): number {
  const i = lineIndex(t);
  if (i < 0) return -1;
  const gap = i > 0 ? LYRICS[i].time - LYRICS[i - 1].time : 0.5;
  const dur = Math.max(0.15, Math.min(0.5, gap * 0.6));
  const u = Math.min(1, Math.max(0, (t - LYRICS[i].time) / dur));
  return i - 1 + (1 - (1 - u) ** 5);
}
function lineFill(i: number, t: number): number {
  const line = LYRICS[i];
  const chars = line.text.length;
  const gap = i + 1 < LYRICS.length ? LYRICS[i + 1].time - line.time : Infinity;
  const span = Math.min(gap * 0.92, Math.max(0.8, chars * 0.075));
  return Math.min(1, Math.max(0, (t - line.time) / span));
}
function wordEdge(text: string, fill: number): number {
  const words = text.split(' ').filter(Boolean);
  if (fill <= 0) return 0;
  if (fill >= 1) return 1;
  const letters = words.reduce((a, w) => a + w.length, 0);
  let done = 0, before = 0;
  for (const w of words) {
    const share = w.length / letters;
    if (fill < done + share) {
      const local = (fill - done) / share;
      return (before + w.length * local * local * (3 - 2 * local)) / text.length;
    }
    done += share;
    before += w.length + 1;
  }
  return 1;
}

const LYRICS_H = 54;
const ROW = 18;

/** Three timed lines under the song: they glide up, and the line being sung fills word by word. */
const LyricsLines: React.FC<{now: number; top: number; left: number}> = ({now, top, left}) => {
  const t = songAt(now);
  const pos = scrollPosition(t);
  const cur = lineIndex(t);
  const rows: React.ReactNode[] = [];
  for (let i = Math.max(0, Math.floor(pos) - 1); i <= Math.min(LYRICS.length - 1, Math.ceil(pos) + 3); i++) {
    const d = i - pos;
    const active = Math.max(0, 1 - Math.abs(d));
    const text = LYRICS[i].text;
    const fill = i <= pos + 1.0001 && i <= cur ? wordEdge(text, lineFill(i, t)) : 0;
    const f = fill * 100;
    rows.push(
      <div key={i} style={{position: 'absolute', left: 0, right: 0, top: LYRICS_H / 2 - ROW / 2 + d * ROW, height: ROW, display: 'flex', justifyContent: 'center', alignItems: 'center',
        transform: `scale(${0.96 + 0.04 * active})`, opacity: 0.55 + 0.45 * active}}>
        <span style={{position: 'relative', fontFamily: F.peekTitle.fontFamily, fontWeight: 600, fontSize: 12, lineHeight: 1, whiteSpace: 'nowrap', color: C.tertiaryText}}>
          {text}
          <span style={{position: 'absolute', left: 0, top: 0, color: C.primary, opacity: active,
            WebkitMaskImage: `linear-gradient(90deg, #000 ${Math.max(0, f - 4)}%, rgba(0,0,0,0.35) ${f}%, transparent ${Math.min(100, f + 5)}%)`,
            maskImage: `linear-gradient(90deg, #000 ${Math.max(0, f - 4)}%, rgba(0,0,0,0.35) ${f}%, transparent ${Math.min(100, f + 5)}%)`}}>
            {text}
          </span>
        </span>
      </div>,
    );
  }
  return (
    <div style={{position: 'absolute', left, top, width: 440, height: LYRICS_H, overflow: 'hidden',
      WebkitMaskImage: 'linear-gradient(180deg, transparent 0%, #000 18%, #000 82%, transparent 100%)',
      maskImage: 'linear-gradient(180deg, transparent 0%, #000 18%, #000 82%, transparent 100%)'}}>
      {rows}
    </div>
  );
};

/** The next songs in your Spotify queue (all original, made up for the film). */
const UP_NEXT = [
  {title: 'Slow Tide', artist: 'Marlow Bay'},
  {title: 'Lanterns', artist: 'Ada Vale'},
  {title: 'Night Swim', artist: 'The Glass Hours'},
];

/** Panel height with lyrics and the volume row on (MediaCard.lyricsHeight and volumeRowHeight). */
export const MUSIC_PANEL_H = NOTCH.height + 148 + 26 + LYRICS_H + 24;

export const MusicPanel: React.FC<ContentProps> = ({now}) => {
  const left = CENTER_X - 220; // body left
  const elapsed = songAt(now);
  const frac = elapsed / TRACK.length;
  const abs = (x: number, y: number, extra: React.CSSProperties = {}): React.CSSProperties => ({position: 'absolute', left: left + x, top: y, ...extra});
  const centre = (x: number, y: number, w: number, h: number): React.CSSProperties =>
    abs(x - w / 2, y - h / 2, {width: w, height: h, display: 'flex', alignItems: 'center', justifyContent: 'center'});
  // Up next swaps in for the lyrics and transport with a quick crossfade (snappy, 0.22 s); the panel keeps its size.
  const q = easeOutCubic(ramp(now, T.queueOpen, T.queueOpen + 0.22));
  const L = LYRICS_H;
  return (
    <>
      <CameraBand trayCount={2} />
      <div style={abs(20, 40)}><AlbumArt size={56} radius={12} stroke /></div>
      <div style={abs(88, 47, {display: 'flex', flexDirection: 'column', gap: 5})}>
        <span style={txt(F.peekTitle)}>{TRACK.title}</span>
        <span style={txt(F.body, C.secondary)}>{TRACK.artist}</span>
      </div>
      <div style={abs(361, 40, {width: 28, height: 28, display: 'flex', alignItems: 'center', justifyContent: 'center'})}>
        <ListBullet size={11} color={q > 0.5 ? C.primary : C.tertiaryText} />
      </div>
      <div style={abs(401, 46)}><Bars t={now} color={C.secondary} /></div>

      <div style={{opacity: 1 - q}}>
        <LyricsLines now={now} top={104} left={left} />
        <span style={abs(20, 120 + L, txt(F.caption, C.secondary, {fontVariantNumeric: 'tabular-nums', fontSize: 11}))}>{fmtTime(elapsed)}</span>
        <div style={abs(62, 123 + L, {width: 312, height: 5, borderRadius: 2.5, background: 'rgba(255,255,255,0.08)', overflow: 'hidden'})}>
          <div style={{width: 312 * frac, height: 5, background: C.scrubFill, borderRadius: 2.5}} />
        </div>
        <span style={abs(381, 120 + L, txt(F.caption, C.secondary, {fontVariantNumeric: 'tabular-nums', width: 40, textAlign: 'right'}))}>
          −{fmtTime(TRACK.length - elapsed)}
        </span>

        <div style={centre(30, 156 + L, 36, 32)}><MusicNote size={14} color="rgba(255,255,255,0.5)" /></div>
        <div style={centre(122, 156 + L, 36, 32)}><Backward size={16} color={C.primary} /></div>
        <div style={centre(220, 156 + L, 46, 32)}><Pause size={20} color={C.primary} /></div>
        <div style={centre(318, 156 + L, 36, 32)}><Forward size={16} color={C.primary} /></div>
        <div style={centre(412, 156 + L, 36, 32)}><AirPlayAudio size={15} color={C.secondary} /></div>

        <div style={centre(30, 185 + L, 20, 20)}><SpeakerSmall size={11} color={C.secondary} /></div>
        <div style={abs(62, 182.5 + L, {width: 320, height: 5, borderRadius: 2.5, background: 'rgba(255,255,255,0.08)', overflow: 'hidden'})}>
          <div style={{width: 320 * 0.82, height: 5, background: C.scrubFill, borderRadius: 2.5}} />
        </div>
        <div style={centre(412, 185 + L, 20, 20)}><SpeakerWaves size={12} color={C.secondary} /></div>
      </div>

      {q > 0 && (
        <div style={abs(14, 160, {width: 412, opacity: q})}>
          <div style={txt(F.caption, C.tertiaryText, {paddingLeft: 6, marginBottom: 6})}>Up next</div>
          {UP_NEXT.map((tr, i) => (
            <div key={tr.title} style={{height: 24, display: 'flex', alignItems: 'center', gap: 6, padding: '0 6px', borderRadius: 8,
              background: i === 0 ? `rgba(255,255,255,${0.06 * easeOutCubic(ramp(now, T.queueOpen + 1.1, T.queueOpen + 1.3))})` : 'transparent'}}>
              <span style={txt(F.grid, C.tertiaryText, {width: 14, textAlign: 'right'})}>{i + 1}</span>
              <span style={txt(F.body, C.primary)}>{tr.title}</span>
              <span style={txt(F.body, C.secondary, {marginLeft: 4})}>{tr.artist}</span>
            </div>
          ))}
        </div>
      )}

      <PageDots selected={0} y={MUSIC_PANEL_H - 14} />
    </>
  );
};

/** Page dots: activity pages as 5 pt dots, the calendar as a small glyph; the selected one in a capsule. */
const PageDots: React.FC<{selected: number; y: number; activities?: number}> = ({selected, y, activities = 1}) => (
  <div style={{position: 'absolute', left: CENTER_X - 50, top: y - 12, width: 100, height: 24, display: 'flex', justifyContent: 'center'}}>
    {Array.from({length: activities + 1}, (_, i) => i).map((i) => (
      <div key={i} style={{width: 24, height: 24, display: 'flex', alignItems: 'center', justifyContent: 'center', position: 'relative'}}>
        {i === selected && <div style={{position: 'absolute', width: 20, height: 12, borderRadius: 6, background: C.tertiary}} />}
        {i < activities ? (
          <div style={{width: 5, height: 5, borderRadius: 2.5, background: i === selected ? C.primary : C.tertiaryText, position: 'relative'}} />
        ) : (
          <CalendarGlyph size={9} color={i === selected ? C.primary : C.tertiaryText} style={{position: 'relative'}} />
        )}
      </div>
    ))}
  </div>
);

// ───────────────────────────── Level HUD ─────────────────────────────

export const HUD_EAR = 104;

/** Levels catch up in 80 ms after each key press. */
function level(now: number, keys: number[], from: number, step: number): number {
  let v = from;
  keys.forEach((k, i) => {
    const target = from + step * (i + 1);
    const p = easeOutStrong(ramp(now, k + 0.06, k + 0.14));
    if (now >= k + 0.06) v = v + (target - v) * p;
  });
  return v;
}

export const LevelHUD: React.FC<ContentProps> = ({now}) => {
  const display = now >= T.hudDisplay;
  const v = display ? level(now, T.hudDisplayKeys, 0.5, 0.0625 * 2) : level(now, T.hudKeys, 0.44, 0.0625);
  // The label and glyph swap with a quick crossfade when the key changes from volume to brightness.
  const swap = ramp(now, T.hudDisplay - 0.06, T.hudDisplay + 0.1);
  const glyph = display ? <Sun size={14} /> : <SpeakerWaves size={14} waves={v < 0.34 ? 1 : v < 0.67 ? 2 : 3} />;
  return (
    <Ears
      ear={HUD_EAR}
      align="edges"
      left={
        <div style={{display: 'flex', alignItems: 'center', gap: 6, opacity: Math.abs(swap - 0.5) * 2}}>
          <div style={{width: 20, display: 'flex', justifyContent: 'center', color: C.primary}}>{glyph}</div>
          <span style={txt(F.compact, C.primary, {fontFamily: F.peekTitle.fontFamily, fontSize: 13})}>{display ? 'Display' : 'Sound'}</span>
        </div>
      }
      right={
        <div style={{width: 72, height: 5, borderRadius: 2.5, background: C.tertiary, overflow: 'hidden'}}>
          <div style={{width: 72 * v, height: 5, borderRadius: 2.5, background: C.primary}} />
        </div>
      }
    />
  );
};

// ───────────────────────────── AirPods ─────────────────────────────

export const AIRPODS_EAR = 138;

export const AirPodsPeek: React.FC<ContentProps> = ({now}) => {
  // The device hops up once, 220 ms after it appears.
  const h = now - (T.airpods + 0.32);
  const hop = h > 0 && h < 0.6 ? Math.sin((h / 0.6) * Math.PI) ** 1.4 * -3.2 : 0;
  return (
    <Ears
      ear={AIRPODS_EAR}
      align="edges"
      left={
        <div style={{display: 'flex', alignItems: 'center', gap: 6}}>
          <div style={{width: 24, display: 'flex', justifyContent: 'center', transform: `translateY(${hop}px)`}}><Earbuds size={17} /></div>
          <span style={txt(F.peekTitle, C.primary, {fontSize: 13})}>AirPods Pro</span>
        </div>
      }
      right={<span style={txt(F.compact, C.green)}>85% · Case 60%</span>}
    />
  );
};

// ───────────────────────────── Timer ─────────────────────────────

export const TIMER_EAR = 56;

export const TimerCompact: React.FC<ContentProps> = ({now}) => {
  const remaining = Math.ceil(5 * 60 - Math.max(0, now - T.timer - 0.4));
  return (
    <Ears
      ear={TIMER_EAR}
      left={<div style={{width: 18, height: 18, display: 'flex', alignItems: 'center', justifyContent: 'center'}}><TimerGlyph size={14} color={C.orange} /></div>}
      right={<span style={txt(F.compact, C.orange)}>{fmtTime(remaining)}</span>}
    />
  );
};

// ───────────────────────────── File tray ─────────────────────────────

export const TRAY_H = NOTCH.height + 126;

export const FileThumb: React.FC<{size?: number}> = ({size = 44}) => (
  <div style={{width: size * 0.78, height: size, position: 'relative', filter: 'drop-shadow(0 1px 2px rgba(0,0,0,0.4))'}}>
    <div
      style={{
        position: 'absolute',
        inset: 0,
        background: 'linear-gradient(180deg, #ffffff, #eceef2)',
        borderRadius: size * 0.06,
        clipPath: `polygon(0 0, 72% 0, 100% ${size * 0.22}px, 100% 100%, 0 100%)`,
      }}
    />
    <div style={{position: 'absolute', right: 0, top: 0, width: size * 0.22, height: size * 0.22, background: '#cfd3da', borderBottomLeftRadius: size * 0.04}} />
    {[0.36, 0.46, 0.56, 0.66].map((y, i) => (
      <div key={i} style={{position: 'absolute', left: '16%', width: i === 3 ? '42%' : '64%', top: `${y * 100}%`, height: size * 0.035, borderRadius: 1, background: '#c4c8d0'}} />
    ))}
    <div
      style={{
        position: 'absolute', left: '12%', bottom: '9%', padding: `${size * 0.02}px ${size * 0.06}px`, borderRadius: size * 0.04,
        background: 'rgb(232,72,64)', color: 'white', fontFamily: F.caption.fontFamily, fontWeight: 700, fontSize: size * 0.15, lineHeight: 1.1,
      }}
    >
      PDF
    </div>
  </div>
);

const PhotoThumb: React.FC = () => (
  <div style={{width: 44, height: 33, borderRadius: 6, overflow: 'hidden', position: 'relative', boxShadow: '0 1px 2px rgba(0,0,0,0.4)',
    background: 'linear-gradient(180deg, rgb(126,170,232) 0%, rgb(250,196,150) 62%, rgb(64,92,120) 63%, rgb(40,60,84) 100%)'}}>
    <div style={{position: 'absolute', left: 26, top: 9, width: 9, height: 9, borderRadius: 5, background: 'rgba(255,244,220,0.95)'}} />
  </div>
);
const TRAY_FILES = [
  {name: 'Invoice.pdf', thumb: <FileThumb size={44} />, isNew: false},
  {name: 'Beach.jpg', thumb: <PhotoThumb />, isNew: false},
  {name: 'Tickets.pdf', thumb: <FileThumb size={44} />, isNew: true},
];

export const TrayPanel: React.FC<ContentProps> = ({now}) => {
  const left = CENTER_X - 220;
  const over = now >= T.dropOver;
  const dropped = now >= T.drop;
  // Drop zone springs between its states (response 0.25, damping 0.8).
  const overP = springAt({response: 0.25, dampingRatio: 0.8}, now - T.dropOver);
  const zoneScale = 0.985 + 0.015 * overP;
  const zoneOut = ramp(now, T.drop + 0.05, T.drop + 0.17);
  const tileIn = easeOutStrong(ramp(now, T.drop + 0.2, T.drop + 0.42));
  const bounce = over ? Math.sin(Math.min(1, (now - T.dropOver) / 0.45) * Math.PI) * 2.5 : 0;
  return (
    <>
      <CameraBand onTray />
      {!dropped || zoneOut < 1 ? (
        <div
          style={{
            position: 'absolute', left: left + 20, top: NOTCH.height + 8, width: 400, height: 102, borderRadius: RADIUS.zone,
            background: `rgba(255,255,255,${0.05 + 0.05 * overP})`,
            border: over ? `1.5px solid rgba(255,255,255,${0.4 + 0.3 * overP})` : '1.5px dashed rgba(255,255,255,0.4)',
            boxSizing: 'border-box', transform: `scale(${zoneScale})`, opacity: 1 - zoneOut,
            display: 'flex', flexDirection: 'column', alignItems: 'center', justifyContent: 'center', gap: 9,
          }}
        >
          <div style={{transform: `translateY(${bounce}px)`}}>
            <TrayArrowDown size={20} color={over ? C.primary : C.secondary} />
          </div>
          <span style={txt(F.peekTitle, C.primary, {fontSize: 13})}>{over ? 'Release to keep' : 'Drop here to keep for later'}</span>
        </div>
      ) : null}
      {dropped && (
        <>
          {TRAY_FILES.map((f, i) => (
            <div key={f.name} style={{position: 'absolute', left: left + 20 + i * 68, top: NOTCH.height + 8, width: 64, height: 70, borderRadius: RADIUS.tile, display: 'flex', flexDirection: 'column', alignItems: 'center', paddingTop: 4, boxSizing: 'border-box', gap: 6,
              opacity: f.isNew ? (tileIn > 0 ? 1 : 0) : tileIn}}>
              <div style={{width: 44, height: 44, display: 'flex', justifyContent: 'center', alignItems: 'center'}}>{f.thumb}</div>
              <span style={txt(F.caption, C.secondary)}>{f.name}</span>
            </div>
          ))}
          <div style={{position: 'absolute', left: left + 20 + 3 * 68, top: NOTCH.height + 8, width: 64, height: 70, borderRadius: RADIUS.tile, border: '1px dashed rgba(255,255,255,0.22)', boxSizing: 'border-box', opacity: tileIn, display: 'flex', alignItems: 'center', justifyContent: 'center', color: C.tertiaryText, fontFamily: F.peekTitle.fontFamily, fontSize: 16, fontWeight: 500}}>
            +
          </div>
          <div style={{position: 'absolute', left: left + 20, top: NOTCH.height + 82, width: 400, height: 28, display: 'flex', alignItems: 'center', justifyContent: 'space-between', opacity: tileIn}}>
            <span style={txt(F.caption, C.tertiaryText)}>3 files · 6.1 MB</span>
            <div style={{display: 'flex', color: C.secondary}}>
              {[Share, Copy, Folder, Trash].map((G, i) => (
                <div key={i} style={{width: 28, height: 28, display: 'flex', alignItems: 'center', justifyContent: 'center'}}><G size={12} /></div>
              ))}
            </div>
          </div>
        </>
      )}
    </>
  );
};

/** Where the dropped file lands, in screen points (for the flying thumbnail). */
export const TRAY_TILE_CENTRE = {x: CENTER_X - 220 + 20 + 2 * 68 + 32, y: NOTCH.height + 8 + 4 + 22};

// ───────────────────────────── Calendar ─────────────────────────────

export const CAL_H = NOTCH.height + 148;

const EVENTS = [
  {title: 'Design review', time: '14:00 – 15:00', color: 'rgb(94,92,230)'},
  {title: 'Dinner with Sam', time: '19:30', color: 'rgb(255,158,10)'},
];

export const CalendarPanel: React.FC<ContentProps> = () => {
  const left = CENTER_X - 220;
  const red = C.red;
  // November 2026, Monday first: the 1st is a Sunday.
  const cells: (number | null)[] = [...Array(6).fill(null), ...Array.from({length: 30}, (_, i) => i + 1)];
  while (cells.length < 42) cells.push(null);
  const dots: Record<number, string> = {3: 'rgb(94,92,230)', 12: 'rgb(51,214,74)', 18: 'rgb(94,92,230)', 30: 'rgb(255,158,10)'};
  return (
    <>
      <CameraBand trayCount={3} />
      <div style={{position: 'absolute', left: left + 20, top: NOTCH.height + 6, width: 210, display: 'flex', flexDirection: 'column'}}>
        <span style={txt(F.caption, red, {fontWeight: 600, letterSpacing: 0.6})}>SUNDAY</span>
        <span style={txt(F.dayNumber, C.primary, {letterSpacing: -1, marginTop: -1, lineHeight: 1.0})}>29</span>
        <div style={{display: 'flex', flexDirection: 'column', gap: 6, marginTop: 6}}>
          {EVENTS.map((e) => (
            <div key={e.title} style={{display: 'flex', alignItems: 'center', gap: 8, height: 30}}>
              <div style={{width: 3, height: 30, borderRadius: 1.5, background: e.color}} />
              <div style={{display: 'flex', flexDirection: 'column', gap: 4}}>
                <span style={txt(F.peekTitle, C.primary, {fontSize: 13})}>{e.title}</span>
                <span style={txt(F.caption, C.secondary, {fontVariantNumeric: 'tabular-nums'})}>{e.time}</span>
              </div>
            </div>
          ))}
        </div>
      </div>
      <div style={{position: 'absolute', left: left + 420 - 154, top: NOTCH.height + 6, width: 154}}>
        <div style={txt(F.caption, red, {fontWeight: 600, letterSpacing: 0.6, paddingLeft: 4, marginBottom: 1, height: 13})}>NOVEMBER</div>
        <div style={{display: 'flex'}}>
          {['M', 'T', 'W', 'T', 'F', 'S', 'S'].map((s, i) => (
            <div key={i} style={{width: 22, height: 15, display: 'flex', alignItems: 'center', justifyContent: 'center', ...txt(F.grid, i >= 5 ? C.tertiaryText : C.secondary, {fontWeight: 500})}}>{s}</div>
          ))}
        </div>
        <div style={{display: 'flex', flexWrap: 'wrap', width: 154}}>
          {cells.map((d, i) => {
            const weekend = i % 7 >= 5;
            const today = d === 29;
            return (
              <div key={i} style={{width: 22, height: 16, position: 'relative', display: 'flex', alignItems: 'center', justifyContent: 'center'}}>
                {today && <div style={{position: 'absolute', width: 16, height: 16, borderRadius: 8, background: red}} />}
                {d && <span style={{...txt(F.grid, today ? C.primary : weekend ? C.secondary : C.primary), position: 'relative'}}>{d}</span>}
                {d && dots[d] && <div style={{position: 'absolute', bottom: -0.5, width: 3, height: 3, borderRadius: 1.5, background: dots[d]}} />}
              </div>
            );
          })}
        </div>
      </div>
    </>
  );
};

// ───────────────────────────── Claude Code ─────────────────────────────

export const CLAUDE_DONE_EAR = 112;
export const ClaudeDone: React.FC<ContentProps> = () => (
  <Ears
    ear={CLAUDE_DONE_EAR}
    align="edges"
    left={
      <div style={{display: 'flex', alignItems: 'center', gap: 6}}>
        <div style={{width: 20, display: 'flex', justifyContent: 'center'}}><CheckCircle size={15} color={C.green} /></div>
        <span style={txt(F.peekTitle, C.primary, {fontSize: 13})}>website</span>
      </div>
    }
    right={<span style={txt(F.compact, C.green)}>Done</span>}
  />
);

// ───────────────────────────── Builds (Gradle and Xcode) ─────────────────────────────

/** Builds' own tint (BuildProvider.tint, #BF5AF2). */
const BUILD_TINT = 'rgb(191,90,242)';
const fmtBuild = (s: number) => fmtTime(Math.max(0, Math.floor(s)));

export const BUILD_EAR = 56;

/** A running build: the hammer, and the time so far counting up. */
const buildCompact = (start: number, from: number): React.FC<ContentProps> => ({now}) => (
  <Ears
    ear={BUILD_EAR}
    left={<div style={{width: 18, height: 18, display: 'flex', alignItems: 'center', justifyContent: 'center'}}><Hammer size={14} color={BUILD_TINT} /></div>}
    right={<span style={txt(F.compact, BUILD_TINT)}>{fmtBuild(from + now - start)}</span>}
  />
);
export const GradleCompact = buildCompact(T.gradle, 22);
export const XcodeCompact = buildCompact(T.xcode, 39);

export const BUILD_DONE_EAR = 104;

/** A build that took long enough to look away from peeks when it ends: green, with how long it took. */
const buildDone = (project: string, took: string): React.FC<ContentProps> => () => (
  <Ears
    ear={BUILD_DONE_EAR}
    align="edges"
    left={
      <div style={{display: 'flex', alignItems: 'center', gap: 6}}>
        <div style={{width: 20, display: 'flex', justifyContent: 'center'}}><CheckCircle size={15} color={C.green} /></div>
        <span style={txt(F.peekTitle, C.primary, {fontSize: 13})}>{project}</span>
      </div>
    }
    right={<span style={txt(F.compact, C.green)}>{took}</span>}
  />
);
export const GradleDone = buildDone('Pulse', '0:24');
export const XcodeDone = buildDone('Orbit', '0:41');

// ───────────────────────────── Claude Code ─────────────────────────────

/** The session's minutes so far ("3m", then "4m"), as ClaudeSessions.elapsed shows them. */
const claudeMinutes = (now: number) => 3 + (now - T.claude > 1.6 ? 1 : 0);

export const ClaudeCompact: React.FC<ContentProps> = ({now}) => (
  <Ears
    ear={40}
    left={<div style={{width: 18, height: 18, display: 'flex', alignItems: 'center', justifyContent: 'center'}}><Sparkle size={14} color={C.claude} /></div>}
    right={<span style={txt(F.compact, C.claude)}>{claudeMinutes(now)}m</span>}
  />
);

/** Panel with one activity card (body 84) and page dots for Claude, music and the calendar. */
export const CLAUDE_PANEL_H = NOTCH.height + 84 + 24;

/** PrimaryCard: a 48 pt tile with the symbol, title over what it's doing, and the live value as the hero. */
export const ClaudePanel: React.FC<ContentProps> = ({now}) => {
  const left = CENTER_X - 220;
  const swap = ramp(now, T.claudeEdit - 0.1, T.claudeEdit + 0.12);
  const detail = now < T.claudeEdit ? 'Editing IslandView.swift' : 'Running a command';
  return (
    <>
      <CameraBand trayCount={3} />
      <div style={{position: 'absolute', left: left + 20, top: NOTCH.height + 18, width: 400, height: 48, display: 'flex', alignItems: 'center', gap: 12}}>
        <div style={{width: 48, height: 48, borderRadius: 12, background: C.card, display: 'flex', alignItems: 'center', justifyContent: 'center', flexShrink: 0}}>
          <Sparkle size={20} color={C.claude} />
        </div>
        <div style={{display: 'flex', flexDirection: 'column', gap: 5, flex: 1}}>
          <span style={txt(F.peekTitle)}>website</span>
          <span style={txt(F.body, C.secondary, {opacity: Math.abs(swap - 0.5) * 2})}>{detail}</span>
        </div>
        <span style={txt(F.hero, C.claude)}>{claudeMinutes(now)}m</span>
      </div>
      <PageDots selected={0} y={CLAUDE_PANEL_H - 14} activities={2} />
    </>
  );
};

export const CLAUDE_ASK_EAR = 126;
export const ClaudeAsk: React.FC<ContentProps> = () => (
  <Ears
    ear={CLAUDE_ASK_EAR}
    align="edges"
    left={
      <div style={{display: 'flex', alignItems: 'center', gap: 6}}>
        <div style={{width: 20, display: 'flex', justifyContent: 'center'}}><HandRaised size={15} color={C.orange} /></div>
        <span style={txt(F.peekTitle, C.primary, {fontSize: 13})}>website</span>
      </div>
    }
    right={<span style={txt(F.compact, C.orange)}>Needs you</span>}
  />
);
