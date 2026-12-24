---
name: repo-media
description:
  "Record the clips and screenshots of things.rex in the real Rex app, on invented to-dos. Use it to
  add or change a picture in the README or the release notes, and to record one again after the
  interface it shows has changed."
---

# Clips and screenshots of things.rex

Every picture is the real Rex app with things.rex in its demo (`rex do things demo=true`). One
command records any number of them in one theme:

```sh
node docs/assets/tapes/record.mjs <dark|light> popup pane floating shots
```

It opens a session and a window of its own, plays the story, films that window only, closes both and
writes to `docs/assets/readme/`, which Git ignores: the pictures live on the branch `media`, so an
install stays small. For the other scheme it switches Rex, and afterwards puts back the theme that
was there.

## Before you record

Ask the user first, since this happens in the Rex they work in.

- Remote Control is on in Rex, under Settings → General → Client Info. The user switches it on.
- The Mac is awake and unlocked, and the user leaves it alone until the last recording is done. A
  click elsewhere takes the focus from the demo window, which shows in the picture.
- `light` turns every Rex window light until the films are done.
- Rex runs the working tree: `rex config check`, then `rex config reload`.

## The look

The numbers live in `docs/assets/tapes/values.mjs`. These are the reasons behind them:

- **Theme:** Black Atom JPN Sanshoku, always as a pair, `<name>-dark` and `<name>-light`. The README
  shows the pair in a `<picture>`.
- **Window:** 1600 × 1000 points, filmed at 3200 × 2000 pixels. The large popup takes half its width
  and height and still has room for the sidebar.
- **Floating list:** long and narrow, filled almost to the bottom. Its size is the one in the README
  example, so both change together.
- **Zoom:** one slow move onto the popup while a to-do is typed, and back.
- **Screenshots:** the popup alone. GitHub shows a README about 840 pixels wide, so these are where
  the text can be read without opening the picture.
- **Length:** at most 20 seconds. A state holds about a second.
- **People first:** things.rex is a checklist for a human. A story shows a person at work, with
  invented coding projects and no agent.
- **Size:** at most 10 MB. Moving pictures are compressed, and still ones are nearly lossless.

## The files

All in `docs/assets/tapes/`:

| File           | Holds                                                                                               |
| -------------- | --------------------------------------------------------------------------------------------------- |
| `<name>.mjs`   | One story: its session, the program behind things.rex and the keys. `floating.mjs` has two sessions |
| `programs.mjs` | Neovim, and a shell with invented output                                                            |
| `projects/`    | The code of the two invented projects                                                               |
| `values.mjs`   | Theme, sizes, zoom and quality                                                                      |
| `stage.mjs`    | The session, the window, the keys and the theme switch                                              |
| `window.swift` | The camera                                                                                          |
| `encode.mjs`   | Footage to WebP, with the zoom                                                                      |
| `publish.sh`   | Puts the pictures on the branch `media`                                                             |

The invented to-dos are in `lua/things/demo.lua`, and users see them too.

## Record a clip

1. Write or change the story; `popup.mjs` is the model. `press` and `type` send keys and then wait,
   and `has` stops the recording when a text is missing on screen.
2. Record it with `KEEP=<dir>` in the environment, which keeps the footage and every frame. That is
   about 1 GB per clip, so delete it afterwards.
3. Look at frames from the whole clip, in both themes. The clip is done when each step of the story
   is there and nothing in the window is private: no other session, no message of Rex, no real
   to-do.
4. Put the pair on the branch `media` with `sh docs/assets/tapes/publish.sh`. Pushing it needs the
   user's yes, and it replaces the pictures that readers see within minutes.
5. Link the pair in the README by its `raw.githubusercontent.com` address, with an `alt` text that
   tells the story.

## Good to know

- A story shows only shortcuts that stay inside the demo window. Outside things.rex, `⌘K` lists all
  sessions of the user and `⌘N` creates one.
- An action that a script performs in the app shows a note on screen, so `find` uses the menu.
- macOS puts a badge over the window buttons while it films. `encode.mjs` covers it with the buttons
  from a photo.
- `img2webp` leaves out pixels that changed a little, which shows as blocks in a soft shadow. That
  is why `encode.mjs` puts the WebP together itself.
- Dates count from today, so a clip that shows weekdays looks different on another day.
