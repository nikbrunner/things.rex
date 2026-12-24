// The stage: a session of its own in the running Rex, shown in a new window, with things.rex in its
// demo. It films or photographs that window only, and closes both at the end.
import { execFileSync, spawn } from "node:child_process";
import { existsSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { setTimeout as sleep } from "node:timers/promises";
import { THEMES, WINDOW } from "./values.mjs";

const exec = (command, args) => execFileSync(command, args, { encoding: "utf8", stdio: "pipe" });
export const rex = (...args) => exec("rex", args);
const osascript = (lines) => exec("osascript", ["-e", lines]).trim();

// The Rex app on this Mac.
export const client = () => {
  const here = JSON.parse(rex("client", "ls", "--json")).clients.filter((c) => c.principal.transport === "unix" && c.info?.kind === "app");
  if (here.length !== 1) throw new Error(`${here.length} Rex apps on this Mac, expected one`);
  return here[0].client_id;
};

// Runs with Rex in the theme of the clips and puts the user's own back.
export async function withTheme(scheme, run) {
  const setting = (name) => exec("defaults", ["read", "com.superlogical.rex", `Workspace.${name}`]).trim();
  const app = client();
  const set = (action, value) => rex("-C", app, "do", action, `value=${value}`);
  const plist = exec("sh", ["-c", "defaults export com.superlogical.rex - | plutil -extract 'Workspace\\.customThemes' raw - | base64 -d | jq -c 'map({id, file: (.source.ghosttyFile.fileName? // \"\" | ascii_downcase)})'"]);
  const themes = JSON.parse(plist);
  const [mode, theme] = [setting("appearance"), setting(`${scheme}ThemeID`)];
  const isRight = themes.some((t) => t.id === theme && t.file.includes("sanshoku") && t.file.includes(scheme));
  const wanted = themes.find((t) => t.file === THEMES[scheme]);
  if (!isRight && !wanted) throw new Error(`import ${THEMES[scheme]} into Rex first`);
  try {
    if (!isRight) set(`client.setting.themes.${scheme}.palette`, wanted.id);
    if (mode !== scheme) set("client.setting.interface.appearance.scheme", scheme);
    await sleep(1500);
    return await run();
  } finally {
    if (mode !== scheme) set("client.setting.interface.appearance.scheme", mode);
    if (!isRight) set(`client.setting.themes.${scheme}.palette`, theme);
  }
}

const PLACES = { up: "arrow_up", down: "arrow_down", left: "arrow_left", right: "arrow_right", esc: "escape", " ": "space" };

function keyEvent(combo) {
  const [, mods = "", name] = combo.match(/^(?:(.+)\+)?(.+)$/s);
  const letter = name.length === 1;
  const low = name.toLowerCase();
  const key = PLACES[name] ?? (/^[a-z]$/.test(low) ? `key_${low}` : /^\d$/.test(name) ? `digit_${name}` : name);
  const payload = {
    key,
    mods: mods.replace("cmd", "super"),
    consumed_mods: "",
    text: letter && !mods ? name : "",
    unshifted_codepoint: letter ? low.codePointAt(0) : 0,
    composing: false,
    action: "press",
  };
  return { type: "key", payload };
}

// What a story does in one session.
function actor({ id, terminal }) {
  const api = (method, args = {}) => JSON.parse(rex("api", "call", "-s", id, method, JSON.stringify(args)));
  const layers = () => {
    const view = api("session.view");
    return view.windows.find((w) => w.window_id === view.active_window_id).layers;
  };
  const layer = () => layers().find((l) => l.kind === "floating");
  let things;
  const press = (combo) => api("block.event", { block_id: things, event: keyEvent(combo) });
  const text = () => rex("block", "capture", "-s", id, "-b", things);

  return {
    terminal,
    // Opens the demo. Its options are those of the action.
    async open(options) {
      const args = JSON.stringify({ ...options, demo: true });
      rex("do", "things", "-s", id, "-b", terminal, "--args", args);
      const isThings = (b) => b.flavor === "nikbrunner.things.demo";
      const home = layers().find((l) => l.blocks.some(isThings));
      things = home.blocks.find(isThings).block_id;
      const [x, y, width, height] = home.kind === "floating" ? home.bounds : [0, 0, 1, 1];
      // In the pixels of a picture. The tab lies below the title bar, inside a thin frame.
      return { x: 16 + x * 3168, y: 92 + y * 1890, width: width * 3168, height: height * 1890 };
    },
    isOpen: () => layer() !== undefined,
    focus: (block) => api("session.focus_block", { block_id: block }),
    async press(combo, ms) {
      press(combo);
      await sleep(ms);
    },
    async type(words, ms) {
      for (const letter of words) {
        const start = Date.now();
        press(letter);
        await sleep(Math.max(0, 85 - (Date.now() - start)));
      }
      await sleep(ms);
    },
    has(...wanted) {
      const screen = text();
      for (const part of wanted) if (!screen.includes(part)) throw new Error(`no "${part}" on screen:\n${screen}`);
    },
    // Types into the terminal, not into things.rex.
    async write(...parts) {
      for (const letter of parts.join("")) {
        const start = Date.now();
        rex("send", "-s", id, "-b", terminal, letter);
        await sleep(Math.max(0, 45 - (Date.now() - start)));
      }
    },
    line: (part) => text().split("\n").find((row) => row.includes(part)) ?? "",
  };
}

// `sessions` holds one or two of { session, tab, command }. The first one is on screen, and
// `toSecond` and `toFirst` switch between them.
export async function onStage({ sessions, dir }, run) {
  const tool = join(dir, "window");
  if (!existsSync(tool)) exec("swiftc", ["-O", join(import.meta.dirname, "window.swift"), "-o", tool]);
  const windows = () => exec(tool, ["list"]).trim().split("\n").filter(Boolean).map((line) => JSON.parse(line));
  const app = client();
  const labels = JSON.parse(rex("session", "ls", "--json")).sessions;
  for (const { session } of sessions) {
    if (labels.some((s) => s.label === session)) throw new Error(`a session "${session}" is there already`);
  }

  const before = windows();
  const last = labels.find((s) => before[0]?.name.endsWith(`- ${s.label}`));
  const made = [];
  const isStage = (w) => w.name.endsWith(`- ${sessions[0].session}`);
  // Accessibility knows no window ids, so a window is found by where it is.
  const inWindow = (w, lines) => {
    const { X, Y, Width, Height } = w.bounds;
    osascript(`tell application "System Events" to tell process "Rex"
      set w to first window whose position is {${X}, ${Y}} and size is {${Width}, ${Height}}
      ${lines}
    end tell`);
  };
  // A small one is part of another window, such as the search bar or a tooltip.
  const added = () => windows().filter((w) => w.bounds.Height > 300 && !before.some((b) => b.id === w.id));
  let stage;
  try {
    for (const { session, tab, command } of sessions) {
      const id = JSON.parse(rex("api", "call", "session.create", JSON.stringify({ label: session }))).session_id;
      made.push({ id });
      const layout = { block: { flavor: "com.superlogical.terminal.shell", options: { command } } };
      const opened = JSON.parse(rex("api", "call", "-s", id, "session.new_window", JSON.stringify({ layout })));
      made.at(-1).terminal = opened.block_ids[0];
      rex("window", "rename", "-s", id, opened.window_id, tab);
    }

    rex("-C", app, "do", "client.window.new");
    await sleep(1500);
    // The app acts on the window in front, and a click in between changes which one that is.
    const [mine] = added();
    if (!mine) throw new Error("Rex opened no new window");
    inWindow(mine, 'set frontmost to true\n      perform action "AXRaise" of w');
    await sleep(400);
    rex("-C", app, "do", "session.select", `session_id=${made[0].id}`);
    await sleep(1500);
    stage = windows().find(isStage);
    if (!stage || before.some((w) => w.id === stage.id)) {
      if (stage && last) rex("-C", app, "do", "session.select", `session_id=${last.session_id}`);
      throw new Error("the stage did not land in the new window");
    }
    inWindow(stage, `set position of w to {${WINDOW.x}, ${WINDOW.y}}
      set size of w to {${WINDOW.width}, ${WINDOW.height}}`);
    await sleep(1500);

    // A menu acts on the window in front.
    const raise = (lines = "") => {
      const now = windows().find((w) => w.id === stage.id);
      inWindow(now, `set frontmost to true\n      perform action "AXRaise" of w\n      ${lines}`);
    };
    // The two sessions are the newest, so they are neighbors. Going the wrong way would show one of the
    // user's own, so this stops when the window has another name than it should.
    const go = (item, session) => async () => {
      raise(`click menu item "${item}" of menu 1 of menu bar item "Window" of menu bar 1`);
      await sleep(600);
      if (!windows().find((w) => w.id === stage.id).name.endsWith(`- ${session}`)) throw new Error(`"${item}" did not lead to ${session}`);
    };
    const [first, other] = made.map(actor);
    return await run({
      ...first,
      other,
      toSecond: go("Next Session", sessions[1]?.session),
      toFirst: go("Previous Session", sessions[0].session),
      isOnStage: () => sessions.some(({ session }) => windows().find((w) => w.id === stage.id).name.endsWith(`- ${session}`)),
      raise,
      // From the menu, since Rex shows a note about an action that a script performs.
      async find() {
        const bars = () => windows().filter((w) => w.bounds.Height < 60 && w.bounds.Width > 200).length;
        const open = bars();
        raise('click menu item "Find…" of menu 1 of menu item "Find" of menu 1 of menu bar item "Edit" of menu bar 1');
        await sleep(500);
        if (bars() !== open + 1) throw new Error("the search bar did not open");
      },
      photograph(file) {
        exec("screencapture", ["-x", "-o", "-l", String(stage.id), file]);
        // The photo has the colors of the display, and a WebP loses that note.
        exec("sips", ["--matchTo", "/System/Library/ColorSync/Profiles/sRGB Profile.icc", file]);
      },
      // Films until the returned function is called.
      async film(file) {
        const stop = `${file}.stop`;
        const camera = spawn(tool, ["film", String(stage.id), file, stop], { stdio: ["ignore", "pipe", "inherit"] });
        const ended = new Promise((resolve) => camera.on("exit", resolve));
        let said = "";
        await Promise.race([
          new Promise((resolve) => camera.stdout.on("data", (data) => (said += data).includes("recording") && resolve())),
          ended.then(() => Promise.reject(new Error(`the camera did not start: ${said}`))),
        ]);
        return async () => {
          writeFileSync(stop, "");
          if ((await ended) !== 0) throw new Error(`the camera failed: ${said}`);
        };
      },
    });
  } finally {
    try {
      for (const w of added()) inWindow(w, 'click (first button of w whose subrole is "AXCloseButton")');
    } finally {
      for (const { id } of made) rex("kill", id);
    }
  }
}

