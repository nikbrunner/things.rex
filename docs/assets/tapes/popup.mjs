// The large popup: open it, make a to-do for Monday, move and complete another, find one, close it.
import { neovim } from "./programs.mjs";
import { POPUP } from "./values.mjs";

// No project is named like the session, so Things opens on Today.
export const session = "website";
export const tab = "editor";
export const program = ({ scheme }) => neovim("lua/things/rows.lua", scheme);

export default async function ({ open, press, type, has, wait, zoom, isOpen }) {
  await wait(1000);
  const popup = await open(POPUP);
  await wait(1800);
  has("Renew the library card", "Balcony garden");

  zoom.start(popup);
  await press("cmd+n", 500);
  await type("Pick up the parcel", 500);
  await press("cmd+s", 700);
  await type("mon", 700);
  await press("enter", 900);
  await press("cmd+enter", 900);
  zoom.stop();
  await press("cmd+3", 1600);
  has("Pick up the parcel");

  await press("cmd+2", 800);
  await press("cmd+down", 700);
  await press("cmd+k", 1200);
  await type("soil", 900);
  await press("enter", 1500);
  has("Buy fresh soil", "Repot the basil");

  await press("esc", 1000);
  if (isOpen()) throw new Error("esc did not close the popup");
}
