// The floating list: two projects in two sessions, each with its own list in the corner. A list stays
// as it was while the other session is on screen.
import { neovim } from "./programs.mjs";
import { FLOATING } from "./values.mjs";

const PROJECTS = "docs/assets/tapes/projects";

// Things opens on the project that is named like the session.
export const session = "skycast";
export const tab = "editor";
export const program = ({ scheme }) => neovim("print.lua", scheme, { cwd: `${PROJECTS}/skycast`, line: 23 });
export const second = {
  session: "inkwell",
  tab: "editor",
  program: ({ scheme }) => neovim("editor.lua", scheme, { cwd: `${PROJECTS}/inkwell`, line: 28 }),
};

export default async function ({ open, press, has, line, wait, write, zoom, isOpen, other, toFirst, toSecond }) {
  await wait(800);
  await write("o", "if options.json then return print(json.encode(forecast)) end", "\x1b");
  await wait(500);
  await open(FLOATING);
  await wait(1300);
  await press("down", 400);
  if (!line("▌").includes("--json output")) throw new Error("the --json to-do is not selected");
  await press("cmd+k", 1300);

  await toSecond();
  await wait(700);
  const popup = await other.open(FLOATING);
  await wait(1200);
  other.has("Export to HTML");
  zoom.start(popup);
  await other.press("cmd+n", 500);
  await other.type("Undo a whole paste", 400);
  await other.press("cmd+enter", 900);
  zoom.stop();
  await wait(900);

  await toFirst();
  await wait(700);
  if (!isOpen()) throw new Error("the first list did not stay open");
  await press("down", 400);
  has("Retry when the API times out");
  await press("cmd+k", 1100);

  await toSecond();
  await wait(1200);
  if (!other.isOpen()) throw new Error("the second list did not stay open");
  other.has("Undo a whole paste");
}
