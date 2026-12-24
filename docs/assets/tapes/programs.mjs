// What runs in the terminals behind things.rex. All of it is invented or the public code of this repo.
import { resolve } from "node:path";
import { NVIM_THEMES, THEMES } from "./values.mjs";

const repo = resolve(import.meta.dirname, "../../..");

// Neovim without the user's config, so that it looks the same on every Mac.
// `line` is where the cursor starts.
export function neovim(file, scheme, { cwd = ".", line = 9 } = {}) {
  const look = [
    "set number tabstop=2 shiftwidth=2 expandtab noruler noshowcmd laststatus=0 fillchars=eob:\\ ",
    `set background=${scheme}`,
    `colorscheme ${THEMES[scheme]}`,
    "lua vim.treesitter.start()",
    `normal! ${line}G`,
    "echo ''",
  ];
  const editor = ["nvim", "--clean", "-n", "--cmd", `set rtp^=${NVIM_THEMES}`, ...look.flatMap((line) => ["-c", line]), file];
  return ["/usr/bin/env", `PATH=${process.env.PATH}`, "/bin/sh", "-c", 'cd "$0" && exec "$@"', resolve(repo, cwd), ...editor];
}

const STYLES = { b: 1, dim: 2, red: 31, green: 32, yellow: 33, blue: 34, cyan: 36 };
// <green>text</green> becomes a color of the terminal.
const paint = (text) => text.replace(/<(\/?)(\w+)>/g, (_, end, name) => `\x1b[${end ? 0 : STYLES[name]}m`);

// A shell that shows `text` and then ignores what is typed.
export function shell(text) {
  return ["/bin/zsh", "-f", "-c", 'cd /; print -n -- "$1"; while :; do read -s; done', "zsh", paint(text)];
}
