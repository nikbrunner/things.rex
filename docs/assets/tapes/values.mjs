// The look every clip and screenshot shares. The repo-media skill says why.
import { homedir } from "node:os";
import { join } from "node:path";

// Black Atom JPN Sanshoku: the name of the theme file in Rex, and of the colorscheme in Neovim.
export const NVIM_THEMES = join(homedir(), "repos/black-atom-industries/black-atom/adapters/nvim");
export const THEMES = { dark: "black-atom-jpn-sanshoku-dark", light: "black-atom-jpn-sanshoku-light" };

// The Rex window in points. A Retina display films it at twice this size.
export const WINDOW = { x: 200, y: 150, width: 1600, height: 1000 };

export const FPS = 30;
// The zoom onto the popup, and the seconds it takes to get there.
export const ZOOM = { factor: 1.6, seconds: 0.5 };
// WebP quality of the pictures that move. All others are nearly lossless.
export const QUALITY = 35;

export const POPUP = { size: { width: 0.5, height: 0.5 } };
// An even split, since Rex reports every other one while its Autobalance is on.
export const PANE = { type: "pane", size: { width: 0.5 } };
export const FLOATING = { type: "popup", placement: "bottom_right", margin: { x: 11, y: 5 }, size: { width: 40, height: 30 } };
