// Turns the footage of one clip into a WebP that loops.
import { execFile, execFileSync, spawn } from "node:child_process";
import { mkdirSync, readdirSync, statSync } from "node:fs";
import { availableParallelism } from "node:os";
import { join } from "node:path";
import { promisify } from "node:util";
import { FPS, QUALITY, WINDOW, ZOOM } from "./values.mjs";

const run = promisify(execFile);
const W = WINDOW.width * 2;
const H = WINDOW.height * 2;
// Where macOS puts its badge on a window that is being filmed: over the three buttons.
const BUTTONS = { x: 16, y: 6, width: 172, height: 80 };

// `still` is a photo of the window without the badge. It gives the buttons and the round corners.
// `zoom` holds the seconds where it starts and ends, and the popup it goes to, in pixels.
export async function encode({ footage, still, seconds, zoom, dir, out }) {
  const frames = join(dir, "frames");
  const parts = join(dir, "parts");
  mkdirSync(frames);
  mkdirSync(parts);
  const buttons = join(dir, "buttons.png");
  execFileSync("magick", [still, "-crop", `${BUTTONS.width}x${BUTTONS.height}+${BUTTONS.x}+${BUTTONS.y}`, "+repage", buttons]);

  let perspective = "null";
  if (zoom) {
    const eased = (from) => `(st(0,clip((in/${FPS}-${from})/${ZOOM.seconds},0,1))*ld(0)*(3-2*ld(0)))`;
    // A tall popup stays in view as a whole.
    const most = Math.min(ZOOM.factor, (0.94 * H) / zoom.popup.height, (0.94 * W) / zoom.popup.width);
    const factor = `(1+${most - 1}*(${eased(zoom.from)}-${eased(zoom.to)}))`;
    // The point that stays where it is, so that the popup ends up in the middle or the edge in view.
    const still = (from, length, whole) => {
      const seen = whole / most;
      const start = Math.min(Math.max(from + length / 2 - seen / 2, 0), whole - seen);
      return start / (1 - 1 / most);
    };
    const [fixedX, fixedY] = [still(zoom.popup.x, zoom.popup.width, W), still(zoom.popup.y, zoom.popup.height, H)];
    const at = (middle, edge) => `'${middle}+(${edge}-${middle})/${factor}'`;
    const corners = [[0, 0], [W, 0], [0, H], [W, H]];
    const points = corners.map(([x, y], i) => `x${i}=${at(fixedX, x)}:y${i}=${at(fixedY, y)}`).join(":");
    perspective = `perspective=${points}:interpolation=cubic:sense=source:eval=frame`;
  }
  const graph = [
    `[0:v]fps=${FPS},format=gbrp[film]`,
    `[film][1:v]overlay=${BUTTONS.x}:${BUTTONS.y}:format=gbrp:shortest=1,${perspective},format=gbrap[picture]`,
    "[2:v]format=rgba,alphaextract[corners]",
    "[picture][corners]alphamerge=shortest=1,format=rgba[out]",
  ].join(";");
  const loop = (file) => ["-loop", "1", "-i", file];
  execFileSync(
    "ffmpeg",
    ["-v", "error", "-t", String(seconds), "-i", footage, ...loop(buttons), ...loop(still), "-filter_complex", graph]
      .concat(["-map", "[out]", "-compression_level", "1", join(frames, "%05d.png")]),
    { stdio: "inherit" },
  );
  const names = readdirSync(frames).sort();

  // The whole picture while the zoom moves, and otherwise only what differs from what is on screen.
  // img2webp leaves out pixels that changed a little, which shows as blocks in a soft shadow.
  const moves = (i) => zoom && [zoom.from, zoom.to].some((t) => i / FPS > t - 0.04 && i / FPS < t + ZOOM.seconds + 0.04);
  const shots = [];
  let screen;
  const look = (now, i) => {
    // Rex's own fades look the same with half of their frames.
    if (!moves(i) && !moves(i - 1) && shots.at(-1)?.i === i - 1) return;
    if (!screen || moves(i) || moves(i - 1)) {
      screen = Buffer.from(now);
      shots.push({ i, x: 0, y: 0, w: W, h: H });
      return;
    }
    let [left, right, top, bottom] = [W, -1, -1, -1];
    for (let y = 0; y < H; y++) {
      const row = y * W * 3;
      if (now.compare(screen, row, row + W * 3, row, row + W * 3) === 0) continue;
      if (top < 0) top = y;
      bottom = y;
      for (let x = 0; x < W; x++) {
        const k = row + x * 3;
        if (now[k] === screen[k] && now[k + 1] === screen[k + 1] && now[k + 2] === screen[k + 2]) continue;
        left = Math.min(left, x);
        right = Math.max(right, x);
      }
    }
    if (bottom < 0) return;
    // A frame of a WebP starts on an even pixel.
    const x = left & ~1;
    const y = top & ~1;
    screen = Buffer.from(now);
    shots.push({ i, x, y, w: right - x + 1, h: bottom - y + 1 });
  };
  const raw = spawn("ffmpeg", ["-v", "error", "-i", join(frames, "%05d.png"), "-f", "rawvideo", "-pix_fmt", "rgb24", "-"], {
    stdio: ["ignore", "pipe", "inherit"],
  });
  const frame = Buffer.alloc(W * H * 3);
  let filled = 0;
  let count = 0;
  for await (const chunk of raw.stdout) {
    for (let at = 0; at < chunk.length; ) {
      const size = Math.min(frame.length - filled, chunk.length - at);
      chunk.copy(frame, filled, at, at + size);
      filled += size;
      at += size;
      if (filled === frame.length) {
        look(frame, count++);
        filled = 0;
      }
    }
  }
  if (count !== names.length) throw new Error(`read ${count} of ${names.length} frames`);

  // What a lossy picture covered is drawn again by the first sharp one after it.
  let rough;
  shots.forEach((shot, k) => {
    if (rough) {
      const right = Math.max(shot.x + shot.w, rough.x + rough.w);
      const bottom = Math.max(shot.y + shot.h, rough.y + rough.h);
      shot.x = Math.min(shot.x, rough.x);
      shot.y = Math.min(shot.y, rough.y);
      shot.w = right - shot.x;
      shot.h = bottom - shot.y;
    }
    // Only a large picture is worth it, and a typed letter is not one.
    shot.lossy = shots[k + 1]?.i <= shot.i + 2 && shot.w * shot.h > 400000;
    rough = shot.lossy ? shot : undefined;
  });

  const waiting = shots.map((shot) => ({ ...shot, file: join(parts, `${shot.i}.webp`) }));
  const pictures = [...waiting];
  await Promise.all(
    Array.from({ length: availableParallelism() }, async () => {
      for (let shot = waiting.shift(); shot; shot = waiting.shift()) {
        const mode = shot.lossy ? ["-q", QUALITY, "-sharp_yuv"] : ["-near_lossless", 60, "-q", 90];
        const crop = ["-crop", shot.x, shot.y, shot.w, shot.h];
        await run("cwebp", ["-quiet", ...mode, "-m", 5, ...crop, join(frames, names[shot.i]), "-o", shot.file].map(String));
      }
    }),
  );
  const ms = (i) => Math.round((i * 1000) / FPS);
  const list = pictures.flatMap(({ file, i, x, y }, k) => {
    const lasts = ms(pictures[k + 1]?.i ?? names.length) - ms(i);
    return ["-frame", file, `+${lasts}+${x}+${y}+0-b`];
  });
  execFileSync("webpmux", [...list, "-loop", "0", "-bgcolor", "0,0,0,0", "-o", out], { stdio: ["ignore", "ignore", "pipe"] });
  console.log(`${out}: ${ms(names.length) / 1000} s, ${(statSync(out).size / 1e6).toFixed(1)} MB`);
}
