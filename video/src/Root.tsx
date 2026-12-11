import React from "react";
import { CalculateMetadataFunction, Composition } from "remotion";
import { theme } from "./theme";
import { Code, Diagram, SourceTag, StatCard, Terminal, TitleCard } from "./Shots";
import { Short } from "./Short";
import code from "../fixtures/Code.json";
import diagram from "../fixtures/Diagram.json";
import sourceTag from "../fixtures/SourceTag.json";
import statCard from "../fixtures/StatCard.json";
import terminal from "../fixtures/Terminal.json";
import titleCard from "../fixtures/TitleCard.json";
import short from "../fixtures/Short.json";

// every composition is the theme's size; its length is the Shot's duration_s (a whole Short's for Short)
const length: CalculateMetadataFunction<Record<string, unknown>> = ({ props }) => ({
  durationInFrames: Math.round(Number(props.duration_s) * theme.fps),
});

const shots = [
  ["TitleCard", TitleCard, titleCard],
  ["Code", Code, code],
  ["Terminal", Terminal, terminal],
  ["Diagram", Diagram, diagram],
  ["StatCard", StatCard, statCard],
  ["SourceTag", SourceTag, sourceTag],

  ["Short", Short, short],
] as const;

export const RemotionRoot: React.FC = () => (
  <>
    {shots.map(([id, component, props]) => (
      <Composition
        key={id}
        id={id}
        component={component as React.FC<Record<string, unknown>>}
        defaultProps={props as Record<string, unknown>}
        calculateMetadata={length}
        durationInFrames={theme.fps * 4}
        fps={theme.fps}
        width={theme.width}
        height={theme.height}
      />
    ))}
  </>
);
