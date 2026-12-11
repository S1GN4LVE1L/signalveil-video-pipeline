import { loadFont } from "@remotion/fonts";
import { staticFile } from "remotion";
import theme from "../theme.json";

// local files: a render never fetches fonts; loadFont holds the render until they are ready
loadFont({ family: theme.font, url: staticFile("fonts/inter-latin-400-normal.woff2"), weight: "400" });
loadFont({ family: theme.font, url: staticFile("fonts/inter-latin-700-normal.woff2"), weight: "700" });
loadFont({ family: theme.mono, url: staticFile("fonts/jetbrains-mono-latin-400-normal.woff2"), weight: "400" });

export { theme };
