-- The Things block has the shortcuts of Things for Mac, and Rex uses some of the same keys. Each
-- one goes to the block while it has the focus, and does what it did before everywhere else:
-- what the config has bound to it so far, else what Rex does by default.
--
-- What a key does is an action here, not a function, wherever it can be. A function could only
-- reach the app through rex.client.perform, and the app refuses that until Remote Control is
-- turned on in its settings.
local M = {}

local DEFAULTS = {
	["cmd+k"] = { "session.switch" },
	["cmd+n"] = { "session.new" },
	["alt+cmd+n"] = { "session.new.on_host" },
	["shift+cmd+n"] = { "client.window.new" },
	["cmd+t"] = { "client.tab.new" },
	["shift+cmd+t"] = { "session.undo_close" },
	["cmd+d"] = { "pane.split.right" },
	["shift+cmd+d"] = { "pane.split.down" },
	["cmd+enter"] = { "pane.split.auto" },
	["shift+cmd+c"] = { "pane.copy_mode.enter" },
	["cmd+f"] = { "client.find.open" },
	["cmd+r"] = { "session.refresh" },
	["cmd+/"] = { "client.sidebar.toggle" },
	["cmd+1"] = { "client.tab.goto", { index = 1 } },
	["cmd+2"] = { "client.tab.goto", { index = 2 } },
	["cmd+3"] = { "client.tab.goto", { index = 3 } },
	["cmd+4"] = { "client.tab.goto", { index = 4 } },
	["cmd+5"] = { "client.tab.goto", { index = 5 } },
	["cmd+6"] = { "client.tab.goto", { index = 6 } },
	["cmd+up"] = { "client.prompt.previous", repeats = true },
	["cmd+down"] = { "client.prompt.next", repeats = true },
	["alt+cmd+up"] = { "pane.focus.up", repeats = true },
	["alt+cmd+down"] = { "pane.focus.down", repeats = true },
	["cmd+left"] = { "pane.send_key", { key = "ctrl+a" }, repeats = true },
	["cmd+right"] = { "pane.send_key", { key = "ctrl+e" }, repeats = true },
	["cmd+backspace"] = { "pane.send_key", { key = "ctrl+u" }, repeats = true },
	["alt+left"] = { "pane.send_key", { key = "alt+b" }, repeats = true },
	["alt+right"] = { "pane.send_key", { key = "alt+f" }, repeats = true },
}

-- Rex repeats an action for as long as its key is held only when the action says so.
local ONCE, HELD = "things_key", "things_key_held"

local PHYSICAL = { ["/"] = "slash", up = "arrow_up", down = "arrow_down", left = "arrow_left", right = "arrow_right" }

-- The modifiers, the key, and the name of its place on the keyboard.
local function parts(key)
	local mods, name = key:match("^(.+)%+(.+)$")
	return mods, name, PHYSICAL[name] or name:gsub("^%a$", "key_%0"):gsub("^%d$", "digit_%0")
end

-- The other way to write a key in the config, by its place: cmd+[Digit1] for cmd+1.
local function by_place(key)
	local mods, _, place = parts(key)
	return ("%s+[%s]"):format(mods, place:gsub("^%l", string.upper):gsub("_(%w)", string.upper))
end

-- The key as the app would have sent it to the block.
local function event(key)
	local mods, name, place = parts(key)
	return {
		type = "key",
		payload = {
			key = place,
			mods = (mods:gsub("cmd", "super")),
			consumed_mods = "",
			text = "",
			unshifted_codepoint = #name == 1 and name:byte() or 0,
			composing = false,
			action = "press",
		},
	}
end

local function has_focus(ctx, flavor)
	local listed = rex.call("session.list_blocks", { session_id = ctx.session_id }) or {}
	for _, block in ipairs(listed.blocks or {}) do
		if block.block_id == ctx.block_id then
			return block.flavor == flavor
		end
	end
	return false
end

local function check(result, err)
	if err ~= nil then
		error(err, 0)
	end
	return result
end

-- An action of the config has no dot in its name. Those of the app start with one of three words,
-- and those of a block with its creator, such as com.superlogical.terminal.clear. A client
-- ignores a queued action it does not have, and Rex for iOS lacks some.
local function run(ctx, action, args)
	if not action:find(".", 1, true) then
		return check(rex.invoke(action, args))
	elseif action:find("^client%.") or action:find("^pane%.") or action:find("^session%.") then
		rex.client.queue(action, args)
	else
		check(rex.call("client.action", {
			action = action,
			args = args,
			session_id = ctx.session_id,
			block_id = ctx.block_id,
			origin = "key",
		}))
	end
end

local outside = {}

local function define_actions(flavor)
	for name, repeats in pairs({ [ONCE] = false, [HELD] = true }) do
		rex.action({
			name = name,
			title = repeats and "Things: Held Shortcut" or "Things: Shortcut",
			description = "Bound by things.rex to the keys that Rex and Things share.",
			args = { key = "string" },
			repeats = repeats,
			run = function(ctx, args)
				local action = outside[args.key] or error("things: no shortcut " .. args.key, 0)
				if has_focus(ctx, flavor) then
					check(rex.call("block.event", {
						session_id = ctx.session_id,
						block_id = ctx.block_id,
						event = event(args.key),
					}))
				else
					return run(ctx, action[1], action[2])
				end
			end,
		})
	end
end

-- Rex asks every function on a key, the newest first, until one returns true. They all move into
-- one, so that none of them runs while the block has the focus.
local function join(functions, flavor)
	for _, binding in ipairs(functions) do
		rex.unbind(binding)
	end
	return function(ctx, ev)
		if has_focus(ctx, flavor) then
			return false
		end
		for i = #functions, 1, -1 do
			if functions[i].fn(ctx, ev) == true then
				return true
			end
		end
		return false
	end
end

function M.bind(flavor)
	define_actions(flavor)
	local bindings = rex.bindings()
	for key, default in pairs(DEFAULTS) do
		local newest, starts_sequence, functions, spellings = nil, false, {}, { [key] = true }
		-- Rex has its own tab shortcuts on the places of the digits, which are keys apart from these.
		if key:find("%d$") then
			spellings[by_place(key)] = true
		end
		for _, binding in ipairs(bindings) do
			local first, rest = binding.key:match("^([^>]+)(.*)$")
			if not binding.mode and (first == key or first == by_place(key)) then
				newest, starts_sequence = binding, rest ~= ""
				spellings[first] = true
				if binding.fn and not starts_sequence then
					functions[#functions + 1] = binding
				end
			end
		end

		local target, args = ONCE, { key = key }
		if not newest then
			outside[key] = default
			target = default.repeats and HELD or ONCE
		elseif starts_sequence or newest.action == ONCE or newest.action == HELD then
			-- A key starts a sequence or does something itself, never both, so it stays with the
			-- sequence. And one that is set up already stays as it is.
			target = nil
		elseif newest.fn then
			target, args = join(functions, flavor), nil
		else
			outside[key] = { newest.action, newest.args }
		end
		for spelling in pairs(target and spellings or {}) do
			rex.bind(spelling, target, args)
		end
	end
end

return M
