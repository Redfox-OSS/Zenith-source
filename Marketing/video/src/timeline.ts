// Every time in the film, in seconds. Scenes read from here so the edit lives in one place.

export const FPS = 60;
export const DURATION = 56;

export const T = {
  laptopIn: [0.1, 1.4],
  lidOpen: [0.8, 3.4],
  orbit: [0.0, 4.6],
  screenWake: [2.5, 3.7],
  zoomIn: [4.1, 6.9],

  music: 7.1,
  pointerToIsland: [8.9, 9.45],
  hoverLift: 9.5,
  playerOpen: 9.68,
  /** The pointer slides to the Up next glyph and clicks it. */
  pointerToQueue: [12.6, 13.1],
  queueOpen: 13.25,
  pointerAway: [15.55, 16.2],
  playerClose: 15.75,

  hud: 16.35,
  hudKeys: [16.35, 16.63, 16.91, 17.19],
  hudDisplay: 17.8,
  hudDisplayKeys: [17.8, 18.08, 18.36],

  airpods: 19.1,
  airpodsEnd: 21.6,

  timer: 22.0,
  timerEnd: 25.1,

  dragStart: 24.95,
  dropZoneOpen: 25.65,
  dropOver: 26.25,
  drop: 26.75,

  calendar: 29.05,
  calendarEnd: 32.45,

  gradle: 32.75,
  gradleDone: 34.75,
  xcode: 36.15,
  xcodeDone: 37.95,
  buildsEnd: 39.45,

  claude: 39.75,
  pointerToClaude: [40.25, 40.75],
  claudeOpen: 40.9,
  claudeEdit: 42.0,
  pointerAwayClaude: [42.8, 43.4],
  claudeClose: 42.95,
  claudeAsk: 43.45,
  claudeDone: 45.15,
  claudeEnd: 46.75,

  pullBack: [47.1, 49.9],
  endCard: [49.4, 56],
};

/** Captions: short, plain, British English. */
export const CAPTIONS: {from: number; to: number; text: string}[] = [
  {from: 4.6, to: 6.8, text: 'Your notch, brought to life.'},
  {from: 7.25, to: 9.55, text: 'Now Playing sits beside the camera.'},
  {from: 9.8, to: 12.5, text: 'Hover for the player, with lyrics word by word.'},
  {from: 12.7, to: 15.6, text: 'Up next, straight from your Spotify queue.'},
  {from: 16.45, to: 18.95, text: 'Volume and brightness, kept small.'},
  {from: 19.25, to: 21.9, text: 'AirPods show their battery as they connect.'},
  {from: 22.15, to: 25.0, text: 'Timers count down in the notch.'},
  {from: 25.15, to: 28.8, text: 'Drop a file on the notch to keep it.'},
  {from: 29.2, to: 32.4, text: 'Your next event, one glance away.'},
  {from: 32.85, to: 36.0, text: 'Android Studio builds, timed as they run.'},
  {from: 36.25, to: 39.35, text: 'Xcode builds too, with no setup.'},
  {from: 39.85, to: 43.3, text: 'Claude Code sessions, live in the notch.'},
  {from: 43.55, to: 46.65, text: 'Know when Claude needs you, and when it’s done.'},
];

/**
 * Close-up framing: compact shapes get a tighter shot than open panels. Each entry is when the
 * island starts becoming that kind of shape.
 */
export const FRAMING: {at: number; panel: boolean}[] = [
  {at: 0, panel: false},
  {at: T.playerOpen, panel: true},
  {at: T.playerClose, panel: false},
  {at: T.dropZoneOpen, panel: true},
  {at: T.calendarEnd, panel: false},
  {at: T.claudeOpen, panel: true},
  {at: T.claudeClose, panel: false},
];
