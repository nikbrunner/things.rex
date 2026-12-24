local App = require("things.app")
local draw = require("things.draw")
local keys = require("things.keys")

rex.block_type({
	name = "nikbrunner.things.app",
	title = "Things",
	options = { mode = "string", session = "string?", project = "string?" },
	create = function(self)
		App.of(self)
	end,
	draw = function(self, frame)
		draw.draw(App.of(self), frame)
	end,
	key = function(self, event)
		keys.press(App.of(self), event)
		self:redraw()
	end,
	on = {
		paste = function(self, event)
			keys.paste(App.of(self), event.text)
			self:redraw()
		end,
		focus = function(self, event)
			if event.focused then
				App.of(self):poll()
			end
		end,
		mouse = function(self, event)
			App.of(self):mouse(event)
			self:redraw()
		end,
	},
	close = function(self)
		local app = self.cache.app
		if app and app.editor then
			app.store:flush(app.editor.edit)
		end
	end,
})
