---
name: things-rex
description: Work with the user's to-dos in Things 3 for Mac, through the MCP server of Things. Use when the user asks to create, find, schedule, change, complete, delete or review to-dos, projects, areas, tags or checklists, or to keep the to-dos of the current work in Things. In the Rex terminal multiplexer it finds the project of the session, the list that things.rex shows.
compatibility: Requires a Mac with Things 3.26 or newer and its MCP server connected to the agent.
---

# Things

Reach Things only through its MCP server (`FindItems`, `CreateOrUpdateItems` and the other tools). When the tools are missing, tell the user to connect it: https://culturedcode.com/things/support/articles/8842121/. The Things database stays closed, since access from outside the app can damage it.

The list belongs to the user, who reads it and ticks things off by hand. Add what they would want to find there, in their words, and keep your own working steps out of it.

## The project of this session

Use this when `REX_BLOCK` is set and the to-dos belong to the work in this session. A to-do about something else, such as "buy milk", goes to the Inbox.

1. Get the name of the session:

   ```sh
   rex ls --json | jq -r --arg id "$(rex whoami --json | jq -r .session_id)" '.sessions[] | select(.session_id == $id) | .label'
   ```

2. Look for `list_detection` in the Rex config (`${XDG_CONFIG_HOME:-~/.config}/rex/init.lua`). A table there can give the session another project name. When it says `false` for the session, or `list_detection` itself is `false`, the user wants no project: use the Inbox and don't ask.
3. Find the open project whose title is exactly that name, with `FindItems`. The search also returns partial matches and trashed items, so compare the title and skip `trashed`.
4. Found: it is the project for this session's to-dos.
5. Not found: check whether the user has said no before:

   ```sh
   grep -qxF -- "$name" "${XDG_STATE_HOME:-$HOME/.local/state}/things.rex/no-project"
   ```

   A match means no: use the Inbox and don't bring it up. Without a match, ask once whether to create a project with that name, and say that things.rex then opens on it in this session.

   - **Yes**: create the project. It is found from then on.
   - **No**: remember it, and use the Inbox.

     ```sh
     dir="${XDG_STATE_HOME:-$HOME/.local/state}/things.rex"
     mkdir -p "$dir" && printf '%s\n' "$name" >> "$dir/no-project"
     ```

   - **Another project**: offer to add the pair to `list_detection` in the `setup()` call, so that things.rex opens on it too: `list_detection = { ["session name"] = "Project title" }`.

Ask only when there is a to-do to put there. When the user asks for a project later, a remembered no doesn't count: create it and take the line out of the file.

## New to-dos

- Write the title as a concrete next step. Keep the user's words when they want it noted as they said it.
- Make one to-do per action.
- Schedule it for Today, or give it a deadline, only when the user says so.
- Run `date` before you work out a date such as "next Tuesday".

## Change, complete or delete

1. Find the item and take its ID. When several match, show them and ask.
2. Preview a change to several items with `dryRun`.
3. Write with the ID, and only what the user asked for. Being asked to read a list is no permission to change it.
4. Check the answer. `effects` lists other items that changed too, and `moreEffects` counts the ones it leaves out. Tell the user about those.

- Complete a to-do when the user says it is done, or when you finished exactly that work and they agree.
- Before you delete a project, an area or a tag, run `DeleteItems` with `dryRun`, say what goes with it, and wait for a yes.
- `tags` and `checklist-items` replace what is there. `add-tags` and the attributes that append or prepend add to it.
- An existing to-do can't start or stop repeating. Create a new one with `repeat` and delete the old one.
- A new date on a repeating to-do changes all future copies. `CreateNextCopiesOfRepeatingItems` gives you the next copy to change alone.

things.rex shows a change within a few seconds, so there is nothing to reload.
