// "A day with Zenith": every time in the film, in seconds. The soundtrack is 96 BPM with its first
// downbeat at 2.6 s, so each chapter starts on a bar line (2.5 s a bar): 2.6, 7.6, 12.6, 17.6, 22.6, 25.1, 27.6.

export const DAY_FPS = 60;
export const DAY_DURATION = 34.5;

export const D = {
  titleIn: 0.35,
  titleOut: 1.95,

  calendar: 2.75,
  calendarEnd: 4.95,
  airpods: 5.2,
  airpodsEnd: 7.0,

  music: 7.75,
  player: 8.2,
  queue: 10.6,
  playerClose: 12.2,

  gradle: 12.75,
  gradleDone: 13.95,
  xcode: 15.15,
  xcodeDone: 16.2,
  buildsEnd: 17.3,

  claude: 17.75,
  claudeOpen: 18.2,
  claudeClose: 19.7,
  claudeAsk: 19.95,
  claudeDone: 21.25,
  claudeEnd: 22.3,

  timer: 22.75,
  timerEnd: 24.8,

  hud: 25.25,
  hudEnd: 27.3,

  endCard: 28.0,
};

/**
 * The clock through the day, in minutes after midnight. It holds during a chapter and races
 * forward between them (the time-lapse), and the sky follows it.
 */
export const CLOCK: {roll: [number, number]; to: number; label: string}[] = [
  {roll: [0, 0], to: 7 * 60 + 52, label: 'Dawn'},
  {roll: [1.95, 2.6], to: 8 * 60 + 30, label: 'Morning'},
  {roll: [7.05, 7.6], to: 10 * 60 + 15, label: 'Late morning'},
  {roll: [12.15, 12.6], to: 13 * 60 + 40, label: 'Afternoon'},
  {roll: [17.15, 17.6], to: 15 * 60 + 20, label: 'Afternoon'},
  {roll: [22.15, 22.6], to: 18 * 60 + 30, label: 'Evening'},
  {roll: [24.75, 25.1], to: 21 * 60 + 45, label: 'Night'},
  {roll: [27.3, 27.9], to: 23 * 60 + 10, label: 'Night'},
];

/** Headlines: short, plain, British English. */
export const HEADLINES: {from: number; to: number; text: string}[] = [
  {from: 2.85, to: 4.95, text: 'Your day, one glance away.'},
  {from: 5.25, to: 7.0, text: 'AirPods show their battery as they connect.'},
  {from: 7.85, to: 10.45, text: 'The player, with lyrics word by word.'},
  {from: 10.65, to: 12.15, text: 'Up next, from your Spotify queue.'},
  {from: 12.8, to: 15.0, text: 'Android Studio builds, timed as they run.'},
  {from: 15.2, to: 17.2, text: 'Xcode builds too, with no setup.'},
  {from: 17.8, to: 19.75, text: 'Claude Code, live in the notch.'},
  {from: 19.95, to: 22.25, text: 'Know when Claude needs you, and when it’s done.'},
  {from: 22.8, to: 24.7, text: 'Timers count down beside the camera.'},
  {from: 25.3, to: 27.3, text: 'Volume and brightness, kept small.'},
];
