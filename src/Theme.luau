-- Palette modelled on Studio's Creator Store (Toolbox) look.
-- Colors are picked per Studio theme (dark / light) and re-applied on theme change.
local Theme = {}

Theme.C = Enum.StudioStyleGuideColor
Theme.M = Enum.StudioStyleGuideModifier

local DARK = {
	bg = Color3.fromRGB(35, 37, 39),
	surface = Color3.fromRGB(46, 48, 51),
	surfaceHover = Color3.fromRGB(57, 59, 63),
	surfacePress = Color3.fromRGB(66, 68, 73),
	field = Color3.fromRGB(27, 28, 30),
	border = Color3.fromRGB(62, 64, 68),
	divider = Color3.fromRGB(50, 52, 55),
	text = Color3.fromRGB(242, 243, 245),
	text2 = Color3.fromRGB(184, 187, 193),
	text3 = Color3.fromRGB(128, 132, 139),
	accent = Color3.fromRGB(51, 95, 255),
	accentHover = Color3.fromRGB(77, 117, 255),
	accentPress = Color3.fromRGB(41, 78, 214),
	partial = Color3.fromRGB(150, 95, 245), -- worn by some of several selected rigs
	-- text/icons drawn over the (always dark) editor preview image, in both themes
	onImage = Color3.fromRGB(242, 243, 245),
	onImage2 = Color3.fromRGB(190, 194, 201),
	onAccent = Color3.fromRGB(255, 255, 255),
	success = Color3.fromRGB(57, 196, 116),
	warn = Color3.fromRGB(240, 176, 56),
	error = Color3.fromRGB(240, 82, 82),
	shade = Color3.fromRGB(0, 0, 0),
	thumb = Color3.fromRGB(52, 54, 58),
	titlebar = Color3.fromRGB(28, 29, 31),
}

local LIGHT = {
	bg = Color3.fromRGB(255, 255, 255),
	surface = Color3.fromRGB(242, 243, 245),
	surfaceHover = Color3.fromRGB(230, 232, 235),
	surfacePress = Color3.fromRGB(219, 221, 225),
	field = Color3.fromRGB(255, 255, 255),
	border = Color3.fromRGB(212, 214, 218),
	divider = Color3.fromRGB(230, 232, 235),
	text = Color3.fromRGB(27, 28, 30),
	text2 = Color3.fromRGB(80, 84, 90),
	text3 = Color3.fromRGB(138, 142, 148),
	accent = Color3.fromRGB(51, 95, 255),
	accentHover = Color3.fromRGB(77, 117, 255),
	accentPress = Color3.fromRGB(41, 78, 214),
	partial = Color3.fromRGB(150, 95, 245), -- worn by some of several selected rigs
	-- text/icons drawn over the (always dark) editor preview image, in both themes
	onImage = Color3.fromRGB(242, 243, 245),
	onImage2 = Color3.fromRGB(190, 194, 201),
	onAccent = Color3.fromRGB(255, 255, 255),
	success = Color3.fromRGB(25, 150, 80),
	warn = Color3.fromRGB(196, 128, 0),
	error = Color3.fromRGB(214, 48, 48),
	shade = Color3.fromRGB(0, 0, 0),
	thumb = Color3.fromRGB(232, 234, 237),
	titlebar = Color3.fromRGB(236, 238, 241),
}

function Theme.isDark(): boolean
	local bg = settings().Studio.Theme:GetColor(Enum.StudioStyleGuideColor.MainBackground)
	return (bg.R + bg.G + bg.B) / 3 < 0.5
end

local palette = if Theme.isDark() then DARK else LIGHT

function Theme.c(key: string): Color3
	return palette[key] or Color3.new(1, 0, 1)
end

-- kept for older call sites
function Theme.accent(): Color3
	return palette.accent
end
function Theme.get(color, modifier)
	return settings().Studio.Theme:GetColor(color, modifier or Theme.M.Default)
end

local bindings = {}

local function apply(entry)
	local inst, prop, value = entry[1], entry[2], entry[3]
	if prop == nil then
		value()
		return
	end
	if type(value) == "function" then
		value = value()
	end
	if type(value) == "string" then
		value = palette[value]
	end
	if value ~= nil then
		inst[prop] = value
	end
end

-- value: palette key | Color3 | () -> (palette key | Color3)
function Theme.bind(inst: Instance, prop: string, value)
	local entry = { inst, prop, value }
	table.insert(bindings, entry)
	apply(entry)
	if #bindings > 6000 then
		Theme.prune()
	end
	return function()
		apply(entry)
	end
end

-- Run fn now and on every theme change while inst is alive.
function Theme.hook(inst: Instance, fn: () -> ())
	table.insert(bindings, { inst, nil, fn })
	fn()
	return fn
end

function Theme.prune()
	for i = #bindings, 1, -1 do
		if not bindings[i][1]:IsDescendantOf(game) then
			table.remove(bindings, i)
		end
	end
end

function Theme.refreshAll()
	palette = if Theme.isDark() then DARK else LIGHT
	Theme.prune()
	for _, e in bindings do
		apply(e)
	end
end

Theme.connection = settings().Studio.ThemeChanged:Connect(Theme.refreshAll)

return Theme
