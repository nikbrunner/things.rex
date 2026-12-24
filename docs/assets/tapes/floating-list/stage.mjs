// Draws the scene around the captures, photographs one still per state and makes the clip.
import { execFile, execFileSync } from "node:child_process";
import { statSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { pathToFileURL } from "node:url";
import { promisify } from "node:util";

const CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";
const ICONS = "/Applications/Rex.app/Contents/Resources/swift-ghostty_GhosttyRender.bundle/Contents/Resources/SymbolsNerdFont-Regular.ttf";
const CELL = { width: 8.4, height: 16.8 };

// Black Atom Default: background, foreground, cursor and the 16 terminal colors.
const THEMES = {
  dark: ["#12171b", "#e5ecf3", "#4ec983", "#25292f #e97292 #4cb86a #dd881b #00b9c3 #fb82a1 #5bb661 #dbe2e9 #6a6f76 #e97292 #4cb86a #dd881b #00b9c3 #7faaff #4ec983 #e5ecf3"],
  light: ["#eff6fd", "#0e1217", "#19b168", "#0e1217 #fb80aa #11a22f #f29520 #1c989e #fb4583 #11a22f #757b81 #43484e #fb80aa #11a22f #f29520 #1c989e #6390fa #19b168 #a8afb5"],
};

const REQUEST = "do the --json flag and tick it off in Things";

const you = (text) => `<b class="p">›</b> <b>${text}</b>`;
const says = (text) => `<b class="dot">●</b> ${text}`;
const HISTORY = [
  you("what is left before the 0.1 release?"),
  "",
  says("Read the skycast project in Things."),
  "  8 to-dos are open, three of them in Today.",
  "  The --json flag is the smallest one.",
  "",
  you("run the tests"),
  "",
  says("cargo test"),
  '  <span class="ok">ok.</span> <span class="dim">14 passed; 0 failed</span>',
];
const WORK = [
  "",
  you(REQUEST),
  "",
  says('Edit src/cli.rs <span class="ok">+18</span> <span class="no">−2</span>'),
  says('cargo test <span class="dim">· 15 passed</span>'),
  says('things <span class="dim">· CreateOrUpdateItems</span>'),
  '  <span class="ok">✓</span> completed “Add a --json output flag”',
  "",
  says("Done. <b>skycast --json</b> prints the forecast as JSON."),
];

const CTRL_T = { keys: ["⌃", "T"], who: "Rex", what: "focus Things" };

// The story: every state changes what the one before it shows.
function timeline() {
  const states = [];
  const state = { popup: null, focus: "terminal", typed: "", work: 0, busy: false, keys: null, pointer: null };
  const hold = (ms, change = {}) => states.push({ ...Object.assign(state, change), ms });
  const open = { ...CTRL_T, what: "Things popup" };
  const find = { keys: ["s", "k", "y", "…"], who: "Things", what: "Quick Find" };

  hold(1100);
  hold(200, { keys: open });
  hold(900, { popup: "today", focus: "popup" });
  hold(400, { keys: null });
  for (let i = 1; i <= 7; i++) hold(i === 7 ? 700 : 90, { popup: `find${i}`, keys: { ...find, keys: [..."skycast".slice(0, i)] } });
  hold(200, { keys: { keys: ["↩"], who: "Things", what: "go to the project" } });
  hold(1200, { popup: "project" });
  hold(450, { keys: { keys: ["click"], who: "Rex", what: "back to the terminal" }, pointer: "move" });
  hold(600, { focus: "terminal", pointer: "click" });
  state.pointer = null;
  state.keys = null;
  const words = REQUEST.split(" ");
  for (const end of [2, 4, 7, words.length]) hold(end === words.length ? 500 : 200, { typed: words.slice(0, end).join(" ") });
  hold(500, { typed: "", work: 3, busy: true });
  hold(500, { work: 4 });
  hold(400, { work: 5 });
  hold(800, { work: 7 });
  hold(1500, { popup: "done", work: 9, busy: false });
  hold(200, { keys: CTRL_T });
  hold(800, { focus: "popup" });
  hold(200, { keys: { keys: ["⌘", "K"], who: "Things", what: "complete the to-do" } });
  hold(1900, { popup: "ticked" });
  return states;
}

const icon = (paths) =>
  `<svg viewBox="0 0 16 16" width="14" height="14" fill="none" stroke="currentColor" stroke-width="1.3" stroke-linecap="round" stroke-linejoin="round">${paths}</svg>`;
const BOX = '<rect x="2" y="3" width="12" height="10" rx="1.5"/>';
const GLYPHS = {
  splitRight: icon(`${BOX}<path d="M8 3v10"/>`),
  splitDown: icon(`${BOX}<path d="M2 8h12"/>`),
  float: icon('<rect x="2" y="2" width="9" height="8" rx="1.5"/><rect x="5" y="6" width="9" height="8" rx="1.5"/>'),
  zoom: icon('<path d="M3 3l10 10M3 7V3h4M13 9v4H9"/>'),
  minimize: icon('<path d="M3 8h10"/>'),
  close: icon('<path d="M4 4l8 8M12 4l-8 8"/>'),
  shell: icon('<path d="M2 4l4 4-4 4M8 12h6"/>'),
  things: icon('<rect x="2" y="2" width="12" height="12" rx="2"/><circle cx="8" cy="8" r="1.5" fill="currentColor"/>'),
  laptop: icon('<rect x="3" y="3" width="10" height="8" rx="1"/><path d="M1 13h14"/>'),
  eye: icon('<path d="M1.5 8S4 3.5 8 3.5 14.5 8 14.5 8 12 12.5 8 12.5 1.5 8 1.5 8z"/><circle cx="8" cy="8" r="2"/>'),
  plus: icon('<path d="M8 3v10M3 8h10"/>'),
};

function page({ scheme, state, shots, bounds, window }) {
  const [bg, fg, cursor, palette] = THEMES[scheme];
  const vars = palette.split(" ").map((color, i) => `--vt-palette-${i}:${color}`).join(";");
  const tab = { width: window.columns * CELL.width, height: window.rows * CELL.height };
  const [x, y, width, height] = bounds.map((value, i) => value * (i % 2 ? tab.height : tab.width));
  const size = { width: Math.ceil(tab.width) + 52, height: Math.ceil(tab.height) + 138 };
  const inTerminal = state.focus === "terminal";

  const transcript = [...HISTORY, ...WORK.slice(0, state.work)];
  if (state.busy) transcript.push("", '<span class="dim">◌ working…</span>');
  const prompt = `<b class="p">›</b> ${state.typed}<i class="cursor ${inTerminal ? "" : "hollow"}"></i>`;

  const popup = state.popup
    ? `<div class="pane popup ${inTerminal ? "" : "focused"}" style="left:${x}px;top:${y}px;width:${width}px;height:${height}px">
<header><span class="title">${GLYPHS.things} Things</span><span class="tools">${GLYPHS.splitRight}${GLYPHS.splitDown}<em>${GLYPHS.float}</em>${GLYPHS.zoom}${GLYPHS.minimize}${GLYPHS.close}</span></header>
<div class="term">${shots[state.popup]}</div></div>`
    : "";
  const pointer = state.pointer
    ? `<svg class="pointer" viewBox="0 0 40 40" width="40" height="40">${state.pointer === "click" ? '<circle cx="10" cy="10" r="9" class="ring"/>' : ""}<path d="M10 10v19l5-4.5 3.5 8 4-1.7-3.5-7.8h7z" fill="${fg}" stroke="${bg}" stroke-width="1.5"/></svg>`
    : "";
  const keys = state.keys
    ? `${state.keys.keys.map((key) => `<kbd>${key}</kbd>`).join("")}<span><em>${state.keys.who}</em> ${state.keys.what}</span>`
    : "";

  return {
    size,
    html: `<!doctype html><meta charset="utf-8"><style>
@font-face{font-family:Icons;src:url('${pathToFileURL(ICONS)}');unicode-range:U+F0000-F1FFF}
:root{${vars};--bg:${bg};--fg:${fg};--accent:${cursor};--line:color-mix(in srgb,${fg} 16%,${bg});--soft:color-mix(in srgb,${fg} 9%,${bg});--muted:color-mix(in srgb,${fg} 62%,${bg})}
body{margin:0;width:${size.width}px;height:${size.height}px;overflow:hidden;background:${scheme === "dark" ? "#07090b" : "#cfd8e1"};color:var(--fg);font:14px/1.2 Icons,"TX-02",monospace}
.win{position:absolute;left:20px;top:20px;width:${tab.width + 12}px;height:${tab.height + 44}px;background:var(--bg);border-radius:11px;box-shadow:0 0 0 1px var(--line),0 16px 34px #0006;overflow:hidden}
.bar{display:flex;align-items:center;gap:12px;height:38px;padding:0 14px;font:12px/1.2 system-ui;color:var(--muted)}
.bar>b{width:12px;height:12px;border-radius:50%;background:color-mix(in srgb,var(--fg) 26%,var(--bg));margin-right:-4px}.bar>b+b+b{margin-right:6px}
.host{display:flex;align-items:center;gap:6px;width:130px;color:var(--fg);font-weight:600}.host small{display:block;font-weight:400;font-size:10px;color:var(--muted)}
.tab{display:flex;align-items:center;gap:8px;width:168px;padding:5px 10px;border-radius:13px}.tab.on{background:var(--soft);color:var(--fg)}
.right{margin-left:auto;display:flex;gap:14px}
.tabarea{position:absolute;left:6px;top:38px;width:${tab.width}px;height:${tab.height}px}
.pane{position:absolute;box-sizing:border-box;border:1px solid var(--line);border-radius:9px;background:var(--bg)}
.pane.focused{border:1.5px solid var(--accent)}
.pane header{display:flex;justify-content:space-between;align-items:center;height:29px;padding:0 9px;font:600 12px/1.2 system-ui;color:var(--muted)}
.pane.focused header{color:var(--fg)}
.title,.tools{display:flex;align-items:center;gap:6px}.tools{gap:6px;color:var(--muted)}.tools em{color:var(--accent);display:flex}
.shell{inset:0}
.log{position:absolute;left:14px;top:40px;white-space:pre}
.input{position:absolute;left:14px;right:14px;bottom:6px;white-space:pre}
.input div{border-top:1px solid var(--line);padding:6px 0}.input div+div{color:var(--muted);padding:5px 0 0}
.cursor{display:inline-block;width:1ch;height:1.2em;vertical-align:top;background:var(--accent)}.cursor.hollow{background:none;box-shadow:inset 0 0 0 1px var(--muted)}
.p{color:var(--accent)}.dot{color:var(--vt-palette-4)}.dim{color:var(--muted)}.ok{color:var(--vt-palette-2)}.no{color:var(--vt-palette-1)}
.popup{box-shadow:0 10px 30px #0006}.popup header{height:26px}
.popup .term{position:absolute;left:24px;top:27px;width:${45 * CELL.width}px;height:${30 * CELL.height}px;overflow:hidden}
.term>div{font-family:inherit!important}
.term div div{display:inline-block!important;vertical-align:top;height:${CELL.height}px}
i.nerd{display:inline-block;position:relative;z-index:1;width:1ch;height:1.2em;vertical-align:top;font-style:normal;font-weight:400}
.pointer{position:absolute;left:300px;top:400px}.ring{fill:none;stroke:var(--accent);stroke-width:2}
.keys{position:absolute;left:0;right:0;bottom:12px;height:52px;display:flex;justify-content:center;align-items:center;gap:7px}
kbd{font:600 17px "TX-02";min-width:20px;text-align:center;padding:8px 10px;border-radius:8px;background:var(--soft);border:1px solid var(--line);border-bottom-width:3px}
.keys span{margin-left:12px;font-size:16px;color:var(--muted)}.keys em{font-style:normal;font-weight:700;color:var(--accent)}
</style>
<div class="win"><div class="bar"><b></b><b></b><b></b><span>‹&nbsp;&nbsp;&nbsp;›</span>
<span class="host">${GLYPHS.laptop}<span>skycast<small>This Mac</small></span></span>
<span class="tab on">${GLYPHS.shell} agent</span><span class="tab">${GLYPHS.shell} editor</span><span class="tab">${GLYPHS.shell} shell</span>
<span class="right">${GLYPHS.eye}<span>⌘</span>${GLYPHS.plus}</span></div>
<div class="tabarea"><div class="pane shell ${inTerminal ? "focused" : ""}">
<header><span class="title">${GLYPHS.shell} JSON output for the forecast</span><span class="tools">${GLYPHS.splitRight}${GLYPHS.splitDown}${GLYPHS.float}${GLYPHS.zoom}${GLYPHS.close}</span></header>
<div class="log">${transcript.join("\n")}</div>
<div class="input"><div>${prompt}</div><div>skycast · main</div></div></div>${popup}${pointer}</div></div>
<div class="keys">${keys}</div>
<script>
// An icon takes one cell and hangs over the next, as on Rex's grid.
const walk = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT), texts = []
while (walk.nextNode()) if (/[\u{F0000}-\u{F1FFF}]/u.test(walk.currentNode.data)) texts.push(walk.currentNode)
for (const text of texts) text.replaceWith(...text.data.split(/([\u{F0000}-\u{F1FFF}])/u).map((part, i) => {
  if (i % 2 === 0) return part
  const cell = document.createElement("i")
  cell.className = "nerd"
  cell.textContent = part
  return cell
}))
</script>`,
  };
}

export async function render({ scheme, shots, bounds, window, dir, out }) {
  const frames = [];
  const stills = new Map();
  for (const { ms, ...state } of timeline()) {
    const key = JSON.stringify(state);
    if (!stills.has(key)) stills.set(key, { state, name: String(stills.size).padStart(2, "0") });
    frames.push({ ms, name: stills.get(key).name });
  }

  const queue = [...stills.values()];
  const shoot = async (worker) => {
    for (let still = queue.shift(); still; still = queue.shift()) {
      const { html, size } = page({ scheme, state: still.state, shots, bounds, window });
      const file = join(dir, `${still.name}.html`);
      writeFileSync(file, html);
      await promisify(execFile)(CHROME, [
        "--headless=new",
        "--allow-file-access-from-files",
        "--virtual-time-budget=1500",
        "--hide-scrollbars",
        "--force-device-scale-factor=2",
        `--user-data-dir=${join(dir, `chrome-${worker}`)}`,
        `--window-size=${size.width},${size.height}`,
        `--screenshot=${join(dir, `${still.name}.png`)}`,
        pathToFileURL(file).href,
      ], { timeout: 60_000 });
      statSync(join(dir, `${still.name}.png`));
    }
  };
  await Promise.all([0, 1, 2, 3].map(shoot));

  const args = frames.flatMap(({ ms, name }) => ["-d", String(ms), "-lossless", join(dir, `${name}.png`)]);
  execFileSync("img2webp", ["-loop", "0", ...args, "-o", out], { stdio: ["ignore", "ignore", "inherit"] });
  const seconds = frames.reduce((sum, frame) => sum + frame.ms, 0) / 1000;
  console.log(`${out}: ${stills.size} stills, ${seconds}s, ${Math.round(statSync(out).size / 1024)} KB`);
}
