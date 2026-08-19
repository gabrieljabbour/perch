import { readFile } from "node:fs/promises";

const [html, css, js, openAILogo] = await Promise.all([
  readFile(new URL("index.html", import.meta.url), "utf8"),
  readFile(new URL("styles.css", import.meta.url), "utf8"),
  readFile(new URL("app.js", import.meta.url), "utf8"),
  readFile(new URL("assets/openai-blossom.svg", import.meta.url), "utf8"),
]);
const requirements = [
  [html.includes('id="perch"'), "missing Perch surface"],
  [html.includes('id="cubeList"'), "missing session rail"],
  [css.includes('[data-mode="overview"]'), "missing overview state styles"],
  [css.includes('[data-mode="detail"]'), "missing detail state styles"],
  [js.includes("showDetail"), "missing pinned detail interaction"],
  [js.includes("renameForm"), "missing rename interaction"],
  [js.includes("agentMark"), "missing agent identity marks"],
  [js.includes("class=\"clawd\""), "missing Claude Code crab mark"],
  [css.includes("--claude: #da7756"), "Claude crab must stay orange"],
  [css.includes("workBreath"), "missing working-state color motion"],
  [html.includes('id="eyes"'), "missing Perch eyes"],
  [css.includes('.eyes.blink'), "missing restrained eye animation"],
  [js.includes("scheduleBlink"), "missing friendly irregular blinking"],
  [js.includes("scheduleSaccade"), "missing quiet idle glances"],
  [js.includes('addEventListener("pointermove"'), "missing playful eye tracking"],
  [html.includes('id="dockPicker"'), "missing screen-placement picker"],
  [html.includes('id="urgencyMode"'), "missing optional urgency personality control"],
  [css.includes('[data-placement="top"]'), "missing adaptive top placement"],
  [css.includes('.urgent-pointer'), "missing optional pointing cue"],
  [css.includes('.traveling-playful'), "missing playful relocation treatment"],
  [js.includes("movePerch"), "missing relocation interaction"],
  [css.includes('[data-mode="library"]'), "missing all-sessions library state"],
  [js.includes("showLibrary"), "missing See All Sessions interaction"],
  [html.includes('id="overviewMode"'), "missing aligned/grouped overview comparison"],
  [js.includes("renderAlignedOverview"), "missing rail-aligned status overview"],
  [js.includes("statusLens"), "missing working/attention status lens"],
  [css.includes(".aligned-session-row"), "missing cube-aligned session rows"],
  [js.includes('group("Recently closed"'), "missing recently closed preview"],
  [js.includes("Resume session"), "missing closed-session resume action"],
  [js.includes("session.pinned"), "missing persistent pin interaction"],
  [css.includes(".cube.pinned"), "missing pinned cube treatment"],
  [css.includes(".library-search"), "missing session-library search"],
  [openAILogo.includes("<svg"), "missing official OpenAI logo asset"],
];
const failures = requirements.filter(([passes]) => !passes).map(([, message]) => message);
if (failures.length) { console.error(failures.join("\n")); process.exit(1); }
console.log("Prototype structure verified.");
