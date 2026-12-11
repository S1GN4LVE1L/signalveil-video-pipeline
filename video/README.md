# Signalveil Remotion project

Local Shots (spec story 28): one composition per local Shot type, each rendered from props at the Channel theme's size.

- `theme.json`: the Channel theme (spec story 45), the one file to edit: size, frame rate, colours, fonts, bumper length.
- `fixtures/<Composition>.json`: example props for each composition.
- Fonts (Inter, JetBrains Mono, SIL OFL 1.1) are local files in `public/fonts/`, so a render needs no network.

```console
npm ci
npx remotion render src/index.ts Code out/code.mp4 --props=fixtures/Code.json
```

Remotion is free for teams of up to 3 people.
