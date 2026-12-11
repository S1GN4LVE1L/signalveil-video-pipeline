import React from "react";
import { AbsoluteFill, Audio, OffthreadVideo, Sequence, staticFile, useCurrentFrame } from "remotion";
import { theme } from "./theme";
import { Code, Diagram, SourceTag, StatCard, Terminal, TitleCard } from "./Shots";

// A whole Short from bin/assemble.py's props: the intro bumper, then the Voiceover with its Shots and captions.
// Every time is in frames; Shots and captions count from the Voiceover's start. Media files are in the render's --public-dir.

type Word = { text: string; from: number; frames: number };
type Page = { from: number; frames: number; words: Word[] };
type Segment = { component: string; from: number; frames: number; props: Record<string, unknown> };
type Props = { duration_s: number; bumper_frames: number; narration: string | null; shots: Segment[]; captions: Page[] };

const Clip: React.FC<{ src: string }> = ({ src }) => (
  <OffthreadVideo src={staticFile(src)} muted style={{ width: "100%", height: "100%", objectFit: "cover" }} />
);

const components: Record<string, React.FC<never>> = { TitleCard, Code, Terminal, Diagram, StatCard, SourceTag, Clip };

const Bumper: React.FC = () => {
  const frame = useCurrentFrame();
  const p = Math.min(1, frame / 12);
  return (

    <AbsoluteFill style={{ backgroundColor: theme.background, justifyContent: "center", alignItems: "center" }}>
      <div style={{ color: theme.text, fontFamily: theme.font, fontSize: 120, fontWeight: 700, opacity: p }}>{theme.bumper_text}</div>
      <div style={{ height: 12, width: `${p * 50}%`, backgroundColor: theme.accent, marginTop: 40 }} />
    </AbsoluteFill>

  );
};

// one page of up to 3 words in the lower third, the word being said in the accent colour
const Caption: React.FC<{ page: Page }> = ({ page }) => {
  const now = page.from + useCurrentFrame();
  return (

    <AbsoluteFill style={{ justifyContent: "flex-end", alignItems: "center", paddingBottom: 400 }}>
      <div style={{ fontFamily: theme.font, fontSize: 80, fontWeight: 700, textAlign: "center", padding: "0 60px", textShadow: "0 0 12px #000, 0 0 4px #000" }}>
        {page.words.map((w, i) => (
          <span key={i} style={{ color: now >= w.from && now < w.from + w.frames ? theme.accent : theme.text }}>
            {i > 0 ? " " : ""}
            {w.text}
          </span>
        ))}
      </div>
    </AbsoluteFill>

  );
};

export const Short: React.FC<Props> = ({ bumper_frames, narration, shots, captions }) => (

  <AbsoluteFill style={{ backgroundColor: theme.background }}>
    <Sequence durationInFrames={bumper_frames}>
      <Bumper />
    </Sequence>
    <Sequence from={bumper_frames}>
      {shots.map((s, i) => {
        const Component = components[s.component] as React.FC<Record<string, unknown>>;
        return (
          <Sequence key={i} from={s.from} durationInFrames={s.frames}>
            <Component {...s.props} />
          </Sequence>
        );
      })}
      {captions.map((page, i) => (
        <Sequence key={i} from={page.from} durationInFrames={page.frames}>
          <Caption page={page} />
        </Sequence>
      ))}
      {narration && <Audio src={staticFile(narration)} />}
    </Sequence>
  </AbsoluteFill>

);
