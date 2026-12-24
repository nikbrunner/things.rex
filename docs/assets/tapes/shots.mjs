// The screenshots: the popup alone, on what a clip shows too briefly.
import { neovim } from "./programs.mjs";
import { POPUP } from "./values.mjs";

export const session = "website";
export const tab = "editor";
export const program = ({ scheme }) => neovim("lua/things/rows.lua", scheme);
export const isPhotos = true;

export default async function ({ open, press, type, has, wait, shoot }) {
  const popup = await open(POPUP);
  await wait(1800);
  await press("down", 300);
  await press("enter", 700);
  has("The small Italian place", "Call before noon", "Errand");
  shoot("open-to-do", popup);

  await press("cmd+s", 800);
  has("Someday", "Add Reminder");
  shoot("when", popup);
  await press("esc", 400);
  await press("cmd+enter", 700);

  await type("wa", 900);
  has("Water the plants");
  shoot("quick-find", popup);
  await press("esc", 500);

  await press("cmd+3", 1200);
  has("Call the dentist");
  shoot("upcoming", popup);
}
