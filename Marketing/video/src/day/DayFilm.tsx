import React from 'react';
import {AbsoluteFill, Audio, Img, staticFile, useCurrentFrame, useVideoConfig} from 'remotion';
import {Beat, dormant, ears, IslandStage, panel, shifted} from '../island/Island';
import {BandClock, CENTER_X} from '../island/parts';
import {
  AIRPODS_EAR, AirPodsPeek, BUILD_DONE_EAR, BUILD_EAR, CAL_H, CalendarPanel, CLAUDE_ASK_EAR, CLAUDE_DONE_EAR, CLAUDE_PANEL_H,
  ClaudeAsk, ClaudeCompact, ClaudeDone, ClaudePanel, GradleCompact, GradleDone, HUD_EAR, LevelHUD, MUSIC_PANEL_H, MusicCompact,
  MusicPanel, TIMER_EAR, TimerCompact, XcodeCompact, XcodeDone,
} from '../island/panels';
import {MOTION, FONT_ROUNDED, FONT_TEXT} from '../island/tokens';
import {easeInOutStrong, easeOutCubic, easeOutStrong, lerp, ramp} from '../island/spring';
import {T} from '../timeline';
import {loadFonts} from '../fonts';
import {CLOCK, D, HEADLINES} from './timeline';
import {nightness, Sky} from './Sky';

loadFonts();

export type DayProps = {layout: 'wide' | 'square'; /** Thumbnail mode: no headline or clock, and the sky held at this hour. */ thumbHour?: number};

// ── The island's day. Content made for the launch film is replayed at this film's times with `shifted`. ──
const BEATS: Beat[] = [
  {at: 0, spec: dormant, spring: MOTION.islandCollapse, kind: 'none'},
  {at: D.calendar, spec: panel(CAL_H), spring: MOTION.islandExpand, kind: 'panel', Content: CalendarPanel},
  {at: D.calendarEnd, spec: dormant, spring: MOTION.islandCollapse, kind: 'none'},
  {at: D.airpods, spec: ears(AIRPODS_EAR), spring: MOTION.islandPeek, kind: 'ears', Content: shifted(AirPodsPeek, D.airpods, T.airpods)},
  {at: D.airpodsEnd, spec: dormant, spring: MOTION.islandCollapse, kind: 'none'},
  {at: D.music, spec: ears(40), spring: MOTION.islandPeek, kind: 'ears', Content: MusicCompact},
  {at: D.player, spec: panel(MUSIC_PANEL_H), spring: MOTION.islandExpand, kind: 'panel', Content: shifted(MusicPanel, D.queue, T.queueOpen)},
  {at: D.playerClose, spec: ears(40), spring: MOTION.islandCollapse, kind: 'ears', Content: MusicCompact},
  {at: D.gradle, spec: ears(BUILD_EAR), spring: MOTION.islandPeek, kind: 'ears', Content: shifted(GradleCompact, D.gradle, T.gradle)},
  {at: D.gradleDone, spec: ears(BUILD_DONE_EAR), spring: MOTION.islandPeek, kind: 'ears', Content: GradleDone},
  {at: D.xcode, spec: ears(BUILD_EAR), spring: MOTION.islandPeek, kind: 'ears', Content: shifted(XcodeCompact, D.xcode, T.xcode)},
  {at: D.xcodeDone, spec: ears(BUILD_DONE_EAR), spring: MOTION.islandPeek, kind: 'ears', Content: XcodeDone},
  {at: D.buildsEnd, spec: ears(40), spring: MOTION.islandCollapse, kind: 'ears', Content: MusicCompact},
  {at: D.claude, spec: ears(40), spring: MOTION.islandPeek, kind: 'ears', Content: shifted(ClaudeCompact, D.claudeOpen, T.claudeOpen)},
  {at: D.claudeOpen, spec: panel(CLAUDE_PANEL_H), spring: MOTION.islandExpand, kind: 'panel', Content: shifted(ClaudePanel, D.claudeOpen, T.claudeOpen)},
  {at: D.claudeClose, spec: ears(40), spring: MOTION.islandCollapse, kind: 'ears', Content: shifted(ClaudeCompact, D.claudeOpen, T.claudeOpen)},
  {at: D.claudeAsk, spec: ears(CLAUDE_ASK_EAR), spring: MOTION.islandPeek, kind: 'ears', Content: ClaudeAsk},
  {at: D.claudeDone, spec: ears(CLAUDE_DONE_EAR), spring: MOTION.islandPeek, kind: 'ears', Content: ClaudeDone},
  {at: D.claudeEnd, spec: ears(40), spring: MOTION.islandCollapse, kind: 'ears', Content: MusicCompact},
  {at: D.timer, spec: ears(TIMER_EAR), spring: MOTION.islandPeek, kind: 'ears', Content: shifted(TimerCompact, D.timer, T.timer)},
  {at: D.timerEnd, spec: ears(40), spring: MOTION.islandCollapse, kind: 'ears', Content: MusicCompact},
  {at: D.hud, spec: ears(HUD_EAR), spring: MOTION.islandPeek, kind: 'ears', Content: shifted(LevelHUD, D.hud, T.hud)},
  // Bedtime: the music stops and the island goes back to being a notch.
  {at: D.hudEnd, spec: dormant, spring: MOTION.islandCollapse, kind: 'none'},
];
const BUBBLES: [number, number][] = [
  [D.gradle, D.buildsEnd],
  [D.claude, D.claudeOpen],
  [D.claudeClose, D.claudeEnd],
  [D.timer, D.timerEnd],
];
/** The panels open as if hovered: a small swell just before each opens. */
const LIFTS: [number, number][] = [[D.calendar - 0.18, D.calendar], [D.player - 0.18, D.player], [D.claudeOpen - 0.18, D.claudeOpen]];

