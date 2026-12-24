local App = require("things.app")
local draw = require("things.draw")
local keys = require("things.keys")

local function register(name, title, is_demo)
	local function app_of(self)
		return App.of(self, is_demo)
	end
	rex.block_type({
		name = name,
		title = title,
		options = { mode = "string", session = "string?", project = "string?" },
		create = function(self)
			app_of(self)
		end,
		draw = function(self, frame)
			draw.draw(app_of(self), frame)
		end,
		key = function(self, event)
			keys.press(app_of(self), event)
			self:redraw()
		end,
		on = {
			paste = function(self, event)
				keys.paste(app_of(self), event.text)
				self:redraw()
			end,
			focus = function(self, event)
				if event.focused then
					app_of(self):poll()
				end
			end,
			mouse = function(self, event)
				app_of(self):mouse(event)
				self:redraw()
			end,
		},
		close = function(self)
			local app = self.cache.app
			if app then
				app:close()
			end
		end,
	})
end

register("nikbrunner.things.app", "Things", false)
-- A type of its own, so a demo popup and a real one never take each other for theirs.
register("nikbrunner.things.demo", "Things Demo", true)
