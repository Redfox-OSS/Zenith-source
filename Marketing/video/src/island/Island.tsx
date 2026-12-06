import React from 'react';
import {islandPath, lerpSpec, ShapeSpec} from './islandPath';
import {LAYOUT, MOTION, NOTCH, SpringToken} from './tokens';
import {ART_TINT, CENTER_X, SCREEN_W} from './parts';
import {MusicNote} from './icons';
import {easeOutCubic, easeOutStrong, ramp, springAt} from './spring';
import {
  AIRPODS_EAR, AirPodsPeek, BUILD_DONE_EAR, BUILD_EAR, CAL_H, CalendarPanel, CLAUDE_ASK_EAR, CLAUDE_DONE_EAR, CLAUDE_PANEL_H,
  ClaudeAsk, ClaudeCompact, ClaudeDone, ClaudePanel, ContentProps, GradleCompact, GradleDone, HUD_EAR, LevelHUD, MUSIC_PANEL_H,
  MusicCompact, MusicPanel, TIMER_EAR, TimerCompact, TRAY_H, TrayPanel, XcodeCompact, XcodeDone,
} from './panels';
import {T} from '../timeline';

// ── Shapes, straight from IslandLayout.spec(for:) ──
export const dormant: ShapeSpec = {bodyWidth: NOTCH.width, height: NOTCH.height, cornerRadius: LAYOUT.dormantCornerRadius, shoulderRadius: 0};
export const ears = (ear: number): ShapeSpec => ({
  bodyWidth: NOTCH.width + 2 * ear, height: NOTCH.height, cornerRadius: LAYOUT.compactCornerRadius, shoulderRadius: LAYOUT.shoulderRadius,
});
export const panel = (h: number): ShapeSpec => ({
  bodyWidth: LAYOUT.panelWidth, height: h, cornerRadius: Math.min(LAYOUT.expandedCornerRadius, (h - NOTCH.height) / 2 + 6), shoulderRadius: LAYOUT.shoulderRadius,
});

type Kind = 'none' | 'ears' | 'panel';
export type Beat = {at: number; spec: ShapeSpec; spring: SpringToken; kind: Kind; Content?: React.FC<ContentProps>};

/** The island's whole performance, in order. Springs follow MotionTokens.spring(from:to:). */
const BEATS: Beat[] = [
  {at: 0, spec: dormant, spring: MOTION.islandCollapse, kind: 'none'},
  {at: T.music, spec: ears(40), spring: MOTION.islandPeek, kind: 'ears', Content: MusicCompact},
  {at: T.playerOpen, spec: panel(MUSIC_PANEL_H), spring: MOTION.islandExpand, kind: 'panel', Content: MusicPanel},
  {at: T.playerClose, spec: ears(40), spring: MOTION.islandCollapse, kind: 'ears', Content: MusicCompact},
  {at: T.hud, spec: ears(HUD_EAR), spring: MOTION.islandPeek, kind: 'ears', Content: LevelHUD},
  {at: T.airpods, spec: ears(AIRPODS_EAR), spring: MOTION.islandPeek, kind: 'ears', Content: AirPodsPeek},
  {at: T.airpodsEnd, spec: ears(40), spring: MOTION.islandCollapse, kind: 'ears', Content: MusicCompact},
  {at: T.timer, spec: ears(TIMER_EAR), spring: MOTION.islandPeek, kind: 'ears', Content: TimerCompact},
  {at: T.dropZoneOpen, spec: panel(TRAY_H), spring: MOTION.islandExpand, kind: 'panel', Content: TrayPanel},
  {at: T.calendar, spec: panel(CAL_H), spring: MOTION.islandExpand, kind: 'panel', Content: CalendarPanel},
  {at: T.calendarEnd, spec: ears(40), spring: MOTION.islandCollapse, kind: 'ears', Content: MusicCompact},
  {at: T.gradle, spec: ears(BUILD_EAR), spring: MOTION.islandPeek, kind: 'ears', Content: GradleCompact},
  {at: T.gradleDone, spec: ears(BUILD_DONE_EAR), spring: MOTION.islandPeek, kind: 'ears', Content: GradleDone},
  {at: T.xcode, spec: ears(BUILD_EAR), spring: MOTION.islandPeek, kind: 'ears', Content: XcodeCompact},
  {at: T.xcodeDone, spec: ears(BUILD_DONE_EAR), spring: MOTION.islandPeek, kind: 'ears', Content: XcodeDone},
  {at: T.buildsEnd, spec: ears(40), spring: MOTION.islandCollapse, kind: 'ears', Content: MusicCompact},
  {at: T.claude, spec: ears(40), spring: MOTION.islandPeek, kind: 'ears', Content: ClaudeCompact},
  {at: T.claudeOpen, spec: panel(CLAUDE_PANEL_H), spring: MOTION.islandExpand, kind: 'panel', Content: ClaudePanel},
  {at: T.claudeClose, spec: ears(40), spring: MOTION.islandCollapse, kind: 'ears', Content: ClaudeCompact},
  {at: T.claudeAsk, spec: ears(CLAUDE_ASK_EAR), spring: MOTION.islandPeek, kind: 'ears', Content: ClaudeAsk},
  {at: T.claudeDone, spec: ears(CLAUDE_DONE_EAR), spring: MOTION.islandPeek, kind: 'ears', Content: ClaudeDone},
  {at: T.claudeEnd, spec: ears(40), spring: MOTION.islandCollapse, kind: 'ears', Content: MusicCompact},
];