// ── Clock ──
function minutesAt(now: number): {min: number; label: string; rolling: number; labelChange: number} {
  let min = CLOCK[0].to, label = CLOCK[0].label, rolling = 0, labelChange = -10;
  for (let i = 1; i < CLOCK.length; i++) {
    const k = CLOCK[i];
    if (now < k.roll[0]) break;
    const p = easeInOutStrong(ramp(now, k.roll[0], k.roll[1]));
    rolling = Math.max(rolling, Math.sin(p * Math.PI));
    min = lerp(CLOCK[i - 1].to, k.to, p);
    if (now >= (k.roll[0] + k.roll[1]) / 2) { label = k.label; labelChange = (k.roll[0] + k.roll[1]) / 2; }
  }
  return {min, label, rolling, labelChange};
}
const hhmm = (m: number) => {
  const t = Math.floor(m);
  return `${String(Math.floor(t / 60) % 24).padStart(2, '0')}:${String(t % 60).padStart(2, '0')}`;
};

const ClockLine: React.FC<{now: number; wide: boolean; y: number}> = ({now, wide, y}) => {
  const {min, label, rolling, labelChange} = minutesAt(now);
  const inP = easeOutStrong(ramp(now, 0.3, 1.0));
  const outP = easeOutCubic(ramp(now, D.endCard - 0.3, D.endCard + 0.3));
  const lab = easeOutStrong(ramp(now, labelChange, labelChange + 0.35));
  return (
    <div style={{position: 'absolute', left: 0, right: 0, top: y, display: 'flex', justifyContent: 'center', alignItems: 'baseline', gap: 14,
      opacity: inP * (1 - outP), transform: `scale(${1 + 0.06 * rolling})`}}>
      <span style={{fontFamily: FONT_ROUNDED, fontWeight: 600, fontSize: wide ? 34 : 32, fontVariantNumeric: 'tabular-nums', color: 'rgba(255,255,255,0.92)', letterSpacing: '0.01em'}}>
        {hhmm(min)}
      </span>
      <span style={{fontFamily: FONT_TEXT, fontWeight: 500, fontSize: wide ? 24 : 23, color: 'rgba(255,255,255,0.55)', opacity: lab, transform: `translateY(${(1 - lab) * 6}px)`, display: 'inline-block'}}>
        {label}
      </span>
    </div>
  );
};

