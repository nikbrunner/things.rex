-- The state of one block and everything it can do. `block.state` holds what survives a
-- plugin restart: the view, the selection, the open to-do, folded areas and the lists
-- viewed last. The rest is in memory and loads again when it is gone.
local Editor = require("things.editor")
local Store = require("things.store")
local demo = require("things.demo")
local lists = require("things.lists")
local pickers = require("things.pickers")
local rows = require("things.rows")

local POLL_SECONDS = 5
-- A load holds up the keys behind it, so it waits for a pause.
local QUIET_SECONDS = 1
local SAVE_SECONDS = 0.5
-- The pause after a change that the full load waits for.
local REFRESH_SECONDS = 0.3
local WALK_SECONDS = 0.12
local SEARCH_SECONDS = 0.25
local MESSAGE_SECONDS = 4
local MAX_PAUSE_SECONDS = 120
local READ_SECONDS = 1
local MAX_RECENT = 9
local LOGBOOK_STEP = 200
-- Lists where cmd+up and cmd+down show at once and are saved after a pause, besides projects and
-- areas. Upcoming can show a to-do twice.
local MOVABLE = { inbox = true, today = true, tomorrow = true, anytime = true, someday = true }
-- Lists that load by the page or show what is done or deleted. A change there loads everything.
local PAGED = { logbook = true, ["logged-projects"] = true, trash = true }

-- The list viewed last in each Rex session, for the next block that opens there.
-- shortcut: gone when the plugin restarts, write it to a file if that ever annoys.
local last_views = {}

local App = {}
App.__index = App

-- `is_demo` gives the block invented to-dos in place of those in Things.
function App.of(block, is_demo)
	local app = block.cache.app
	if app then
		return app
	end
	local state = block.state
	local is_new = not state.view
	state.view = state.view or not is_demo and last_views[block.options.session] or "today"
	state.focus = state.focus or "list"
	state.side = state.side or rows.view_key(state.view)
	state.folded = state.folded or {}
	state.recent = state.recent or {}
	app = setmetatable({
		block = block,
		state = state,
		is_demo = is_demo,
		store = Store.new({ session = is_demo and demo.new() or nil }),
		snapshots = {},
		history = {},
		rows = {},
		side = {},
		scroll = 0,
		side_scroll = 0,
		follow = true,
		list_width = 48,
		last_key = 0,
		last_delete = -math.huge,
		failures = 0,
		next_poll = 0,
	}, App)
	block.cache.app = app
	if state.open then
		app.editor = Editor.resume(app, state.open)
		app:keep()
		app:save_soon()
	end
	app:rebuild()
	block:after(0, function()
		if is_new then
			app:detect()
		end
		if app:load() then
			app:search_soon(QUIET_SECONDS)
		end
	end)
	block:every(POLL_SECONDS, function()
		app:poll()
	end)
	return app
end

-- One timer per name: a new one replaces the one that still waits. Rex can't cancel a
-- timer, so a replaced one finds that its turn is gone.
function App:after(name, seconds, fn)
	local turn = {}
	self[name] = turn
	self.block:after(seconds, function()
		if self[name] == turn then
			self[name] = nil
			fn()
			self.block:redraw()
		end
	end)
end

function App:cancel(name)
	self[name] = nil
end

function App:say(message, is_error)
	self.message = { text = message, is_error = is_error }
	self:after("message_timer", MESSAGE_SECONDS, function()
		self.message = nil
	end)
	self.block:redraw()
end

-- What the status line says in place of the keys. Text that is not saved stays there, and so does
-- the reason why nothing loads.
function App:notice()
	local editor = self.editor
	if self.message then
		return self.message
	elseif not (editor and editor.unsaved) then
		return self.failure and { text = self.failure, is_error = true }
	end
	local text = (editor.failed and "Not saved, esc discards it: " or "Not saved: ") .. editor.unsaved
	return { text = text, is_error = true }
end

function App:keep()
	self.state.open = self.editor and self.editor:kept() or nil
end

-- Things can take seconds to give no answer, and the keys wait for it. So each try after a
-- failure comes later than the one before.
function App:pause()
	self.failures = self.failures + 1
	return math.min(POLL_SECONDS * 2 ^ (self.failures - 1), MAX_PAUSE_SECONDS)
end

-- Loading

