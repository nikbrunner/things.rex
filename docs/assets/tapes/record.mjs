// Records clips and screenshots: node docs/assets/tapes/record.mjs <dark|light> <name>...
// The names are those of the stories here: popup, pane, floating, shots.
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { setTimeout as sleep } from "node:timers/promises";
import { encode } from "./encode.mjs";
import { onStage, withTheme } from "./stage.mjs";
import { THEMES } from "./values.mjs";

const [scheme, ...names] = process.argv.slice(2);
if (!THEMES[scheme] || !names.length) throw new Error("usage: record.mjs <dark|light> <name>...");
const pictures = resolve(import.meta.dirname, "../readme");
const root = process.env.KEEP ?? mkdtempSync(join(tmpdir(), "things-rex-"));

// The popup inside its frame, with round corners.
function crop(photo, popup, out) {
  const [x, y, w, h] = [popup.x + 6, popup.y + 6, popup.width - 12, popup.height - 12].map(Math.round);
  const corners = ["(", "-size", `${w}x${h}`, "xc:black", "-fill", "white", "-draw", `roundrectangle 0,0 ${w - 1},${h - 1} 22,22`, ")"];
  const png = `${photo}.crop.png`;
  const mask = ["-alpha", "off", "-compose", "CopyOpacity", "-composite"];
  execFileSync("magick", [photo, "-crop", `${w}x${h}+${x}+${y}`, "+repage", ...corners, ...mask, png]);
  execFileSync("cwebp", ["-quiet", "-lossless", png, "-o", out]);
}

async function record(name) {
  const story = await import(`./${name}.mjs`);
  const dir = join(root, `${name}-${scheme}`);
  mkdirSync(dir, { recursive: true });
  const footage = join(dir, "footage.mov");
  const still = join(dir, "still.png");
  const sessions = [story, story.second].filter(Boolean).map(({ session, tab, program }) => ({ session, tab, command: program({ scheme }) }));
  return onStage({ sessions, dir }, async (stage) => {
    await sleep(2000);
    stage.raise();
    await sleep(500);
    if (story.isPhotos) {
      const shoot = (picture, popup) => {
        const photo = join(dir, `${picture}.png`);
        stage.photograph(photo);
        crop(photo, popup, join(pictures, `${picture}-${scheme}.webp`));
      };
      await story.default({ ...stage, wait: sleep, shoot });
      return null;
    }
    stage.photograph(still);
    const stop = await stage.film(footage);
    const start = Date.now();
    const now = () => (Date.now() - start) / 1000;
    const zoom = {};
    const on = { start: (popup) => Object.assign(zoom, { popup, from: now() - 0.1 }), stop: () => (zoom.to = now() + 0.1) };
    try {
      await story.default({ ...stage, wait: sleep, zoom: on });
    } catch (error) {
      if (stage.isOnStage()) stage.photograph(join(dir, "failed.png"));
      await stop();
      throw error;
    }
    const seconds = now();
    await sleep(300);
    await stop();
    return { footage, still, seconds, zoom: zoom.to ? zoom : null, dir, out: join(pictures, `${name}-${scheme}.webp`) };
  });
}

// A clip that fails is reported at the end, and the others go on.
const films = [];
const failed = [];
await withTheme(scheme, async () => {
  for (const name of names) {
    for (let tries = 1; ; tries++) {
      try {
        films.push(await record(name));
        break;
      } catch (error) {
        console.error(`${name} ${scheme}, try ${tries}: ${error.message.slice(0, 3000)}`);
        if (tries === 2) {
          failed.push(name);
          break;
        }
        rmSync(join(root, `${name}-${scheme}`), { recursive: true, force: true });
        await sleep(1500);
      }
    }
  }
});
for (const film of films.filter(Boolean)) await encode(film);
if (!process.env.KEEP) rmSync(root, { recursive: true });
if (failed.length) throw new Error(`not recorded: ${failed.join(", ")}`);