const Headline: React.FC<{now: number; wide: boolean; y: number}> = ({now, wide, y}) => {
  const c = HEADLINES.find((x) => now >= x.from && now <= x.to + 0.3);
  if (!c) return null;
  const inP = easeOutStrong(ramp(now, c.from, c.from + 0.55));
  const outP = easeOutCubic(ramp(now, c.to, c.to + 0.25));
  return (
    <div style={{position: 'absolute', left: wide ? 120 : 70, right: wide ? 120 : 70, top: y, textAlign: 'center',
      fontFamily: FONT_TEXT, fontWeight: 650, fontSize: wide ? 64 : 54, lineHeight: 1.12, letterSpacing: '-0.02em', color: 'white',
      opacity: inP * (1 - outP), transform: `translateY(${(1 - inP) * 18}px)`, filter: `blur(${(1 - inP) * 8}px)`}}>
      {c.text}
    </div>
  );
};

const Title: React.FC<{now: number; wide: boolean}> = ({now, wide}) => {
  const words = ['A', 'day', 'with', 'Zenith'];
  const outP = easeInOutStrong(ramp(now, D.titleOut, D.titleOut + 0.45));
  if (outP >= 1) return null;
  return (
    <AbsoluteFill style={{alignItems: 'center', justifyContent: 'center', paddingBottom: wide ? 120 : 160}}>
      <div style={{display: 'flex', gap: wide ? 26 : 20, fontFamily: FONT_TEXT, fontWeight: 650, fontSize: wide ? 120 : 104, letterSpacing: '-0.03em', color: 'white',
        opacity: 1 - outP, transform: `translateY(${-outP * 30}px) scale(${1 - 0.04 * outP})`, filter: `blur(${outP * 10}px)`}}>
        {words.map((w, i) => {
          const p = easeOutStrong(ramp(now, D.titleIn + i * 0.12, D.titleIn + i * 0.12 + 0.7));
          return (
            <span key={w} style={{opacity: p, transform: `translateY(${(1 - p) * 24}px)`, filter: `blur(${(1 - p) * 10}px)`, display: 'inline-block',
              color: w === 'Zenith' ? undefined : 'rgba(255,255,255,0.88)'}}>
              {w}
            </span>
          );
        })}
      </div>
    </AbsoluteFill>
  );
};

const EndCard: React.FC<{now: number; wide: boolean}> = ({now, wide}) => {
  const t0 = D.endCard + 0.2;
  if (now < t0) return null;
  const step = (i: number) => easeOutStrong(ramp(now, t0 + [0, 0.14, 0.26, 0.36][i], t0 + [0, 0.14, 0.26, 0.36][i] + 0.7));
  const item = (i: number, dy: number): React.CSSProperties => ({opacity: step(i), transform: `translateY(${(1 - step(i)) * dy}px)`});
  const icon = wide ? 180 : 176;
  return (
    <AbsoluteFill style={{alignItems: 'center', justifyContent: 'center', flexDirection: 'column', paddingTop: wide ? 0 : 0, paddingBottom: wide ? 60 : 150}}>
      <div style={{...item(0, 18), transform: `translateY(${(1 - step(0)) * 18}px) scale(${0.94 + 0.06 * step(0)})`}}>
        <Img src={staticFile('zenith-icon.png')} style={{width: icon, height: icon, display: 'block', filter: 'drop-shadow(0 24px 60px rgba(255,110,90,0.3))'}} />
      </div>
      <div style={{...item(1, 14), marginTop: 26, fontFamily: FONT_TEXT, fontWeight: 650, fontSize: wide ? 84 : 80, letterSpacing: '-0.02em', color: 'white', lineHeight: 1}}>Zenith</div>
      <div style={{...item(2, 12), marginTop: 18, fontFamily: FONT_TEXT, fontWeight: 500, fontSize: wide ? 34 : 32, letterSpacing: '-0.01em', color: 'rgba(255,255,255,0.75)'}}>A Dynamic Island for your Mac. Free.</div>
      <div style={{...item(3, 10), marginTop: 28, fontFamily: FONT_ROUNDED, fontWeight: 600, fontSize: wide ? 26 : 25, color: 'rgba(255,255,255,0.6)'}}>
        Download at github.com/Redfox-OSS/Zenith
      </div>
    </AbsoluteFill>
  );
};

