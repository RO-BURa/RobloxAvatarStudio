-- Run in the Studio command bar while `node dev/serve.js` runs.
-- Rebuilds the plugin from the dev server and mounts it with mock DockWidgets
-- (frames) so the UI can be checked without restarting Studio.
-- Set _G.AvatarStudioDevParent = game.StarterGui first to make it show in MCP screen captures.
-- Also served at http://127.0.0.1:34874/mount so it can be run with loadstring.
local PARENT = _G.AvatarStudioDevParent or game:GetService("CoreGui")
local HttpService = game:GetService("HttpService")

if _G.AvatarStudioDev then
	pcall(_G.AvatarStudioDev.destroy)
	_G.AvatarStudioDev = nil
end
for _, s in { game:GetService("CoreGui"), game:GetService("StarterGui") } do
	for _, n in { "AvatarStudioMock", "AvatarStudio_Overlay" } do
		local o = s:FindFirstChild(n)
		if o then
			o:Destroy()
		end
	end
end

local files = HttpService:JSONDecode(HttpService:GetAsync("http://127.0.0.1:34874/"))
local folder = Instance.new("Folder")
for file, source in files do
	if file ~= "init.server.luau" then
		local m = Instance.new("ModuleScript")
		m.Name = file:gsub("%.luau$", "")
		m.Source = source
		m.Parent = folder
	end
end

local screen = Instance.new("ScreenGui")
screen.Name = "AvatarStudioMock"
screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
screen.Parent = PARENT

local nextX = 16
local function dockFactory(id, title, size)
	local w, h = math.min(size.X, 440), math.min(size.Y, 740)
	local frame = Instance.new("Frame")
	frame.Name = id
	frame.Size = UDim2.fromOffset(w, h + 22)
	frame.Position = UDim2.new(1, -(nextX + w), 0, 8)
	frame.BackgroundColor3 = Color3.fromRGB(46, 46, 46)
	frame.BorderSizePixel = 0
	frame.Visible = false
	frame.Parent = screen
	nextX += w + 10
	local bar = Instance.new("TextLabel")
	bar.Size = UDim2.new(1, 0, 0, 22)
	bar.BackgroundColor3 = Color3.fromRGB(56, 56, 56)
	bar.BorderSizePixel = 0
	bar.TextColor3 = Color3.new(1, 1, 1)
	bar.Font = Enum.Font.SourceSansBold
	bar.TextSize = 13
	bar.Text = "  [Mock Dock] " .. title
	bar.TextXAlignment = Enum.TextXAlignment.Left
	bar.Parent = frame
	local body = Instance.new("Frame")
	body.Size = UDim2.new(1, 0, 1, -22)
	body.Position = UDim2.fromOffset(0, 22)
	body.BackgroundTransparency = 1
	body.ClipsDescendants = true
	body.Parent = frame
	local changed = Instance.new("BindableEvent")
	return {
		gui = body,
		isEnabled = function()
			return frame.Visible
		end,
		setEnabled = function(v)
			if frame.Visible ~= v then
				frame.Visible = v
				changed:Fire(v)
			end
		end,
		onEnabledChanged = function(fn)
			return changed.Event:Connect(fn)
		end,
	}
end

local store = _G.AvatarStudioSettings or {}
_G.AvatarStudioSettings = store
local signal = { Connect = function() return { Disconnect = function() end } end }
local mockPlugin = {
	GetSetting = function(_, k) return store[k] end,
	SetSetting = function(_, k, v) store[k] = v end,
	CreateToolbar = function()
		return { CreateButton = function()
			return { Click = signal, SetActive = function() end }
		end }
	end,
	CreatePluginAction = function() return { Triggered = signal } end,
	Unloading = signal,
}

local app = require(folder.App)(mockPlugin, { dockFactory = dockFactory, overlayParent = PARENT })
local destroy = app.destroy
app.destroy = function()
	destroy()
	screen:Destroy()
end
app.folder = folder -- dev: lets the harness require modules directly
_G.AvatarStudioDev = app
return "mounted"
