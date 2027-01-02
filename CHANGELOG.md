# Changelog

## [0.7.0](https://github.com/nikbrunner/things.rex/compare/v0.6.7...v0.7.0) (2027-01-02)


### ⚠ BREAKING CHANGES

* things.rex requires Rex server 1.1.0-preview.5 or newer. Block shortcuts take priority over global bindings even when those bindings come after `setup()`.

### Features

* copy a to-do as Markdown or a Things link ([c1d1bbc](https://github.com/nikbrunner/things.rex/commit/c1d1bbc530d50de5d61b117c4804a54328c74fca))
* copy Things links as Markdown with the to-do title ([31f157b](https://github.com/nikbrunner/things.rex/commit/31f157b193a647a8eea804cc8a319857d20e3275))


### Refactors

* let Rex fit and draw footer hints ([f51c5ff](https://github.com/nikbrunner/things.rex/commit/f51c5fff97cc5ca4ff7115e07878ec3c4a408feb))
* let Rex route shortcuts by focus ([6996382](https://github.com/nikbrunner/things.rex/commit/6996382d60d2b0729f3960c301d08d2a98eaa7fc))

## [0.6.7](https://github.com/nikbrunner/things.rex/compare/v0.6.6...v0.6.7) (2026-12-24)

### Highlights

#### Share the list with your agent

The new `things-rex` skill lets a coding agent work with the same to-dos you see in things.rex. It finds the Things project of your Rex session, adds to-dos and ticks off what is done. When there is no project with that name, it asks once whether to create one.

```sh
npx skills add nikbrunner/things.rex --skill things-rex
```

The agent also needs the [MCP server](https://culturedcode.com/things/support/articles/8842121/) of Things.

To have an agent set up things.rex for you, paste the [setup prompt](https://github.com/nikbrunner/things.rex#with-your-agent) from the README.

#### No project for a session

`list_detection` takes `false` for a session. The popup then opens on the list you viewed last, and the agent doesn't ask for a project.

```lua
list_detection = { scratch = false }
```

### Features

* add a skill for coding agents ([6350ef5](https://github.com/nikbrunner/things.rex/commit/6350ef5f4f4597cfac621539f53bea1196c8cfb8))


### Documentation

* add a setup prompt for coding agents ([55e662a](https://github.com/nikbrunner/things.rex/commit/55e662ac1e50a388b241c1cfbfe9eb09639fc027))

## [0.6.6](https://github.com/nikbrunner/things.rex/compare/v0.6.5...v0.6.6) (2026-12-24)

### Highlights

- When Things refuses or gives no answer, the reason stays at the bottom until your to-dos load.
- With a Rex that is too old, the message names the version to update to: Rex for Mac 1.0.2.
- Shortcuts with shift, such as `⇧⌘D`, accept the way Rex server 1.1.0-preview.4 reports them. I have only tested that with simulated key presses.
- There is a [form for bug reports](https://github.com/nikbrunner/things.rex/issues/new?template=bug.yml), and the README says [where to look first](https://github.com/nikbrunner/things.rex#something-broken).

### Bug Fixes

* accept shortcuts with shift from newer Rex servers ([64ac2d5](https://github.com/nikbrunner/things.rex/commit/64ac2d5a1050d4540c4f7378a7b1473229ad5f90))
* keep the reason on screen while nothing loads ([00b9ad4](https://github.com/nikbrunner/things.rex/commit/00b9ad44da41cb4efa00392eeb208ee4e4f60897))
* name the versions of Rex and Things to update to ([edc8270](https://github.com/nikbrunner/things.rex/commit/edc8270abf2f3c5a8cfdb4a3dbb0a93e22fd7af0))


### Documentation

* say how to report a bug ([b5f76f0](https://github.com/nikbrunner/things.rex/commit/b5f76f065031de8beb4a5607b87d11aaf3695bce))

## 0.6.5 (2026-12-24)

### Highlights

The first release of things.rex: Things 3 for Mac inside Rex.

#### Your to-dos in a popup or a pane

Create, edit, schedule, tag, move and complete to-dos without leaving the terminal. An open to-do has its notes, checklist, tags and deadline, and Quick Find searches everything.

<!-- prettier-ignore -->
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/nikbrunner/things.rex/media/v0.6.5-popup-dark.webp">
  <img alt="things.rex opens in a popup over Neovim. A new to-do gets the title “Pick up the parcel” and moves to Monday, where Upcoming shows it. Another one moves down and is completed. Typing “soil” finds a to-do in another project, and esc closes the popup." src="https://raw.githubusercontent.com/nikbrunner/things.rex/media/v0.6.5-popup-light.webp">
</picture>

#### The shortcuts you know

`⌘N` in things.rex makes a new to-do. In the pane next to it, `⌘N` still opens a new Rex session. Each shared shortcut goes to the pane that has the focus.

#### A floating list for your project

A narrow popup stays in the corner while you work. It opens on the Things project named like your Rex session, and every session keeps its own list.

<!-- prettier-ignore -->
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/nikbrunner/things.rex/media/v0.6.5-floating-dark.webp">
  <img alt="A long narrow list floats over Neovim in the session skycast. After a line of code is written, its to-do is ticked off. The session inkwell has a list of its own, which gets a new to-do. Back in skycast the list is still open with the ticked to-do, and so is the one in inkwell." src="https://raw.githubusercontent.com/nikbrunner/things.rex/media/v0.6.5-floating-light.webp">
</picture>

#### Install

```sh
curl -fsSL https://raw.githubusercontent.com/nikbrunner/things.rex/main/install.sh | sh
```

You need Things 3.26, Rex for Mac 1.0.2-preview.1 and Rex server 1.1.0-preview.2, or newer.

#### Upgrading from an earlier checkout

`type` now says popup or pane, `placement` says where it opens, and the width and height moved into `size`.

```diff
-pane = { side = "left", width = 48 },
+pane = { placement = "left", size = { width = 48 } },
-rex.bind("alt+shift+cmd+t", "things", { placement = "pane", width = 60 })
+rex.bind("alt+shift+cmd+t", "things", { type = "pane", size = { width = 60 } })
```

### ⚠ BREAKING CHANGES

* placement = "pane" is now type = "pane", side is now placement, and width and height moved into size.

### Features

* add a demo with invented to-dos ([8dc6368](https://github.com/nikbrunner/things.rex/commit/8dc6368b3f742acc38d6208092d769fee169870d))
* add an installer ([28b222e](https://github.com/nikbrunner/things.rex/commit/28b222e4fe2662387be0caa30bb91eb1800e24e9))
* add the Things block ([9d8ff1d](https://github.com/nikbrunner/things.rex/commit/9d8ff1d550771089c04c7002973dd696d9a1aeac))
* install the latest release ([b438c35](https://github.com/nikbrunner/things.rex/commit/b438c35165d3fdb982b5e4377da648ce82e019c1))
* let the popup take columns and rows ([9062d40](https://github.com/nikbrunner/things.rex/commit/9062d405d56ea01cfc54affab090778a9e2b9398))
* mark to-dos of Today and This Evening in every list ([2a8148a](https://github.com/nikbrunner/things.rex/commit/2a8148a7e5cffbaeba3e3dbff014a8f729e83e45))
* open on the project named like the session ([7f35c92](https://github.com/nikbrunner/things.rex/commit/7f35c92a8b45e3c1c3eb7f82560ad93e5f8bcfc4))
* open Things in a popup or a pane ([fd80095](https://github.com/nikbrunner/things.rex/commit/fd80095afd9ffad6abac838d4698fc94de8ee55d))
* open Things with type, placement, margin and size ([ab60eb7](https://github.com/nikbrunner/things.rex/commit/ab60eb70628cf841d2a512f2932e63f17c03abf2))
* share shortcuts between Rex and the block ([39cd799](https://github.com/nikbrunner/things.rex/commit/39cd7996cb2688aacdf6f5589cf51dc64849cb63))
* show an open to-do like Things does ([60a7ef5](https://github.com/nikbrunner/things.rex/commit/60a7ef5309bb348b12e73f8bb91ea91c344f7d82))
* switch between popup sizes and panes with one key press ([a8a841d](https://github.com/nikbrunner/things.rex/commit/a8a841db666080a0a8cd7c1ac3940e3f518162df))


### Bug Fixes

* accept the options of a key without a warning ([95b4f3d](https://github.com/nikbrunner/things.rex/commit/95b4f3dde1726955b44023ea5a75b4dab5dcedb1))
* catch the tab shortcuts of Rex on the digit keys ([b8b9edd](https://github.com/nikbrunner/things.rex/commit/b8b9edd2837943a8edb278798b2952cf49e6205b))
* create a new to-do in the section of the selected one ([854a646](https://github.com/nikbrunner/things.rex/commit/854a6467747059863aa539abdd4b62e5590a69b8))
* delete a heading ([f62e6f3](https://github.com/nikbrunner/things.rex/commit/f62e6f3b0408b490e4e9cf59e706cf195f8f0f21))
* keep the keys of things.rex when the config binds them too ([0fced35](https://github.com/nikbrunner/things.rex/commit/0fced35c95df02553820a9d59c2ec4141ebe0bf6))
* keep the selected row readable in light themes ([e2bc589](https://github.com/nikbrunner/things.rex/commit/e2bc589f14d063bb972f60a89d38ce1d107c4c61))
* make light themes readable ([a80ae4a](https://github.com/nikbrunner/things.rex/commit/a80ae4a4d6bab4ad5c5776e32fb9925297cc96cc))
* select the next to-do when one leaves the list ([64ddb40](https://github.com/nikbrunner/things.rex/commit/64ddb40759a97f99234a208288d9cb2eba2dc653))


### Documentation

* add a placeholder README ([c9a4561](https://github.com/nikbrunner/things.rex/commit/c9a45614aa9af7b4cae95fead057c0ce70e0f14a))
* add the design notes and the frames ([82fb008](https://github.com/nikbrunner/things.rex/commit/82fb00856c9ec67f5f913e447631b8a7a45ba9d7))
* add the logo, the screenshots and a clip ([9f78a1a](https://github.com/nikbrunner/things.rex/commit/9f78a1a578fa5aa0606e1f3c61155e7f53e2388e))
* color the logo like Things and Rex ([4f6a786](https://github.com/nikbrunner/things.rex/commit/4f6a7868f9dcad03aea17fc1fec5f25dbabf50fa))
* explain the question Things asks on first use ([2e87144](https://github.com/nikbrunner/things.rex/commit/2e871446aac3149f141be6b62c1fbc54c4f427d7))
* move the demo to the development section ([dd548cb](https://github.com/nikbrunner/things.rex/commit/dd548cb147fe200b8dd6ef4e76cef36bc536bbdf))
* move the feature section above the key list ([cd6f450](https://github.com/nikbrunner/things.rex/commit/cd6f4502462362bd2ac891f8b39d3d1261ae9001))
* name the app shortcuts that win over the config ([14237d7](https://github.com/nikbrunner/things.rex/commit/14237d72d948c82f70f4710e8b569bf3f89903d5))
* say how setup() works with other bindings ([e4b98b9](https://github.com/nikbrunner/things.rex/commit/e4b98b923c274507f2f3dd2f2d9fa0225ec8e359))
* show the floating project list in a clip ([bdc8386](https://github.com/nikbrunner/things.rex/commit/bdc8386e3887fb887813000c0102519e03149411))
* show the real app in the README ([d651218](https://github.com/nikbrunner/things.rex/commit/d65121892964706b8840a4e70f04fd11b449060d))
* write the README ([4b801fa](https://github.com/nikbrunner/things.rex/commit/4b801fae0e673e715b225cb80913a737b984d8c2))


### Performance

* move to-dos on screen first and save once ([e11ea22](https://github.com/nikbrunner/things.rex/commit/e11ea22496ea987d7b47e35d14e535692177d986))
* read only the visible list after a change ([4108541](https://github.com/nikbrunner/things.rex/commit/41085413ecc39fad90af6a62693ea1f7c51fcd65))