/** Shape at time t. Each beat springs from wherever the previous one had got to (interruptible). */
function shapeAt(t: number, beats: Beat[]): ShapeSpec {
  let from = dormant;
  let current = dormant;
  for (let i = 0; i < beats.length; i++) {
    const b = beats[i];
    if (b.at > t) break;
    const next = beats[i + 1];
    const evalAt = next && next.at <= t ? next.at : t;
    current = lerpSpec(from, b.spec, springAt(b.spring, evalAt - b.at));
    from = current;
  }
  return current;
}

const EXIT = 0.12;

/** While a timer or Claude Code takes the ears, the music carries on as a side bubble (design.md › Ears). */
const BUBBLE_SPANS: [number, number][] = [
  [T.timer, T.dropZoneOpen],
  [T.gradle, T.buildsEnd],
  [T.claude, T.claudeOpen],
  [T.claudeClose, T.claudeEnd],
];
const MusicBubble: React.FC<{now: number; spec: ShapeSpec; spans: [number, number][]}> = ({now, spec, spans}) => {
  const span = spans.find(([a, b]) => now >= a + 0.12 && now < b + 0.2);
  if (!span) return null;
  const [a, b] = span;
  const inP = springAt(MOTION.islandPeek, now - a - 0.12);
  const outP = easeOutCubic(ramp(now, b - 0.02, b + 0.14));
  const scale = (0.6 + 0.4 * inP) * (1 - 0.3 * outP);
  const opacity = Math.min(1, easeOutCubic(ramp(now, a + 0.12, a + 0.3))) * (1 - outP);
  const dia = NOTCH.height - 6;
  // It rides just right of the island, following its edge as the ears resize.
  const x = CENTER_X + spec.bodyWidth / 2 + LAYOUT.shoulderRadius + LAYOUT.bubbleGap;
  return (
    <div style={{position: 'absolute', left: x, top: (NOTCH.height - dia) / 2, width: dia, height: dia, borderRadius: dia / 2, background: '#000',
      boxShadow: 'inset 0 0 0 1px rgba(255,255,255,0.12)', display: 'flex', alignItems: 'center', justifyContent: 'center', transform: `scale(${scale})`, opacity}}>
      <MusicNote size={12} color={ART_TINT} />
    </div>
  );
};

