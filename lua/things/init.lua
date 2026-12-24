-- Things 3 for Mac in a Rex popup or pane.
--
--   require("things").setup({
--   	popup = { placement = "center", margin = { x = 2, y = 1 }, size = { width = 0.8, height = 0.85 } },
--   	pane = { placement = "right", size = { width = 48 } },
--   })
--   rex.bind("alt+cmd+t", "things")
--   rex.bind("alt+shift+cmd+t", "things", { type = "pane", size = { width = 60 } })
--
-- A key's arguments win over setup's options, and those over the defaults, which are the values
-- above.
--   type       "popup" | "pane", for a key or `rex do things` only
--   placement  popup: "center", a side such as "right" or a corner such as "bottom_right"
--              pane: "left" or "right"
--   margin     popup only: the space to the edges that its placement touches. Whole numbers are
--              columns and rows, numbers below 1 fractions of the window
--   size       above 1 columns and rows. For a popup a number up to 1 is a fraction of the window,
--              for a pane one below 1 a fraction of the pane it splits
--   keys       false leaves every key alone, see shortcuts.lua
--   single     how many stay open in a tab, for setup() only: "popup" (the default) is one popup and
--              a pane beside it, "all" one popup or pane, false one popup for each set of options
--              and a pane
--
-- list_detection says which project opens first, see README.md. It is for setup() only.
--   true      the project named like the Rex session (the default)
--   false     none, only the list viewed last
--   a table   project names by session name, or a function(ctx) that returns one. Sessions that
--             are not in it look for a project of their own name
--
-- Rex and Things share some shortcuts. setup() hands them to the block while it has the focus, and
-- everywhere else each one keeps what your config has bound to it before the call. So:
--   - your own bindings come first, then setup()
--   - a binding after setup() takes its key over everywhere, in the block too, unless it opens Things
--   - rex.unbind for a shared key goes after setup(), which cannot see an earlier one
local shortcuts = require("things.shortcuts")

local M = {}

local FLAVOR, DEMO = "nikbrunner.things.app", "nikbrunner.things.demo"
local TERMINAL = "com.superlogical.terminal"
local NEEDS_PLUGINS = "things: this Rex cannot run block plugins, update Rex for Mac to 1.0.2 or newer"

-- What the border, header and padding of a pane or popup take from its cells.
-- shortcut: measured with one set of Rex settings, read it from Rex if it ever reports it.
local FRAME = { columns = 6, rows = 2 }

local function is_size(value)
	return type(value) == "number" and value > 0
end

local function one_of(...)
	local names = {}
	for _, name in ipairs({ ... }) do
		names[name] = true
	end
	return function(value)
		return names[value] or false
	end
end

local DEFAULTS = {
	popup = { placement = "center", margin = { x = 2, y = 1 }, size = { width = 0.8, height = 0.85 } },
	pane = { placement = "right", size = { width = 48 } },
}
local MARGIN = {
	function(value)
		return type(value) == "number" and value >= 0
	end,
	"0 or more cells, or a fraction of the window below 1",
}
-- A rule is a check and what it asks for, or a table of rules.
local RULES = {
	popup = {
		placement = {
			one_of("center", "top", "bottom", "left", "right", "top_left", "top_right", "bottom_left", "bottom_right"),
			'"center", a side such as "right" or a corner such as "bottom_right"',
		},
		margin = { x = MARGIN, y = MARGIN },
		size = {
			width = { is_size, "a number of columns, or a fraction of the window up to 1" },
			height = { is_size, "a number of rows, or a fraction of the window up to 1" },
		},
	},
	pane = {
		placement = { one_of("left", "right"), '"left" or "right"' },
		size = {
			width = {
				function(value)
					return is_size(value) and value ~= 1
				end,
				"a number of columns, or a fraction below 1",
			},
		},
	},
}
local RENAMED = { side = "placement", width = "size.width", height = "size.height" }

local function merge(path, rules, base, over)
	if type(over) ~= "table" then
		error(("things: %s must be a table, not %s"):format(path, tostring(over)), 0)
	end
	local result = {}
	for name, value in pairs(base) do
		result[name] = value
	end
	for name, value in pairs(over) do
		local rule = rules[name]
		if not rule then
			local hint = rules.size and RENAMED[name]
			error(("things: %s has no option %q%s"):format(path, tostring(name), hint and ", use " .. hint or ""), 0)
		elseif not rule[1] then
			value = merge(path .. "." .. name, rule, base[name], value)
		elseif not rule[1](value) then
			error(("things: %s.%s must be %s, not %s"):format(path, name, rule[2], tostring(value)), 0)
		end
		result[name] = value
	end
	return result
end

local function call(method, args)
	local result, err = rex.session[method](args)
	if err ~= nil then
		error("things: " .. tostring(err), 0)
	end
	return result
end

