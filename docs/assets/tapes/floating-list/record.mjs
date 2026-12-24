// Records docs/assets/readme/floating-list-{dark,light}.webp, a staged clip: the Things popup is
// captured from the real block on a fake Things, the window and the agent session are drawn.
//
//   node docs/assets/tapes/floating-list/record.mjs [dir-for-the-stills]
//
// Run it on a Mac with Rex 1.1 or newer (REX=<path> for another binary), Google Chrome, img2webp,
// Node and the TX-02 font. It starts a Rex server of its own in a temporary folder and stops it
// again. The block gets fake_things.lua in place of things/mcp.lua, so Things is never reached.
import assert from "node:assert/strict";
import { execFileSync, spawn } from "node:child_process";
import { cpSync, existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync, mkdirSync } from "node:fs";
import { homedir, tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { setTimeout as sleep } from "node:timers/promises";
import { fileURLToPath } from "node:url";
import { render } from "./stage.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const repo = resolve(here, "../../../..");
const REX =
  process.env.REX ??
  join(homedir(), "Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex");

// The key from the README section, as written there.
const CONFIG = `require("things").setup()
rex.bind("ctrl+t", "things", {
	type = "popup",
	placement = "bottom_right",
	margin = { x = 11, y = 5 },
	size = { width = 45, height = 30 },
})
`;
// The cells of the drawn tab, and what a pane's border, header and padding take from them.
const WINDOW = { columns: 124, rows: 43 };
const FRAME = { columns: 6, rows: 2 };
const DONE = "\u{F0132}";

const env = { ...process.env, SHELL: "/bin/sh" };
for (const name of ["REX_BLOCK", "REX_SESSION", "REX_CLIENT", "REX_CONFIG", "REX_SERVER"]) delete env[name];

async function capture(work, scheme) {
  const dir = join(work, scheme);
  const config = join(dir, "config");
  cpSync(join(repo, "lua/things"), join(config, "things"), {
    recursive: true,
    filter: (path) => !path.endsWith("mcp.lua"),
  });
  const fake = readFileSync(join(here, "fake_things.lua"), "utf8").replace("@DIR@", dir);
  writeFileSync(join(config, "things/mcp.lua"), fake);
  writeFileSync(join(config, "init.lua"), CONFIG);
  // grep finds nothing and fails: no file that the server loads may name the real Things.
  assert.throws(() => execFileSync("grep", ["-rq", "thingscli", config]), "the real Things is still reachable");

  const socket = `unix://${join(dir, "s.sock")}`;
  const server = spawn(
    REX,
    ["server", "run", "--listen", socket, "--state-dir", join(dir, "state"), "--config", join(config, "init.lua"), "--restore=false"],
    { env, stdio: "ignore" },
  );
  const rex = (...args) =>
    execFileSync(REX, ["--autostart=false", ...args], { env: { ...env, REX_SERVER: socket }, encoding: "utf8", stdio: "pipe" });
  const api = (method, args = {}) => JSON.parse(rex("api", "call", "-s", "t", method, JSON.stringify(args)));

  try {
    for (let tries = 0; ; tries++) {
      try {
        rex("api", "call", "server.status");
        break;
      } catch (error) {
        if (tries === 40) throw error;
        await sleep(250);
      }
    }
    rex("api", "call", "session.create", '{"label":"t"}');
    const [terminal] = api("session.new_window", {
      layout: { block: { flavor: "com.superlogical.terminal.shell", options: { command: ["/bin/sleep", "600"] } } },
    }).block_ids;
    const resize = (block, columns, rows) => api("block.method", { block_id: block, method: "resize", args: { columns, rows } });
    resize(terminal, WINDOW.columns - FRAME.columns, WINDOW.rows - FRAME.rows);
    await sleep(1500);

    const view = () => {
      const state = api("session.view");
      return state.windows.find((window) => window.window_id === state.active_window_id);
    };
    // What a client does with a bound key: it performs the action of the binding.
    const press = (combo) => {
      const binding = api("client.keymap").bindings.find((b) => b.keys.join(" ") === combo);
      assert(binding, `nothing is bound to ${combo}`);
      api("client.action", { action: binding.action, args: binding.args, origin: "key", block_id: view().focused_block_id });
    };

    press("ctrl+t");
    await sleep(500);
    const layer = view().layers.find((l) => l.kind === "floating");
    const popup = layer.blocks[0].block_id;
    assert(existsSync(join(dir, "loaded")), "the fake Things is not loaded");
    resize(popup, 45, 30);
    if (scheme === "light") {
      api("block.method", { block_id: popup, method: "set_theme", args: { scheme, background: "#eff6fd", foreground: "#0e1217" } });
    }
    await sleep(2000);

    const shots = {};
    const shot = (name) => {
      shots[name] = rex("block", "capture", "-b", popup, "--format=html");
      return rex("block", "capture", "-b", popup);
    };
    const line = (screen, text) => screen.split("\n").find((l) => l.includes(text)) ?? assert.fail(`no "${text}" on screen`);
    const type = (key, text = "") =>
      api("client.key", {
        block_id: popup,
        key: { key, mods: "", consumed_mods: "", text, unshifted_codepoint: text.codePointAt(0) ?? 0, composing: false, action: "press" },
      });

    line(shot("today"), "Try the install");
    for (const [i, letter] of [..."skycast"].entries()) {
      type(`key_${letter}`, letter);
      await sleep(400);
      shot(`find${i + 1}`);
    }
    type("enter");
    await sleep(1500);
    assert(!line(shot("project"), "--json").includes(DONE));

    api("session.focus_block", { block_id: terminal });
    await sleep(1000);
    // The fake completes the to-do on its next session, as an agent would over MCP. Nothing is
    // sent to the block: it finds out by its own poll.
    writeFileSync(join(dir, "tick"), "");
    await sleep(6500);
    assert(line(shot("done"), "--json").includes(DONE), "the block did not show the agent's change");

    press("ctrl+t");
    await sleep(1500);
    assert.equal(view().focused_block_id, popup, "the key did not focus the popup");
    press("cmd+k");
    await sleep(2000);
    assert(line(shot("ticked"), "Try the install").includes(DONE), "cmd+k did not complete the to-do");

    return { shots, bounds: layer.bounds };
  } finally {
    server.kill();
  }
}

const work = mkdtempSync(join(tmpdir(), "fl-"));
try {
  for (const scheme of ["dark", "light"]) {
    const { shots, bounds } = await capture(work, scheme);
    const stills = join(work, scheme, "stills");
    mkdirSync(stills);
    await render({ scheme, shots, bounds, window: WINDOW, dir: stills, out: join(repo, `docs/assets/readme/floating-list-${scheme}.webp`) });
    if (process.argv[2]) cpSync(stills, join(process.argv[2], scheme), { recursive: true });
  }
} finally {
  rmSync(work, { recursive: true, force: true });
}
