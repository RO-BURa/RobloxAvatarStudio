-- Window host. Every panel can live in a Studio DockWidget or float over the
-- 3D viewport as a CoreGui window; the panel's content frame is simply
-- re-parented when the mode changes, so UI state survives the switch.
--
-- opts (dev harness only): dockFactory(id, title, size, minSize), overlayParent
local CoreGui = game:GetService("CoreGui")

local UI = require(script.Parent.UI)
local Theme = require(script.Parent.Theme)
local Util = require(script.Parent.Util)
local Lang = require(script.Parent.Lang)

local TITLE_H = 32

return function(plugin, Store, opts)
	opts = opts or {}
	local host = {}
	local overlayGui: ScreenGui? = nil

	function host.overlayGui(): ScreenGui
		if not overlayGui then
			local g = Instance.new("ScreenGui")
			g.Name = "AvatarStudio_Overlay"
			g.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
			g.DisplayOrder = 50
			g.ResetOnSpawn = false
			g.IgnoreGuiInset = true
			g.Parent = opts.overlayParent or CoreGui
			Lang.watch(g)
			overlayGui = g
		end
		return overlayGui :: ScreenGui
	end

	local function realDock(id, title, size, minSize)
		local info = DockWidgetPluginGuiInfo.new(Enum.InitialDockState.Float, false, false, size.X, size.Y, minSize.X, minSize.Y)
		local ok, w = pcall(function()
			return plugin:CreateDockWidgetPluginGuiAsync(id, info)
		end)
		if not ok then
			w = plugin:CreateDockWidgetPluginGui(id, info)
		end
		w.Title = Lang.t(title)
		w.Name = id
		w.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
		return {
			gui = w,
			isEnabled = function()
				return w.Enabled
			end,
			setEnabled = function(v)
				w.Enabled = v
			end,
			onEnabledChanged = function(fn)
				return w:GetPropertyChangedSignal("Enabled"):Connect(function()
					fn(w.Enabled)
				end)
			end,
		}
	end

	function host.createWidget(id: string, title: string, size: Vector2, minSize: Vector2)
		local saved = Store.window(id)
		local dock = (opts.dockFactory or realDock)(id, title, size, minSize)
		if dock.gui then
			Lang.watch(dock.gui)
		end

		local content = UI.frame(nil, { Name = "Content" })
		content:SetAttribute("ASRoot", true)

		local openChanged = Util.Signal()
		local modeChanged = Util.Signal()
		local mode = saved.mode or "dock"
		local open = if mode == "dock" then dock.isEnabled() else saved.open == true
		local win, winBody, minimized = nil, nil, false

		local function saveRect()
			if win then
				saved.x, saved.y = win.Position.X.Offset, win.Position.Y.Offset
				saved.w, saved.h = win.Size.X.Offset, if minimized then saved.h else win.Size.Y.Offset
			end
			Store.save()
		end

		local function buildWindow()
			local screen = host.overlayGui()
			local vp = screen.AbsoluteSize
			local w = math.clamp(saved.w or size.X, minSize.X, math.max(minSize.X, vp.X - 20))
			local h = math.clamp(saved.h or math.min(size.Y, vp.Y - 40), minSize.Y, math.max(minSize.Y, vp.Y - 20))
			local x = saved.x or math.max(10, vp.X - w - 16)
			local y = saved.y or 16

			-- button-based so clicks on empty window areas don't fall through to the viewport
			win = UI.sheet(screen, {
				Name = id,
				Size = UDim2.fromOffset(w, h),
				Position = UDim2.fromOffset(x, y),
				Visible = false,
			}, 8)

			-- a button (not a Frame) so the press never reaches Studio's viewport selection
			local bar = UI.new("TextButton", { Text = "", AutoButtonColor = false, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, TITLE_H), Parent = win })
			Theme.bind(bar, "BackgroundColor3", "titlebar")
			UI.corner(bar, 8)
			-- square off the bar's bottom corners
			UI.box(bar, "titlebar", { Size = UDim2.new(1, 0, 0, 8), Position = UDim2.new(0, 0, 1, -8) })
			UI.box(win, "divider", { Size = UDim2.new(1, 0, 0, 1), Position = UDim2.fromOffset(0, TITLE_H) })
			UI.icon(bar, { name = "six-dots-two-column-grid", size = 14, color = "text3", position = UDim2.new(0, 10, 0.5, -7) })
			UI.label(bar, { text = title, weight = "SemiBold", textSize = 13, position = UDim2.fromOffset(30, 0), size = UDim2.new(1, -140, 1, 0) })
			local buttons = UI.frame(bar, { Size = UDim2.new(0, 100, 1, 0), Position = UDim2.new(1, -4, 0, 0), AnchorPoint = Vector2.new(1, 0) })
			UI.list(buttons, 2, true, Enum.VerticalAlignment.Center, Enum.HorizontalAlignment.Right)
			UI.iconButton(buttons, { icon = "sidebar", size = 26, iconSize = 16, order = 1, tooltip = "Studio 패널로 도킹", onClick = function()
				host.widgets[id].setMode("dock")
			end })
			UI.iconButton(buttons, { icon = "windows-app-minimize", size = 26, iconSize = 16, order = 2, tooltip = "접기", onClick = function()
				minimized = not minimized
				winBody.Visible = not minimized
				win.Size = UDim2.fromOffset(win.Size.X.Offset, if minimized then TITLE_H else (saved.h or h))
			end })
			UI.iconButton(buttons, { icon = "x", size = 26, iconSize = 16, order = 3, tooltip = "닫기", onClick = function()
				host.widgets[id].setOpen(false)
			end })

			winBody = UI.frame(win, {
				Size = UDim2.new(1, 0, 1, -(TITLE_H + 1)),
				Position = UDim2.fromOffset(0, TITLE_H + 1),
				ClipsDescendants = true,
			})
			winBody:SetAttribute("ASRoot", true)

			-- drag by title bar
			bar.InputBegan:Connect(function(input)
				if input.UserInputType ~= Enum.UserInputType.MouseButton1 then
					return
				end
				local start = input.Position
				local startPos = win.Position
				UI.capture(screen, function(pos)
					local nx = startPos.X.Offset + (pos.X - start.X)
					local ny = startPos.Y.Offset + (pos.Y - start.Y)
					local v = screen.AbsoluteSize
					nx = math.clamp(nx, -win.AbsoluteSize.X + 80, v.X - 80)
					ny = math.clamp(ny, 0, v.Y - TITLE_H)
					win.Position = UDim2.fromOffset(nx, ny)
				end, saveRect, bar)
			end)

			-- resize grip
			local grip = UI.new("TextButton", {
				Text = "",
				BackgroundTransparency = 1,
				Size = UDim2.fromOffset(16, 16),
				AnchorPoint = Vector2.new(1, 1),
				Position = UDim2.fromScale(1, 1),
				ZIndex = 50,
				Parent = win,
			})
			local gripIcon = UI.icon(grip, { name = "square-corner-line-small", size = 14, color = "text3", position = UDim2.fromOffset(0, 0) })
			gripIcon.Rotation = 90
			gripIcon.ZIndex = 50
			grip.InputBegan:Connect(function(input)
				if input.UserInputType ~= Enum.UserInputType.MouseButton1 or minimized then
					return
				end
				local start = input.Position
				local startSize = win.Size
				UI.capture(screen, function(pos)
					local nw = math.max(minSize.X, startSize.X.Offset + (pos.X - start.X))
					local nh = math.max(minSize.Y, startSize.Y.Offset + (pos.Y - start.Y))
					win.Size = UDim2.fromOffset(nw, nh)
				end, saveRect, grip)
			end)
		end

		local function apply()
			if mode == "dock" then
				content.Parent = dock.gui
				if win then
					win.Visible = false
				end
				dock.setEnabled(open)
			else
				if not win then
					buildWindow()
				end
				content.Parent = winBody
				dock.setEnabled(false)
				win.Visible = open
			end
		end

		local widget = { gui = content }
		function widget.isOpen()
			return open
		end
		function widget.setOpen(v: boolean)
			if open == v then
				apply()
				return
			end
			open = v
			saved.open = v
			Store.save()
			apply()
			openChanged:Fire(v)
		end
		function widget.toggle()
			widget.setOpen(not open)
		end
		function widget.getMode()
			return mode
		end
		function widget.setMode(m: string)
			if m == mode then
				return
			end
			mode = m
			saved.mode = m
			Store.save()
			apply()
			modeChanged:Fire(m)
		end
		function widget.onOpenChanged(fn)
			return openChanged:Connect(fn)
		end
		function widget.onModeChanged(fn)
			return modeChanged:Connect(fn)
		end
		function widget.window()
			return win
		end

		-- the user closing the DockWidget with its own X
		dock.onEnabledChanged(function(enabled)
			if mode == "dock" and enabled ~= open then
				open = enabled
				saved.open = enabled
				Store.save()
				openChanged:Fire(enabled)
			end
		end)

		host.widgets = host.widgets or {}
		host.widgets[id] = widget
		apply()
		return widget
	end

	function host.destroy()
		if overlayGui then
			overlayGui:Destroy()
			overlayGui = nil
		end
	end

	local _ = Theme
	return host
end
