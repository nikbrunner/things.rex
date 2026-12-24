// The pane beside a shell: the same shortcut finds a to-do in one and a word in the other.
import { shell } from "./programs.mjs";
import { PANE } from "./values.mjs";

export const session = "website";
export const tab = "shell";
export const program = () =>
  shell(`<yellow>❯</yellow> <b>npm test</b>

  <green>✓</green> routes <dim>(12 tests)</dim>
  <green>✓</green> search <dim>(8 tests)</dim>
  <green>✓</green> images <dim>(5 tests)</dim>
  <green>✓</green> feed <dim>(9 tests)</dim>

  <dim>Files</dim>  <green>4 passed</green>
  <dim>Tests</dim>  <green>34 passed</green>
  <dim>Time</dim>   1.08s

<yellow>❯</yellow> <b>npm run build</b>

  <dim>building for production…</dim>
  <green>✓</green> 214 modules transformed
  <green>✓</green> built in 1.42s

<yellow>❯</yellow> `);

export default async function ({ open, press, type, has, wait, focus, terminal, find }) {
  await wait(1000);
  await open(PANE);
  await wait(1600);
  has("Renew the library card");
  await press("cmd+k", 1200);
  await press("cmd+n", 500);
  await type("Bring back the drill", 500);
  await press("cmd+enter", 900);

  await press("cmd+f", 700);
  await type("lamp", 1000);
  await press("enter", 1500);
  has("Order a desk lamp");

  focus(terminal);
  await wait(900);
  await find();
  await wait(1700);
}
