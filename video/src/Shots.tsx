import React from "react";
import { AbsoluteFill, interpolate, spring, useCurrentFrame, useVideoConfig } from "remotion";
import { theme } from "./theme";

// One component per local Shot type (config/shots.json); props are the Shot's slots, with a Claim's text and source tag
// filled in by plain code (never by a model) for stat_card and source_tag.

const Frame: React.FC<{ children: React.ReactNode }> = ({ children }) => (
  <AbsoluteFill style={{ backgroundColor: theme.background, color: theme.text, fontFamily: theme.font, padding: 90, justifyContent: "center" }}>
    {children}
  </AbsoluteFill>
);

const useIn = (delay = 0) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  return spring({ frame: frame - delay, fps, config: { damping: 200 } });
};

export const TitleCard: React.FC<{ title: string }> = ({ title }) => {
  const p = useIn();
  return (
    <Frame>
      <div style={{ fontSize: 110, fontWeight: 700, lineHeight: 1.1, opacity: p, transform: `translateY(${(1 - p) * 60}px)` }}>{title}</div>
      <div style={{ height: 12, width: `${p * 40}%`, backgroundColor: theme.accent, marginTop: 50 }} />
    </Frame>
  );
};

export const Code: React.FC<{ language: string; code: string }> = ({ language, code }) => {
  const frame = useCurrentFrame();
  const shown = Math.floor(interpolate(frame, [0, 60], [0, code.length], { extrapolateRight: "clamp" }));
  return (
    <Frame>
      <div style={{ color: theme.accent, fontSize: 36, marginBottom: 24 }}>{language}</div>
      <pre style={{ fontFamily: theme.mono, fontSize: 44, lineHeight: 1.4, whiteSpace: "pre-wrap", margin: 0 }}>{code.slice(0, shown)}</pre>
    </Frame>
  );
};

export const Terminal: React.FC<{ lines: string[] }> = ({ lines }) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const shown = Math.min(lines.length, Math.floor(frame / (fps * 0.4)) + 1);  // one line every 0.4 s
  return (
    <Frame>
      <div style={{ fontFamily: theme.mono, fontSize: 42, lineHeight: 1.5 }}>
        {lines.slice(0, shown).map((l, i) => (
          <div key={i}>
            <span style={{ color: theme.accent }}>$ </span>
            {l}
          </div>
        ))}
      </div>
    </Frame>
  );
};

export const Diagram: React.FC<{ nodes: string[] }> = ({ nodes }) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  return (
    <Frame>
      <div style={{ display: "flex", flexDirection: "column", alignItems: "center", gap: 30 }}>
        {nodes.map((n, i) => {
          const p = spring({ frame: frame - i * fps * 0.5, fps, config: { damping: 200 } });
          return (
            <React.Fragment key={i}>
              {i > 0 && <div style={{ color: theme.accent, fontSize: 60, opacity: p }}>↓</div>}
              <div style={{ border: `4px solid ${theme.accent}`, borderRadius: 16, padding: "28px 48px", fontSize: 56, opacity: p, transform: `scale(${0.8 + 0.2 * p})` }}>
                {n}
              </div>
            </React.Fragment>
          );
        })}
      </div>
    </Frame>
  );
};

export const StatCard: React.FC<{ text: string; source_tag: string }> = ({ text, source_tag }) => {
  const p = useIn();
  return (
    <Frame>
      <div style={{ fontSize: 76, fontWeight: 700, lineHeight: 1.2, opacity: p }}>{text}</div>
      <div style={{ fontSize: 40, color: theme.muted, marginTop: 40, opacity: useIn(10) }}>Source: {source_tag}</div>
    </Frame>
  );
};

export const SourceTag: React.FC<{ source_tag: string }> = ({ source_tag }) => {
  const p = useIn();
  return (
    <Frame>
      <div style={{ alignSelf: "flex-start", border: `3px solid ${theme.accent}`, borderRadius: 12, padding: "20px 36px", fontSize: 48, opacity: p }}>
        <span style={{ color: theme.muted }}>Source </span>
        {source_tag}
      </div>
    </Frame>
  );
};