local function open_window()
	local view = call("view", {})
	for _, window in ipairs(view.windows or {}) do
		if window.window_id == view.active_window_id then
			return window
		end
	end
	error("things: this session has no tab to open in", 0)
end

-- `accepts` can turn a layer down by its id.
local function find(window, flavor, kind, accepts)
	for _, layer in ipairs(window.layers or {}) do
		for _, block in ipairs(layer.kind == kind and layer.blocks or {}) do
			if block.flavor == flavor and (not accepts or accepts(layer.layer_id)) then
				return block.block_id, layer.layer_id, #layer.blocks
			end
		end
	end
end

-- The project to look for: what the user names for the session, or the session's own name.
local function project_name(ctx, detection, session)
	if not detection then
		return nil
	end
	local names = detection
	if type(detection) == "function" then
		names = detection(ctx)
		if names ~= nil and type(names) ~= "table" then
			error(("things: list_detection must return a table, not %s"):format(tostring(names)), 0)
		end
	end
	names = type(names) == "table" and names or {}
	if names[session] == false then
		return nil
	end
	return names[session] or session ~= "" and session or nil
end

local function layout(ctx, flavor, mode, detection)
	local view = call("view", {})
	return rex.layout.block({
		flavor = flavor,
		label = "Things",
		options = {
			mode = mode,
			session = view.session_id,
			project = project_name(ctx, detection, view.label or ""),
		},
	})
end

local function rect_of(node, block_id)
	if not node or node.block_id == block_id then
		return node and node.rect
	end
	local split = node.split or {}
	return rect_of(split.before, block_id) or rect_of(split.after, block_id)
end

-- The cells of the whole window, worked out from a terminal in it and the share it has.
local function window_cells(window)
	for _, layer in ipairs(window.layers or {}) do
		for _, block in ipairs(layer.kind == "tiled" and layer.blocks or {}) do
			local id = block.block_id
			local is_zoomed = id == window.tiled_zoomed_block_id or id == window.zoomed_block_id
			local rect = is_zoomed and { 0, 0, 1, 1 } or rect_of(layer.layout, id)
			local size = rect and rex.block.call(TERMINAL, "size", { block_id = id })
			if size and (size.columns or 0) > 0 and (size.rows or 0) > 0 then
				return {
					columns = (size.columns + FRAME.columns) / rect[3],
					rows = (size.rows + FRAME.rows) / rect[4],
				}
			end
		end
	end
end

-- A popup's width or height as the fraction of the window that Rex wants.
local function fraction(value, cells, unit, fallback)
	if value <= 1 then
		return value
	end
	return cells and math.min((value + FRAME[unit]) / cells[unit], 1) or fallback
end

-- Where a popup starts on one axis, for a placement that names `first`, `last` or neither edge.
local function start_of(placement, first, last, length, margin)
	if placement:find(first, 1, true) then
		return math.min(margin, 1 - length)
	elseif placement:find(last, 1, true) then
		return math.max(1 - length - margin, 0)
	end
	return (1 - length) / 2
end

local function bounds_of(window, options)
	local cells, placement, default = window_cells(window), options.placement, DEFAULTS.popup.size
	local width = fraction(options.size.width, cells, "columns", default.width)
	local height = fraction(options.size.height, cells, "rows", default.height)
	local function margin(value, unit)
		return value < 1 and value or cells and value / cells[unit] or 0
	end
	return {
		start_of(placement, "left", "right", width, margin(options.margin.x, "columns")),
		start_of(placement, "top", "bottom", height, margin(options.margin.y, "rows")),
		width,
		height,
	}
end

-- One function per type. Each returns the tab as it was before, or nil when it closed things.rex.
local OPEN = {}

-- The options each open popup has now, by layer. The bounds can't tell, since the user can move it.
local shapes = {}

local function shape_of(options)
	local margin, size = options.margin, options.size
	return table.concat({ options.placement, margin.x, margin.y, size.width, size.height }, " ")
end

function OPEN.popup(ctx, flavor, options, settings)
	local window = open_window()
	local shape = shape_of(options)
	-- Where each set of options has a popup of its own, those of others don't count. One from before
	-- a reload has no known shape and counts for all.
	local block, layer = find(window, flavor, "floating", function(id)
		return settings.single or shapes[id] == shape
	end)
	if not block then
		block, layer = find(window, flavor, "floating", function(id)
			return not shapes[id]
		end)
	end
	if block and shapes[layer] and shapes[layer] ~= shape then
		call("resize_layer", { layer_id = layer, bounds = bounds_of(window, options) })
		call("set_layer_state", { layer_id = layer, state = "normal", focus = true })
		shapes[layer] = shape
	elseif block and block == window.focused_block_id then
		call("close_layer", { layer_id = layer })
		shapes[layer] = nil
		return nil
	elseif block then
		call("set_layer_state", { layer_id = layer, state = "normal", focus = true })
	else
		local opened = call("new_layer", {
			bounds = bounds_of(window, options),
			focus = true,
			layout = layout(ctx, flavor, "popup", settings.detection),
		})
		shapes[opened.layer_id] = shape
	end
	return window