export const Island: React.FC<{now: number}> = ({now}) => (
  <IslandStage
    now={now}
    beats={BEATS}
    bubbles={BUBBLE_SPANS}
    lifts={[[T.hoverLift, T.playerOpen], [T.claudeOpen - 0.18, T.claudeOpen]]}
  />
);

/** Content that was timed for one moment, played back at another (shifts `now` by `to - from`). */
export const shifted = (C: React.FC<ContentProps>, from: number, to: number): React.FC<ContentProps> =>
  ({now}) => <C now={now - from + to} />;

/**
 * The island performing a list of beats. `bubbles` are the spans when the music rides beside it;
 * `lifts` are [pointer arrives, panel opens] pairs that swell it about the top centre.
 */
export const IslandStage: React.FC<{now: number; beats: Beat[]; bubbles: [number, number][]; lifts: [number, number][]}> = ({now, beats, bubbles, lifts}) => {
  const spec = shapeAt(now, beats);
  const d = islandPath(spec, CENTER_X);

  const lift = lifts.reduce((a, [on, off]) => a + springAt(MOTION.hoverLift, now - on) - springAt(MOTION.hoverRest, now - off), 0);
  const scale = 1 + 0.075 * lift;

  const layers: React.ReactNode[] = [];
  beats.forEach((b, i) => {
    if (!b.Content) return;
    const next = beats[i + 1];
    const end = next ? next.at : Infinity;
    // Content leaves a little early when the shape is about to shrink, so the edge never clips it.
    const exitAt = next && next.spec.height < b.spec.height ? end - 0.06 : end;
    if (now < b.at || now > exitAt + EXIT) return;
    // Same content continuing into the next beat (e.g. music ears after a HUD) gets a fresh entrance there.
    const prevHasContent = i > 0 && beats[i - 1].Content;
    const delay = b.kind === 'panel' ? 0.1 : prevHasContent ? 0.1 : 0.04;
    const tIn = now - b.at - delay;
    if (tIn < 0) return;
    let opacity: number;
    let transform: string;
    let filter = 'none';
    if (b.kind === 'panel') {
      const h = b.spec.height;
      const s = springAt(MOTION.contentEnter, tIn);
      opacity = easeOutCubic(ramp(tIn, 0, 0.2));
      transform = `translateY(${(-h / 3) * (1 - s)}px) scale(${0.8 + 0.2 * s})`;
      filter = `blur(${6 * (1 - easeOutCubic(ramp(tIn, 0, 0.2)))}px)`;
    } else {
      const p = easeOutStrong(ramp(tIn, 0, 0.22));
      opacity = p;
      transform = `scale(${0.96 + 0.04 * p})`;
    }
    if (now > exitAt) opacity *= 1 - easeOutCubic(ramp(now, exitAt, exitAt + EXIT));
    if (opacity <= 0.001) return;
    const C = b.Content;
    layers.push(
      <div key={i} style={{position: 'absolute', inset: 0, opacity, transform, filter, transformOrigin: `${CENTER_X}px 0px`}}>
        <C now={now} />
      </div>,
    );
  });

  return (
    <div style={{position: 'absolute', left: 0, top: 0, width: SCREEN_W, height: 300, transform: `scale(${scale})`, transformOrigin: `${CENTER_X}px 0px`}}>
      <svg width={SCREEN_W} height={300} style={{position: 'absolute', left: 0, top: 0, overflow: 'visible'}}>
        <path d={d} fill="#000" />
        {/* The camera lens, faintly visible in the housing. */}
        <circle cx={CENTER_X} cy={NOTCH.height / 2 - 4} r={3.4} fill="rgb(14,16,24)" />
        <circle cx={CENTER_X - 0.9} cy={NOTCH.height / 2 - 4.9} r={0.9} fill="rgba(110,130,190,0.35)" />
      </svg>
      <div style={{position: 'absolute', inset: 0, clipPath: `path('${d}')`}}>{layers}</div>
      <MusicBubble now={now} spec={spec} spans={bubbles} />
    </div>
  );
};
