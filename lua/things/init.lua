-- Things 3 for Mac in a Rex popup or pane.
--
--   require("things").setup({
--   	popup = { width = 0.8, height = 0.85 },
--   	pane = { side = "right", width = 48 },
--   })
--   rex.bind("alt+cmd+t", "things")
--   rex.bind("alt+shift+cmd+t", "things", { placement = "pane", width = 60 })
--
-- A key's arguments win over setup's options, and those over the defaults, which are the values
-- above.
--   placement = "popup" | "pane"   for a key or `rex do things` only
--   popup     width and height are numbers of columns and rows, or up to 1 fractions of the window
--   pane      side is "left" or "right"; width is a number of columns, or below 1 a fraction of
--             the pane it splits
--   keys      false leaves every key alone, see shortcuts.lua
--
-- Rex and Things share some shortcuts. setup() hands them to the block while it has the focus, and
-- everywhere else each one keeps what your config has bound to it before the call. So:
--   - your own bindings come first, then setup()
--   - a binding after setup() takes its key over everywhere, in the block too
--   - rex.unbind for a shared key goes after setup(), which cannot see an earlier one
local shortcuts = require("things.shortcuts")

local M = {}

local FLAVOR = "nikbrunner.things.app"
local TERMINAL = "com.superlogical.terminal"
local NEEDS_PLUGINS = "things: this Rex cannot run block plugins, update to Rex 1.1 or newer"

-- What the border, header and padding of a pane or popup take from its cells.
-- shortcut: measured with one set of Rex settings, read it from Rex if it ever reports it.
local FRAME = { columns = 6, rows = 2 }

local function is_size(value)
	return type(value) == "number" and value > 0
end

local DEFAULTS = {
	popup = { width = 0.8, height = 0.85 },
	pane = { side = "right", width = 48 },
}
local RULES = {
	popup = {
		width = { is_size, "a number of columns, or a fraction of the window up to 1" },
		height = { is_size, "a number of rows, or a fraction of the window up to 1" },
	},
	pane = {
		side = {
			function(value)
				return value == "left" or value == "right"
			end,
			'"left" or "right"',
		},
		width = {
			function(value)
				return is_size(value) and value ~= 1
			end,
			"a number of columns, or a fraction below 1",
		},
	},
}

local function merge(placement, base, over)
	local result = {}
	for name, value in pairs(base) do
		result[name] = value
	end
	for name, value in pairs(over or {}) do
		local rule = RULES[placement][name]
		if not rule then
			error(("things: %s has no option %q"):format(placement, tostring(name)), 0)
		elseif not rule[1](value) then
			error(("things: %s.%s must be %s, not %s"):format(placement, name, rule[2], tostring(value)), 0)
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

local function find(window, kind)
	for _, layer in ipairs(window.layers or {}) do
		for _, block in ipairs(layer.kind == kind and layer.blocks or {}) do
			if block.flavor == FLAVOR then
				return block.block_id, layer.layer_id
			end
		end
	end
end

local function layout(mode)
	return rex.layout.block({ flavor = FLAVOR, label = "Things", options = { mode = mode } })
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

local OPEN = {}

function OPEN.popup(_, options)
	local window = open_window()
	local block, layer = find(window, "floating")
	if block and block == window.focused_block_id then
		call("close_layer", { layer_id = layer })
	elseif block then
		call("set_layer_state", { layer_id = layer, state = "normal", focus = true })
	else
		local cells = (options.width > 1 or options.height > 1) and window_cells(window)
		local width = fraction(options.width, cells, "columns", DEFAULTS.popup.width)
		local height = fraction(options.height, cells, "rows", DEFAULTS.popup.height)
		call("new_layer", {
			bounds = { (1 - width) / 2, (1 - height) / 2, width, height },
			focus = true,
			layout = layout("popup"),
		})
	end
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

function OPEN.pane(ctx, options)
	local window = open_window()
	local block = find(window, "tiled")
	if block then
		call("focus_block", { block_id = block })
		return
	end
	local anchor, share = anchor_for(window, ctx.block_id), options.width
	if share > 1 then
		local size = anchor and rex.block.call(TERMINAL, "size", { block_id = anchor })
		share = size and size.columns and math.min(share / size.columns, 0.5) or 0.5
	end
	local left = options.side == "left"
	call("new_split", {
		anchor_id = anchor,
		direction = "horizontal",
		side = left and "before" or "after",
		ratio = left and share or 1 - share,
		focus = true,
		layout = layout("pane"),
	})
end

function M.setup(opts)
	opts = opts or {}
	for name, value in pairs(opts) do
		local expected = RULES[name] and "table" or name == "keys" and "boolean"
		if not expected then
			error(("things: setup has no option %q"):format(tostring(name)), 0)
		elseif type(value) ~= expected then
			error(("things: %s must be a %s, not %s"):format(name, expected, tostring(value)), 0)
		end
	end
	local settings = {}
	for placement, defaults in pairs(DEFAULTS) do
		settings[placement] = merge(placement, defaults, opts[placement])
	end

	if not rex.plugin then
		rex.log("warn", NEEDS_PLUGINS)
	else
		rex.plugin({ name = "nikbrunner.things", module = "things.block" })
		if opts.keys ~= false then
			shortcuts.bind(FLAVOR)
		end
	end

	rex.action({
		name = "things",
		title = "Things",
		description = "Open Things in a popup, or hide it when it has the focus. Or open it in a pane.",
		keywords = "todo to-do task today",
		args = { placement = "string?", side = "string?", width = "number?", height = "number?" },
		run = function(ctx, args)
			if not rex.plugin then
				error(NEEDS_PLUGINS, 0)
			end
			local placement = args.placement or "popup"
			if not OPEN[placement] then
				error(('things: placement must be "popup" or "pane", not %q'):format(placement), 0)
			end
			local given = { side = args.side, width = args.width, height = args.height }
			OPEN[placement](ctx, merge(placement, settings[placement], given))
		end,
	})
end

return M