end

-- The pane to split: the one the action runs from, or the first when a popup has the focus.
local function anchor_for(window, block_id)
	for _, layer in ipairs(window.layers or {}) do
		if layer.kind == "tiled" and layer.blocks and layer.blocks[1] then
			for _, block in ipairs(layer.blocks) do
				if block.block_id == block_id then
					return block_id
				end
			end
			return layer.blocks[1].block_id
		end
	end
end

function OPEN.pane(ctx, flavor, options, settings)
	local window = open_window()
	local block = find(window, flavor, "tiled")
	if block then
		call("focus_block", { block_id = block })
		return window
	end
	local anchor, share = anchor_for(window, ctx.block_id), options.size.width
	if share > 1 then
		local size = anchor and rex.block.call(TERMINAL, "size", { block_id = anchor })
		share = size and size.columns and math.min((share + FRAME.columns) / (size.columns + FRAME.columns), 0.5) or 0.5
	end
	local left = options.placement == "left"
	call("new_split", {
		anchor_id = anchor,
		direction = "horizontal",
		side = left and "before" or "after",
		ratio = left and share or 1 - share,
		focus = true,
		layout = layout(ctx, flavor, "pane", settings.detection),
	})
	return window
end

-- After a popup opened, closes the pane in the same tab, and the other way round. It runs last, so
-- the focus has moved already.
local function close_other(ctx, flavor, kind, window)
	local block, layer, count = find(window, flavor, kind == "popup" and "tiled" or "floating")
	if block and kind == "pane" then
		call("close_layer", { layer_id = layer })
		shapes[layer] = nil
	elseif block and count > 1 then
		-- A tab closes with its last pane, so a lone one stays.
		local _, err = rex.call("block.close", { session_id = ctx.session_id, block_id = block })
		if err then
			error("things: " .. tostring(err), 0)
		end
	end
end

function M.setup(opts)
	opts = opts or {}
	for name, value in pairs(opts) do
		if name == "keys" then
			if type(value) ~= "boolean" then
				error(("things: keys must be a boolean, not %s"):format(tostring(value)), 0)
			end
		elseif name == "single" then
			if value ~= "all" and value ~= "popup" and value ~= false then
				error(('things: single must be "all", "popup" or false, not %s'):format(tostring(value)), 0)
			end
		elseif name == "list_detection" then
			if type(value) ~= "boolean" and type(value) ~= "table" and type(value) ~= "function" then
				error(
					("things: list_detection must be a boolean, a table or a function, not %s"):format(tostring(value)),
					0
				)
			end
		elseif not RULES[name] then
			error(("things: setup has no option %q"):format(tostring(name)), 0)
		end
	end
	local settings = {}
	settings.detection = opts.list_detection == nil or opts.list_detection
	settings.single = opts.single == nil and "popup" or opts.single
	for kind, defaults in pairs(DEFAULTS) do
		settings[kind] = merge(kind, RULES[kind], defaults, opts[kind] or {})
	end

	if not rex.plugin then
		rex.log("warn", NEEDS_PLUGINS)
	else
		rex.plugin({ name = "nikbrunner.things", module = "things.block" })
		if opts.keys ~= false then
			shortcuts.bind({ [FLAVOR] = true, [DEMO] = true }, "things")
		end
	end

	rex.action({
		name = "things",
		title = "Things",
		description = "Open Things in a popup, or hide it when it has the focus. Or open it in a pane.",
		keywords = "todo to-do task today",
		-- Written out, since Rex takes a table with the key "type" for a schema.
		args = {
			type = "object",
			additionalProperties = false,
			properties = {
				type = { type = "string" },
				placement = { type = "string" },
				margin = { type = "object" },
				size = { type = "object" },
				-- Invented to-dos in place of yours: rex do things demo=true
				demo = { type = "boolean" },
			},
		},
		run = function(ctx, args)
			if not rex.plugin then
				error(NEEDS_PLUGINS, 0)
			end
			if OPEN[args.placement] then
				error(("things: placement says where Things opens, use type = %q"):format(args.placement), 0)
			end
			local kind, given = args.type or "popup", {}
			if not OPEN[kind] then
				error(('things: type must be "popup" or "pane", not %q'):format(kind), 0)
			end
			for name, value in pairs(args) do
				given[name] = name ~= "type" and name ~= "demo" and value or nil
			end
			local flavor = args.demo and DEMO or FLAVOR
			local window = OPEN[kind](ctx, flavor, merge(kind, RULES[kind], settings[kind], given), settings)
			if window and settings.single == "all" then
				close_other(ctx, flavor, kind, window)
			end
		end,
	})
end

return M