export const DayFilm: React.FC<DayProps> = ({layout, thumbHour}) => {
  const frame = useCurrentFrame();
  const {fps, width, height} = useVideoConfig();
  const now = frame / fps;
  const wide = layout === 'wide';

  // Layout: the island hangs from the top edge at scale S; headlines sit on the dark horizon.
  const S = wide ? 2.15 : 1.75;
  const BEZEL = wide ? 12 : 10;
  const horizon = wide ? 712 : 690;

  const {min} = minutesAt(now);
  const hour = thumbHour ?? min / 60;
  const fadeIn = easeOutCubic(ramp(now, 0, 0.9));
  // At the end card the island slips away and the stage dims to let the icon glow.
  const endDim = easeInOutStrong(ramp(now, D.endCard, D.endCard + 0.9));

  return (
    <AbsoluteFill style={{background: '#000', overflow: 'hidden'}}>
      {/* Original soundtrack for this cut: scripts/compose-music.mjs day. */}
      {thumbHour === undefined && <Audio src={staticFile('music-day.m4a')} />}
      <AbsoluteFill style={{opacity: fadeIn}}>
        <Sky hour={hour} now={now} width={width} height={height} horizon={horizon} />
      </AbsoluteFill>
      <AbsoluteFill style={{opacity: endDim * 0.55, background: 'radial-gradient(60% 55% at 50% 52%, rgba(0,0,0,0.2), rgba(0,0,0,0.85))'}} />
      {/* The end card's own warm light. */}
      <AbsoluteFill style={{opacity: endDim, background: 'radial-gradient(600px 600px at 50% 40%, rgba(255,120,90,0.16), rgba(214,70,140,0.06) 55%, rgba(0,0,0,0) 100%)'}} />

      {/* The top of the display: a thin bezel with the screen's rounded corners, and the island hanging from it. */}
      <div style={{position: 'absolute', left: 0, right: 0, top: 0, height: BEZEL, background: '#000'}} />
      {[0, 1].map((side) => (
        <svg key={side} width={40} height={40} style={{position: 'absolute', top: BEZEL, [side ? 'right' : 'left']: 0, transform: side ? 'scaleX(-1)' : undefined}}>
          <path d="M0 0H40A40 40 0 0 0 0 40Z" fill="#000" />
        </svg>
      ))}
      <BandClock.Provider value={thumbHour === undefined ? hhmm(min) : hhmm(thumbHour * 60)}>
        <div style={{position: 'absolute', left: width / 2 / S - CENTER_X, top: BEZEL / S, width: 1512, height: 320, zoom: S,
          transform: `translateY(${-endDim * 2}px)`}}>
          <IslandStage now={now} beats={BEATS} bubbles={BUBBLES} lifts={LIFTS} />
        </div>
      </BandClock.Provider>

      {thumbHour === undefined && (
        <>
          <Title now={now} wide={wide} />
          <ClockLine now={now} wide={wide} y={horizon + (wide ? 78 : 72)} />
          <Headline now={now} wide={wide} y={horizon + (wide ? 140 : 132)} />
        </>
      )}
      <EndCard now={now} wide={wide} />
      {/* A touch of vignette keeps the eye in the middle. */}
      <AbsoluteFill style={{pointerEvents: 'none', background: `radial-gradient(120% 90% at 50% 40%, rgba(0,0,0,0) 60%, rgba(0,0,0,${0.25 + 0.15 * nightness(hour)}) 100%)`}} />
    </AbsoluteFill>
  );
};
