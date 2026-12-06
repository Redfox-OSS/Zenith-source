import React from 'react';
import {AbsoluteFill, Img, Sequence, staticFile} from 'remotion';
import {Film} from './Film';
import {DayFilm} from './day/DayFilm';
import {FONT_TEXT} from './island/tokens';
import {loadFonts} from './fonts';

loadFonts();

// YouTube thumbnails: 1920 × 1080 compositions, exported at 1280 × 720 (npm run thumbs).
// Each holds one frame of its film with the captions off and a short, large title over it.
// The bottom-right corner stays clear because YouTube puts the video length there.

const Title: React.FC<{text: React.ReactNode; bottom: number; icon?: boolean}> = ({text, bottom, icon}) => (
  <div style={{position: 'absolute', left: 0, right: 0, bottom, display: 'flex', justifyContent: 'center', alignItems: 'center', gap: 34}}>
    {icon && <Img src={staticFile('zenith-icon.png')} style={{width: 132, height: 132, filter: 'drop-shadow(0 16px 40px rgba(0,0,0,0.5))'}} />}
    <div style={{fontFamily: FONT_TEXT, fontWeight: 700, fontSize: 150, lineHeight: 1, letterSpacing: '-0.04em', color: 'white', textShadow: '0 6px 40px rgba(0,0,0,0.45)'}}>
      {text}
    </div>
  </div>
);

/** The launch film: the open player with lyrics, raised so the island meets the top edge. */
export const ThumbLaunch: React.FC = () => (
  <AbsoluteFill style={{background: '#000', overflow: 'hidden'}}>
    <AbsoluteFill style={{transform: 'translateY(-100px) scale(1.12)', transformOrigin: '50% 0%'}}>
      <Sequence from={-Math.round(11.6 * 60)}>
        <Film layout="wide" bare />
      </Sequence>
    </AbsoluteFill>
    <AbsoluteFill style={{background: 'linear-gradient(180deg, rgba(0,0,0,0) 55%, rgba(0,0,0,0.55) 78%, rgba(0,0,0,0.85) 100%)'}} />
    <Title icon bottom={78} text={<>Your notch, <span style={{color: 'rgb(255,170,140)'}}>alive.</span></>} />
  </AbsoluteFill>
);

/** A day with Zenith: the player at sunset, the title on the horizon. */
export const ThumbDay: React.FC = () => (
  <AbsoluteFill style={{background: '#000', overflow: 'hidden'}}>
    <Sequence from={-Math.round(9.6 * 60)}>
      <DayFilm layout="wide" thumbHour={18.55} />
    </Sequence>
    <Title bottom={92} text={<>A day with <span style={{color: 'rgb(255,170,140)'}}>Zenith</span></>} />
  </AbsoluteFill>
);
