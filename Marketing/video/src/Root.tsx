import React from 'react';
import {Composition} from 'remotion';
import {Film} from './Film';
import {DURATION, FPS} from './timeline';
import {DayFilm} from './day/DayFilm';
import {ThumbDay, ThumbLaunch} from './Thumbnails';
import {DAY_DURATION, DAY_FPS} from './day/timeline';

export const Root: React.FC = () => (
  <>
    <Composition id="Zenith" component={Film} durationInFrames={DURATION * FPS} fps={FPS} width={1920} height={1080} defaultProps={{layout: 'wide' as const}} />
    <Composition id="ZenithSquare" component={Film} durationInFrames={DURATION * FPS} fps={FPS} width={1080} height={1080} defaultProps={{layout: 'square' as const}} />
    <Composition id="ZenithDay" component={DayFilm} durationInFrames={Math.round(DAY_DURATION * DAY_FPS)} fps={DAY_FPS} width={1920} height={1080} defaultProps={{layout: 'wide' as const}} />
    <Composition id="ZenithDaySquare" component={DayFilm} durationInFrames={Math.round(DAY_DURATION * DAY_FPS)} fps={DAY_FPS} width={1080} height={1080} defaultProps={{layout: 'square' as const}} />
    <Composition id="ThumbLaunch" component={ThumbLaunch} durationInFrames={1} fps={60} width={1920} height={1080} />
    <Composition id="ThumbDay" component={ThumbDay} durationInFrames={1} fps={60} width={1920} height={1080} />
  </>
);