-- The cursor is the key of a row, or false when that row is gone: a command must not work on
-- the one that took its place. Only a list without a choice yet starts at its first to-do.
function App:rebuild()
	local state, today = self.state, self.store.today()
	local base = self.base or { projects = {}, areas = {}, sidebar = {} }
	if self.base then
		self.side = lists.sidebar(base, state.folded, today)
		for _, row in ipairs(self.side) do
			row.key = rows.view_key(row.view)
		end
	end
	-- Until its first load a list shows its title alone.
	local snapshot = self.snapshot
		or { view = state.view, items = {}, projects = base.projects, areas = base.areas, sidebar = {} }
	local list = rows.number(lists.build(snapshot, {
		today = today,
		show_logged = state.show_logged,
		show_later = state.show_later,
	}))

	local wanted = self.wanted or state.cursor
	if self.editor then
		self.editor:place(list)
		wanted = self.editor.key
	end
	local picked = {}
	for _, key in ipairs(state.picked or {}) do
		if rows.index(list, key) then
			picked[#picked + 1] = key
		end
	end
	state.picked = #picked > 1 and picked or nil
	if self.snapshot then
		local key = rows.same(list, wanted) or picked[#picked]
		if not key and (wanted == nil or self.fresh) then
			key = rows.first(list)
		end
		state.cursor = key or false
		self.ordinal = rows.ordinal(list, state.picked and state.picked[1] or key) or self.ordinal
	end
	self.rows = list
end

local function has_place(snapshot, view)
	if type(view) == "string" then
		return true
	elseif view.type == "tag" then
		return snapshot.tag ~= nil
	end
	return (view.type == "area" and snapshot.areas or snapshot.projects)[view.id] ~= nil
end

-- Whether a project, area or tag is gone. A load that fails for another reason, such as
-- Things not answering, says nothing about that.
function App:is_lost(view, snapshot)
	if snapshot or type(view) == "string" or view.type == "tag" or self.store.down then
		return snapshot and not has_place(snapshot, view)
	end
	local today = self.store:load("today")
	return today and not has_place(today, view)
end

-- Starts a new block on the project it was opened for, when Things has one of that name.
function App:detect()
	local name = self.block.options.project
	local project = name and self.store:find_project(name)
	if project then
		self.state.view = { type = "project", id = project.id }
		self.state.side = rows.view_key(self.state.view)
	end
end

function App:load(polled)
	self:cancel("walk_timer")
	self:cancel("refresh_timer")
	self.failures = polled and self.failures or 0
	local view = self.state.view
	local snapshot, err = self.store:load(view, self.limit)
	if self:is_lost(view, snapshot) then
		local place = self.history[#self.history]
		local before = place and type(place.view) == "string" and place.view
		view = before or "today"
		snapshot, err = self.store:load(view)
		if snapshot then
			self.history[#self.history] = not before and place or nil
			self.state.view, self.state.side, self.state.cursor = view, view, false
			self.ordinal, self.wanted, self.fresh = nil, nil, nil
			if not self.message then
				self:say("This list is no longer in Things", true)
			end
		end
	end
	if not snapshot then
		self.next_poll = rex.time.monotonic() + self:pause()
		self.failure = err
		self:say(err, true)
		return false
	end
	self.failure, self.failures, self.next_poll = nil, 0, 0
	if self.block.options.session and not self.is_demo then
		last_views[self.block.options.session] = view
	end
	self.snapshot, self.base = snapshot, snapshot
	self.snapshots[rows.view_key(view)] = snapshot
	if self.editor and self.store.edit ~= self.editor.edit then
		self.editor = nil
	elseif self.editor then
		self.editor:refresh()
	end
	self:rebuild()
	-- The rows that a new selection has to come into view with are here only now.
	if self.wanted then
		self.follow = true
	end
	self.wanted, self.fresh = nil, nil
	self:keep()
	self.block:redraw()
	return true
end

-- Shows what a change did. When Things just gave no answer, it would give none again.
function App:reload()
	if self.store.down then
		self.failures = 0
		self.next_poll = rex.time.monotonic() + self:pause()
	elseif self:load() then
		self:search_soon(QUIET_SECONDS)
	end
end

-- Runs a change to to-dos so that the store also reads the list on screen, in the same session.
-- That is much faster than a full load.
function App:peeking(change)
	local quick = self.snapshot and not self.editor and self.state.focus == "list" and not PAGED[self.state.view]
	for _, item in ipairs(quick and self:targets() or {}) do
		quick = quick and item.type == "to-do"
	end
	self.store.peek, self.store.seen = quick and self.state.view or nil, nil
	local result, err = change(self.store)
	self.store.peek = nil
	return result, err
end

-- Shows what the change saw and leaves the counts and progress to a full load after a pause.
-- Without that, or with a project it doesn't know yet, everything loads at once.
function App:refresh()
	local seen, snapshot = self.store.seen, self.snapshot
	self.store.seen = nil
	local fits = seen and rows.view_key(seen.view) == rows.view_key(self.state.view)
	for _, item in ipairs(fits and seen.items or {}) do
		local id = item.attributes["list-id"]
		fits = fits and (not id or snapshot.projects[id] or snapshot.areas[id])
	end
	if not fits then
		return self:reload()
	end
	local new = {}
	for key, value in pairs(snapshot) do
		new[key] = value
	end
	new.items, new.today, new.deadlines, new.headings = seen.items, seen.today, seen.deadlines, {}
	for _, item in ipairs(seen.items) do
		if item.type == "heading" then
			new.headings[item.id] = item
		end
	end
	self.snapshot, self.snapshots[rows.view_key(seen.view)] = new, new
	self:rebuild()
	self.wanted, self.fresh = nil, nil
	self.block:redraw()
	self:reload_soon()
end

function App:reload_soon()
	self:after("refresh_timer", REFRESH_SECONDS, function()
		local busy = self.overlay or self.save_timer or self.walk_timer or self.moving
		if busy or rex.time.monotonic() - self.last_key < REFRESH_SECONDS then
			self:reload_soon()
		else
			self:reload()
		end
	end)
end

function App:poll()
	local now = rex.time.monotonic()
	local quiet = now - self.last_key >= QUIET_SECONDS and now >= self.next_poll
	if quiet and not self.overlay and not self.save_timer and not self.walk_timer and not self.moving then
		self:load(true)
	end
end

-- Quick Find and the pickers search in this, which is loaded ahead and again when they open.
function App:search_soon(seconds)
	self:after("search_timer", seconds or (self.found and SEARCH_SECONDS or 0), function()
		if self.moving then
			self:search_soon(QUIET_SECONDS)
		elseif self.overlay or not self.store.down then
			self:load_search()
		end
	end)
end

function App:load_search()
	self:cancel("search_timer")
	local found, err = self.store:search()
	if not found then
		self:say(err, true)
		return
	end
	self.found = found
	if self.overlay and self.overlay.update then
		self.overlay:update(true)
	end
end

-- Projects, areas and headings by id, from everything loaded so far.
function App:index()
	local index = { projects = {}, areas = {}, headings = {} }
	for kind, map in pairs(index) do
		for _, item in ipairs(self.found and self.found[kind] or {}) do
			map[item.id] = item
		end
		for id, item in pairs(self.snapshot and self.snapshot[kind] or {}) do
			map[id] = item
		end
	end
	return index
end

-- Views

function App:sidebar_visible()
	return self.wide and not self.state.hidden
end

function App:visited(view)
	local key = rows.view_key(view)
	local recent = { view }
	for _, other in ipairs(self.state.recent) do
		if rows.view_key(other) ~= key and #recent < MAX_RECENT then
			recent[#recent + 1] = other
		end
	end
	self.state.recent = recent
end

-- Switches to a list with what is known of it. A key selects that row once it is there.
function App:show(view, key)
	if not self:leave() then
		return false
	end
	local state = self.state
	if rows.view_key(view) ~= rows.view_key(state.view) then
		self:visited(state.view)
		state.view, state.cursor, state.picked, state.anchor = view, nil, nil, nil
		state.show_logged = nil
		self.limit, self.ordinal, self.scroll, self.fresh = nil, nil, 0, not key
		self.snapshot = self.snapshots[rows.view_key(view)]
	elseif key then
		state.picked, state.anchor = nil, nil
	end
	state.side = rows.view_key(view)
	self.wanted, self.follow = key, true
	self:rebuild()
	return true
end

function App:go(view, key)
	local place = { view = self.state.view, cursor = self.state.cursor }
	if not self:show(view, key) then
		return false
	end
	if rows.view_key(place.view) ~= rows.view_key(view) then
		self.history[#self.history + 1] = place
	end
	self.state.focus = "list"
	self.block:redraw()
	return self:load()
end

function App:back()
	local place = self.history[#self.history]
	if place and self:show(place.view, place.cursor) then
		self.history[#self.history] = nil
		self.state.focus = "list"
		self:load()
	end
end

function App:side_row()
	local key = self.state.focus == "sidebar" and self.state.side or rows.view_key(self.state.view)
	local at = rows.index(self.side, key)
	return at and self.side[at], at
end

-- Beside the to-dos each list opens on the way; in the narrow pane only enter opens it.
function App:walk(delta)
	local _, at = self:side_row()
	local to = rows.step(self.side, at or (delta > 0 and 0 or #self.side + 1), delta)
	if not to then
		return
	end
	local row, state = self.side[to], self.state
	if state.focus == "sidebar" and not self:sidebar_visible() then
		state.side = row.key
		return
	end
	local place = { view = state.view, cursor = state.cursor }
	if self:show(row.view) then
		self.history[#self.history + 1] = place
		state.focus = self:sidebar_visible() and "sidebar" or "list"
		self:after("walk_timer", WALK_SECONDS, function()
			self:load()
		end)
	end
end

-- The list of a walk that is still on its way.
function App:settle()
	if self.walk_timer then
		self:load()
	end
end

function App:enter_list()
	local row = self:side_row()
	if self:sidebar_visible() then
		self.state.focus = "list"
	elseif row then
		self:go(row.view)
	end
end

function App:toggle_lists()
	if not self:leave() then
		return
	end
	local state = self.state
	if self.wide then
		state.hidden = not state.hidden or nil
		state.focus = "list"
	else
		state.focus = state.focus == "sidebar" and "list" or "sidebar"
		state.side = rows.view_key(state.view)
	end
end

function App:fold(folded)
	local row = self:side_row()
	if row and row.kind == "area" then
		self.state.folded[row.item.id] = folded or nil
		self:rebuild()
	end
end

function App:toggle_later()
	local state = self.state
	if state.show_later == false then
		state.show_later = nil
	else
		state.show_later = false
	end
	self:rebuild()
end

-- Selection

function App:row()
	local at = rows.index(self.rows, self.state.cursor)
	return at and self.rows[at], at
end

function App:is_selected(row)
	if not row.key then
		return false
	end
	for _, key in ipairs(self.state.picked or {}) do
		if key == row.key then
			return true
		end
	end
	return row.key == self.state.cursor
end

function App:select(key)
	local state = self.state
	state.cursor, state.picked, state.anchor = key, nil, nil
	self.ordinal, self.follow, self.wanted, self.fresh = rows.ordinal(self.rows, key), true, nil, nil
end

function App:select_items(items)
	for _, item in ipairs(items) do
		if rows.index(self.rows, item.id) then
			self:select(item.id)
			return
		end
	end
end

-- Selects a row. The one that ends a page loads the next, whose first row it selects.
function App:land(to)
	if self.rows[to].action == "page" and self:more("page") then
		to = rows.step(self.rows, to - 2, 1) or to - 2
	end
	self:select(self.rows[to].key)
end

function App:move(delta)
	local _, at = self:row()
	local to
	if at then
		to = rows.step(self.rows, at, delta)
	else
		to = rows.beside(self.rows, self.ordinal or 1, delta)
	end
	if to then
		self:land(to)
	elseif self.state.picked then
		self:select(self.state.cursor)
	end
end

function App:edge(delta)
	local to = rows.step(self.rows, delta > 0 and 0 or #self.rows + 1, delta)
	if to then
		self:land(to)
	end
end

function App:extend(delta)
	local state = self.state
	local _, at = self:row()
	if not at then
		return self:move(delta)
	end
	local to = rows.step(self.rows, at, delta)
	while to and not rows.is_item(self.rows[to]) do
		to = rows.step(self.rows, to, delta)
	end
	if to then
		local anchor = state.anchor or state.cursor
		local keys = rows.range(self.rows, anchor, self.rows[to].key)
		self:select(self.rows[to].key)
		state.anchor, state.picked = anchor, #keys > 1 and keys or nil
	end
end

function App:select_all()
	local keys = {}
	for _, row in ipairs(self.rows) do
		if rows.is_item(row) then
			keys[#keys + 1] = row.key
		end
	end
	if keys[1] then
		self:select(keys[#keys])
		self.state.anchor, self.state.picked = keys[1], #keys > 1 and keys or nil
		self.follow = false
	end
end

-- What a command works on: the open to-do, the list with the focus, or the selection.
function App:targets()
	if self.editor then
		return { self.editor.edit }
	elseif self.state.focus == "sidebar" then
		local row = self:side_row()
		return row and row.kind == "project" and { row.item } or {}
	end
	local items, seen = {}, {}
	for _, row in ipairs(self.rows) do
		if rows.is_item(row) and self:is_selected(row) and not seen[row.item.id] then
			seen[row.item.id] = true
			items[#items + 1] = row.item
		end
	end
	return items
end

-- The targets, with the open to-do closed. They are taken before that, since its row can be
-- gone afterwards.
function App:closed_targets()
	local items, editor = self:targets(), self.editor
	if not self:leave() then
		return {}
	elseif editor and not editor.edit.id then
		self:say("This to-do is still empty", true)
		return {}
	end
	return items
end

local function markdown(item, place)
	local a, parts, checklist, details = item.attributes, {}, {}, {}
	if a.title and a.title ~= "" then
		parts[#parts + 1] = "# " .. a.title
	end
	if a.notes and a.notes ~= "" then
		parts[#parts + 1] = a.notes
	end
	for i, row in ipairs(a["checklist-items"] or {}) do
		checklist[i] = (lists.is_done(row) and "- [x] " or "- [ ] ") .. (row.attributes.title or "")
	end
	if checklist[1] then
		parts[#parts + 1] = table.concat(checklist, "\n")
	end
	local function detail(label, value)
		if value and value ~= "" then
			details[#details + 1] = "- " .. label .. ": " .. value
		end
	end
	detail("Project", place and place.type == "project" and place.attributes.title)
	detail("Tags", table.concat(a.tags or {}, ", "))
	detail("When", a.when)
	detail("Deadline", a.deadline)
	detail(a.canceled and "Canceled" or "Completed", a["completion-date"])
	if details[1] then
		parts[#parts + 1] = table.concat(details, "\n")
	end
	return table.concat(parts, "\n\n")
end

function App:copy(as_link)
	local items = self:targets()
	if #items ~= 1 or items[1].type ~= "to-do" then
		return self:say("Select one to-do to copy", true)
	end
	local item = items[1]
	local text
	if as_link then
		if not item.id then
			return self:say("Things hasn’t saved this to-do yet", true)
		end
		local label = lists.title(item):gsub("[\\%[%]]", "\\%0")
		text = "[" .. label .. "](things:///show?id=" .. item.id .. ")"
	else
		if not self.editor then
			local err
			item, err = self.store:detail(item)
			if err then
				return self:say(err, true)
			end
		elseif not item:has_content() then
			return self:say("This to-do is still empty", true)
		end
		text = markdown(item, lists.place(self:index(), item))
	end
	local result, err = rex.exec({ "/usr/bin/pbcopy" }, { stdin = text, timeout = 5 })
	if not result then
		return self:say("Could not copy: " .. err, true)
	elseif not result.ok then
		return self:say("Could not copy: pbcopy exited with " .. result.code, true)
	end
	self:say(as_link and "Copied Things link" or "Copied to-do as Markdown")
end

-- Writing

-- Runs a change and loads what it did. `note` says what the list itself doesn't show.
function App:act(change, note)
	local last = self.store.last
	local below = self.state.focus == "list" and not self.editor and self:key_beside()
	local result, err = self:peeking(change)
	if self.editor then
		self.editor:refresh()
	end
	if not result then
		self:say(err, true)
	elseif self.store.last ~= last and self.store.last and not self.store.last.run then
		self:say(self.store.last.label)
	elseif note then
		self:say(note)
	end
	self:refresh()
	if below and not self.state.cursor and not self.editor and rows.index(self.rows, below) then
		self:select(below)
		self.landed = {}
	end
	return result
end

-- For a command on the targets, which does nothing without any.
function App:each(change, note)
	local items = self:targets()
	if items[1] then
		return self:act(function(store)
			return change(store, items)
		end, note)
	end
end

local function name_of(item)
	return "“" .. (item.attributes.title or "New To-Do") .. "”"
end

local function counted(count, one)
	return count .. " " .. one .. (count == 1 and "" or "s")
end

local function count_of(items)
	if #items == 1 then
		return name_of(items[1])
	end
	local projects = 0
	for _, item in ipairs(items) do
		projects = projects + (item.type == "project" and 1 or 0)
	end
	if projects == 0 or projects == #items then
		return counted(#items, projects == 0 and "to-do" or "project")
	end
	return counted(#items - projects, "to-do") .. " and " .. counted(projects, "project")
end

-- Things refuses to trash a repeating item, so its copy could not be undone either.
function App:refuses_repeating(items, what)
	for _, item in ipairs(items) do
		if item.attributes["repeat"] then
			self:say(name_of(item) .. " repeats. " .. what .. " it in Things.", true)
			return true
		end
	end
	return false
end

function App:finish(status)
	local items = self:closed_targets()
	local open, project = {}, nil
	for _, item in ipairs(items) do
		if not lists.is_done(item) then
			open[#open + 1] = item
			project = item.type == "project" and item or project
		end
	end
	if #items == 0 then
		return
	end
	local verb = #open == 0 and "reopen" or status
	local function run()
		return self:act(function(store)
			return store[verb](store, #open > 0 and open or items)
		end)
	end
	if not project then
		local mark = status == "complete" and "completed" or "canceled"
		local function show(done)
			for _, item in ipairs(open) do
				item.attributes[mark] = done
			end
			self:rebuild()
			self.block:redraw()
		end
		show(true)
		if not run() then
			show(nil)
		end
		return
	end
	self.overlay = pickers.confirm(self, {
		question = (status == "complete" and "Complete " or "Cancel ") .. count_of(open) .. "?",
		text = (#open == 1 and "Its open to-dos" or "The open to-dos of a project")
			.. " are "
			.. (status == "complete" and "completed" or "canceled")
			.. " with it, and a repeating one ends for good.",
		verb = status,
		run = run,
	})
end

-- Its to-dos stay in the project, so a heading without any goes right away.
function App:delete_heading(heading)
	local count = 0
	for _, item in ipairs(self.snapshot and self.snapshot.items or {}) do
		count = count + (item.attributes["heading-id"] == heading.id and 1 or 0)
	end
	local function run()
		self:act(function(store)
			return store:delete_heading(heading)
		end)
	end
	if count == 0 then
		return run()
	end
	self.overlay = pickers.confirm(self, {
		question = "Delete the heading “" .. (heading.attributes.title or "") .. "”?",
		text = (count == 1 and "Its to-do stays" or "Its " .. count .. " to-dos stay")
			.. " in the project. This cannot be undone.",
		verb = "delete",
		run = run,
	})
end

function App:delete()
	local row = self:row()
	if self.state.focus == "sidebar" then
		row = self:side_row()
		if row and row.kind == "area" then
			return self:delete_area(row.item)
		end
	elseif self.state.view == "trash" then
		return self:say("This is already in the Trash")
	elseif row and row.kind == "heading" then
		return self:delete_heading(row.item)
	end
	local items = self:targets()
	if not items[1] or self:refuses_repeating(items, "Delete") then
		return
	end
	local neighbour = self.state.focus == "sidebar" and self:side_neighbour()
	local below = not neighbour and self:key_beside()
	local function run()
		local done, err = self:peeking(function(store)
			return store:trash(items)
		end)
		if done and neighbour then
			self:show(neighbour)
			self.state.focus = "sidebar"
		elseif done then
			self.wanted = below
		end
		self:say(done and "Moved to the Trash" or err, not done)
		self:refresh()
	end
	if #items == 1 and items[1].type == "to-do" then
		return run()
	end
	self.overlay = pickers.confirm(self, {
		question = "Delete " .. count_of(items) .. "?",
		text = #items == 1 and "The project moves to the Trash with its to-dos." or "They move to the Trash.",
		verb = "delete",
		run = run,
	})
end

-- The to-do or project to select once the selected ones have left the list.
function App:key_beside()
	local _, at = self:row()
	for _, delta in ipairs({ 1, -1 }) do
		local to = at
		while to and (self:is_selected(self.rows[to]) or not rows.is_item(self.rows[to])) do
			to = rows.step(self.rows, to, delta)
		end
		if to then
			return self.rows[to].key
		end
	end
end

-- The list to show once this one is deleted. The projects of an area go with it.
function App:side_neighbour()
	local row, at = self:side_row()
	for _, delta in ipairs({ 1, -1 }) do
		local to = rows.step(self.side, at, delta)
		while to and self.side[to].item and self.side[to].item.attributes["area-id"] == row.item.id do
			to = rows.step(self.side, to, delta)
		end
		if to then
			return self.side[to].view
		end
	end
end

function App:delete_area(area)
	local preview, err = self.store:preview_area_deletion(area.id)
	if not preview then
		return self:say(err, true)
	end
	local parts = {}
	if preview.projects > 0 then
		parts[#parts + 1] = counted(preview.projects, "project")
	end
	if preview.todos > 0 then
		parts[#parts + 1] = counted(preview.todos, "to-do")
	end
	local contents = "The to-dos and projects contained within it will also be deleted: "
		.. table.concat(parts, ", ")
		.. ". "
	local neighbour = self:side_neighbour()
	self.overlay = pickers.confirm(self, {
		question = "Delete the area “" .. (area.attributes.title or "") .. "”?",
		text = (#parts > 0 and contents or "") .. "This cannot be undone.",
		verb = "delete",
		run = function()
			local done, delete_error = self.store:delete_area(area.id)
			if done then
				self:show(neighbour)
				self.state.focus = "sidebar"
			end
			self:say(done and "Deleted the area" or delete_error, not done)
			self:reload()
		end,
	})
end

-- Undoes the last change, or brings the last undo back. The store keeps one of the two.
function App:turn(direction)
	local last = self.store.last
	local redo = last and last.redo or false
	if redo ~= (direction == "redo") then
		return self:say("Nothing to " .. direction, true)
	end
	local items, note = self.store:undo()
	if items then
		self:say((redo and "Redone: " or "Undone: ") .. last.label .. (note and ". " .. note or ""))
	else
		self:say(note, true)
	end
	self:reload()
	if items then
		self:select_items(items)
	end
end

function App:reorder(position)
	if self.state.focus == "sidebar" then
		local row = self:side_row()
		if row and row.item then
			self:act(function(store)
				return store:reorder({ row.item }, position, "sidebar")
			end)
		end
		return
	end
	local row = self:row()
	local items = row and row.kind == "heading" and { row.item } or self:targets()
	if not items[1] then
		return
	elseif self:can_move(items, position) then
		return self:move_items(items, position)
	end
	self:act(function(store)
		return store:reorder(items, position, self.state.view)
	end)
end

function App:can_move(items, position)
	local view = self.state.view
	local listed = MOVABLE[view] or type(view) == "table" and view.type ~= "tag"
	local can = listed and self.snapshot and not self.editor and (position == "up" or position == "down")
	for _, item in ipairs(items) do
		can = can and item.type == "to-do"
	end
	return can
end

-- Moves to-dos on screen only, since a held key repeats faster than Things answers. `moving` is
-- what is still to save: the snapshot from before, the items and where they go.
function App:move_items(items, position)
	local view, snapshot = self.state.view, self.snapshot
	local entries, target, err = self.store:shifted(view, snapshot.items, items, position)
	if err then
		return self:say(err, true)
	elseif entries then
		local new = {}
		for key, value in pairs(snapshot) do
			new[key] = value
		end
		new.items, self.snapshot = entries, new
		self.moving = self.moving or { before = snapshot, view = view, items = items }
		self.moving.target = target
		self:rebuild()
	end
	if self.moving then
		self:after("move_timer", REFRESH_SECONDS, function()
			self:finish_move()
		end)
	end
end

-- Saves a move, and false when that failed. Every other key and a click come after it.
function App:finish_move()
	local moving = self:take_move()
	if not moving then
		return true
	end
	return self:act(function(store)
		local moved, err = store:reorder(moving.items, moving.target, moving.view)
		if not moved then
			self.snapshot = moving.before
			self:rebuild()
		end
		return moved, err
	end) ~= nil
end

-- The move that is still to save, or nil when the to-dos are back where they were.
function App:take_move()
	local moving = self.moving
	self.moving = nil
	self:cancel("move_timer")
	for i, item in ipairs(moving and moving.before.items or {}) do
		if item.id ~= self.snapshot.items[i].id then
			return moving
		end
	end
end

function App:cancel_move()
	self.snapshot = self.moving.before
	self.moving = nil
	self:cancel("move_timer")
	self:rebuild()
	self:say("Undone: Reorder")
end

-- The block closes: what is not saved yet is saved now.
function App:close()
	local moving = self:take_move()
	if moving then
		self.store:reorder(moving.items, moving.target, moving.view)
	end
	if self.editor then
		self.store:flush(self.editor.edit)
	end
end

function App:duplicate()
	if self:refuses_repeating(self:targets(), "Duplicate") then
		return
	end
	local items = self:closed_targets()
	local copies = items[1] and self:act(function(store)
		return store:duplicate(items)
	end)
	if copies then
		self:select_items(copies)
	end
end

function App:new_project()
	if not self:leave() then
		return
	end
	local side = self:side_row()
	local item = side and side.item
	local area = item and (item.type == "area" and item.id or item.attributes["area-id"])
	self.overlay = pickers.prompt(self, "New Project", "", function(title)
		local project = self:act(function(store)
			return store:create_project({ title = title, ["area-id"] = area })
		end)
		if project then
			self:go({ type = "project", id = project.id })
		end
	end)
end

function App:new_heading()
	local view = self.state.view
	if type(view) ~= "table" or view.type ~= "project" then
		return self:say("Headings are for projects", true)
	end
	local _, at = self:row()
	local above
	for i = at or 0, 1, -1 do
		above = above or self.rows[i].kind == "heading" and self.rows[i].item
	end
	if not self:leave() then
		return
	end
	self.overlay = pickers.prompt(self, "New Heading", "", function(title)
		local heading = self:act(function(store)
			return store:create_heading(view.id, title, above)
		end)
		if heading then
			self:select_items({ heading })
		end
	end)
end

function App:rename(item)
	self.overlay = pickers.prompt(self, "Heading", item.attributes.title or "", function(title)
		self:act(function(store)
			return store:update({ item }, { title = title })
		end)
	end)
end

-- The open to-do

function App:save_soon()
	-- The next try of a save that failed takes along what is typed until then.
	if not (self.editor.unsaved and self.save_timer) then
		self:save_after(SAVE_SECONDS)
	end
end

function App:save_after(seconds)
	self:after("save_timer", seconds, function()
		if self.editor then
			self:save()
		end
	end)
end

function App:save()
	local editor = self.editor
	local ok, err = self.store:flush(editor.edit)
	-- The store brings the checklist up to date before it saves, also when that fails.
	editor:refresh()
	if ok then
		editor.unsaved, editor.failed, self.failures = nil, nil, 0
	else
		editor.unsaved = err
		self:save_after(self:pause())
	end
	self:keep()
	return ok
end

-- Closes the open to-do. A save that fails keeps it open with its text, until `give_up`
-- comes once the warning could be read. A key that waited behind the save comes right after it.
function App:leave(give_up)
	local editor = self.editor
	if not editor then
		return true
	end
	local warned = editor.failed and self.last_key - editor.failed >= READ_SECONDS
	if give_up and editor.failed and not warned then
		return false
	end
	self:cancel("save_timer")
	local edit = editor.edit
	local ok = self:save()
	if not ok and not (give_up and warned) then
		editor.failed, self.message = rex.time.monotonic(), nil
		return false
	end
	self:cancel("save_timer")
	self.store:discard(edit)
	self.editor = nil
	self:keep()
	self.wanted = editor.key ~= "new" and editor.key or edit.id or editor.back
	local listed = not edit.id
	for _, item in ipairs(self.snapshot and self.snapshot.items or {}) do
		if item.id == edit.id then
			listed = true
			item.attributes = ok and edit.attributes or item.attributes
		end
	end
	self:rebuild()
	-- The rows need a new to-do before the next command works on them.
	if listed then
		self.wanted = nil
	else
		self:reload()
	end
	return true
end

function App:close_todo(give_up)
	if self:leave(give_up) then
		self.block:redraw()
		self:reload()
	end
end

function App:open_row()
	local row = self:row()
	if not row then
		return
	elseif row.kind == "todo" then
		return self:open(row)
	elseif row.kind == "heading" then
		return self:rename(row.item)
	elseif row.kind == "more" then
		return self:more(row.action)
	elseif row.item.attributes.trashed then
		return self:say("This project is in the Trash", true)
	end
	self:go(row.view)
end

function App:open(row)
	if not self:leave() then
		return
	end
	local edit, err = self.store:open(row.item)
	if not edit then
		return self:say(err, true)
	end
	self:select(row.key)
	self.editor = Editor.new(self, edit, row.key)
	self:rebuild()
	if err then
		self:say(err, true)
	end
end

function App:into_project()
	local row = self:row()
	if self.state.focus == "sidebar" then
		self:enter_list()
	elseif row and row.kind == "project" then
		self:open_row()
	end
end

function App:more(action)
	local state = self.state
	if action == "logged" then
		state.show_logged = not state.show_logged or nil
	elseif action == "later" then
		state.show_later = nil
	else
		self.limit = #self.snapshot.items + 1
		return self:load()
	end
	self:rebuild()
	if not self:row() then
		self:move(1)
	end
end

-- Things adds to the top of a built-in list, and in a project or area below the to-dos
-- that have no heading.
function App:last_loose()
	local view, last = self.state.view, nil
	if type(view) == "string" or view.type == "tag" then
		return nil
	end
	for _, row in ipairs(self.rows) do
		if row.kind == "heading" or row.kind == "more" then
			break
		elseif row.kind == "todo" and not self.store:is_later(row.item) then
			last = row
		end
	end
	return last
end

-- A new to-do below the selected one, in its section. Without a selection, or from the sidebar, it
-- goes below the last loose one.
function App:new_todo()
	if not self:leave() then
		return
	end
	local row = self.state.focus == "list" and self:row() or self:last_loose()
	local after = row and row.item
	local view = self.state.view
	local edit, err = self.store:new_todo(view, after, row and row.day)
	if not edit then
		return self:say(err, true)
	end
	if type(view) == "table" and view.type == "tag" and self.snapshot and self.snapshot.tag then
		edit:set("tags", { self.snapshot.tag.attributes.title })
	end
	self.state.focus = "list"
	self.editor = Editor.new(self, edit, nil, after and row.key)
	self.editor.back = self.state.cursor
	self:select("new")
	self:rebuild()
end

function App:checklist()
	if not self.editor then
		local row = self:row()
		if self.state.focus == "sidebar" or not row or row.kind ~= "todo" then
			return
		end
		self:open(row)
	end
	if self.editor then
		self.editor:start_checklist()
	end
end

-- Goes to the list an item is in, with the item selected.
function App:reveal(item, logged)
	local view = rows.home(item, self:index(), self.store.today(), logged)
	if not self:go(view, item.id) then
		return
	end
	local function there()
		return rows.index(self.rows, item.id)
	end
	if not there() and self.state.show_later == false then
		self.state.show_later = nil
	end
	if not there() and type(view) == "table" and lists.is_done(item) then
		self.state.show_logged = true
	end
	self.wanted = item.id
	self:rebuild()
	while not there() and view == "logbook" and self.snapshot.more do
		self.limit, self.wanted = #self.snapshot.items + LOGBOOK_STEP, item.id
		if not self:load() then
			break
		end
	end
	self.wanted = nil
	self.follow = true
	if not there() then
		self:say(name_of(item) .. " is not in this list", true)
	end
end

function App:reveal_selected()
	local view = self.state.view
	local item = self:closed_targets()[1]
	if item then
		self:reveal(item, view == "logbook" or view == "logged-projects")
	end
end

-- Closing

function App:escape()
	if self.editor then
		return self:close_todo(true)
	elseif self.state.picked then
		return self:select(self.state.cursor)
	elseif self.state.focus == "sidebar" and not self:sidebar_visible() then
		self.state.focus = "list"
	elseif self.block.options.mode == "popup" then
		self.block:close()
	end
end

-- Mouse

function App:mouse(event)
	local at_side = self:sidebar_visible() and event.x <= self.side_width
	if event.kind == "wheel" and not self.overlay then
		local name = (at_side or self.state.focus == "sidebar" and not self:sidebar_visible()) and "side_scroll"
			or "scroll"
		self[name] = math.max(0, self[name] + math.floor((event.dy or 0) * 3 + 0.5))
		self.follow = false
		return
	end
	if event.kind ~= "press" or event.button ~= "left" or self.overlay or not self:finish_move() then
		return
	end
	local hit = self.hits[at_side and "side" or "list"][event.y]
	if not hit or hit.kind == "open" or not hit.selectable or not self:leave() then
		return
	end
	-- An icon is on columns 3 and 4.
	local column = event.x - (at_side and 0 or self.list_x)
	local on_icon = column >= 2 and column <= 5
	if hit.kind == "area" and on_icon then
		self.state.side, self.state.focus = hit.key, "sidebar"
		self:fold(not hit.folded)
	elseif hit.kind == "list" or hit.view and (at_side or self.state.focus == "sidebar") then
		self:go(hit.view)
	else
		self.state.focus = "list"
		self:select(hit.key)
		if hit.kind == "more" then
			self:more(hit.action)
		elseif hit.kind == "todo" and on_icon then
			self:finish("complete")
		end
	end
	self.follow = false
end

return App
