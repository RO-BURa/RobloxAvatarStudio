-- Component kit (Creator Store look: flat surfaces, BuilderSans, BuilderIcons).
local Theme = require(script.Parent.Theme)
local Icons = require(script.Parent.Icons)

local UI = {}

local TEXT_FAMILY = "rbxasset://fonts/families/BuilderSans.json"
local ICON_FONTS = {
	Font.new(Icons.FONT_FAMILY, Enum.FontWeight.Regular),
	Font.new(Icons.FONT_FAMILY, Enum.FontWeight.Bold),
}

function UI.font(weight: string?): Font
	return Font.new(TEXT_FAMILY, Enum.FontWeight[weight or "Regular"])
end

function UI.new(class: string, props: { [string]: any }?, children: { Instance }?)
	local inst = Instance.new(class)
	local parent
	for k, v in props or {} do
		if k == "Parent" then
			parent = v
		else
			inst[k] = v
		end
	end
	for _, child in children or {} do
		child.Parent = inst
	end
	if parent then
		inst.Parent = parent
	end
	return inst
end

function UI.corner(parent: Instance, radius: number?)
	return UI.new("UICorner", { CornerRadius = UDim.new(0, radius or 6), Parent = parent })
end

function UI.stroke(parent: Instance, color, thickness: number?)
	local s = UI.new("UIStroke", {
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Thickness = thickness or 1,
		Parent = parent,
	})
	Theme.bind(s, "Color", color or "border")
	return s
end

function UI.padding(parent: Instance, l: number, r: number?, t: number?, b: number?)
	return UI.new("UIPadding", {
		PaddingLeft = UDim.new(0, l),
		PaddingRight = UDim.new(0, r or l),
		PaddingTop = UDim.new(0, t or l),
		PaddingBottom = UDim.new(0, b or t or l),
		Parent = parent,
	})
end

function UI.list(parent: Instance, padding: number?, horizontal: boolean?, valign: Enum.VerticalAlignment?, halign: Enum.HorizontalAlignment?)
	return UI.new("UIListLayout", {
		Padding = UDim.new(0, padding or 6),
		FillDirection = if horizontal then Enum.FillDirection.Horizontal else Enum.FillDirection.Vertical,
		SortOrder = Enum.SortOrder.LayoutOrder,
		VerticalAlignment = valign or Enum.VerticalAlignment.Top,
		HorizontalAlignment = halign or Enum.HorizontalAlignment.Left,
		Parent = parent,
	})
end

function UI.frame(parent: Instance?, props: { [string]: any }?)
	local f = UI.new("Frame", { BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.fromScale(1, 1) })
	for k, v in props or {} do
		f[k] = v
	end
	f.Parent = parent
	return f
end

-- Filled frame with palette background.
function UI.box(parent: Instance?, color: string, props: { [string]: any }?, radius: number?)
	local f = UI.frame(parent, props)
	f.BackgroundTransparency = 0
	Theme.bind(f, "BackgroundColor3", color)
	if radius then
		UI.corner(f, radius)
	end
	return f
end

-- opts: text, size, position, anchor, weight, textSize, color, align, alignY, wrap, order, autoX, autoY, rich
function UI.label(parent: Instance, opts)
	local auto = Enum.AutomaticSize.None
	if opts.autoX and opts.autoY then
		auto = Enum.AutomaticSize.XY
	elseif opts.autoX then
		auto = Enum.AutomaticSize.X
	elseif opts.autoY then
		auto = Enum.AutomaticSize.Y
	end
	local l = UI.new("TextLabel", {
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Text = opts.text or "",
		FontFace = UI.font(opts.weight),
		TextSize = opts.textSize or 14,
		TextXAlignment = opts.align or Enum.TextXAlignment.Left,
		TextYAlignment = opts.alignY or Enum.TextYAlignment.Center,
		TextWrapped = opts.wrap or false,
		TextTruncate = if opts.wrap then Enum.TextTruncate.None else Enum.TextTruncate.AtEnd,
		Size = opts.size or UDim2.new(if opts.autoX then 0 else 1, 0, 0, (opts.textSize or 14) + 6),
		Position = opts.position or UDim2.new(),
		AnchorPoint = opts.anchor or Vector2.zero,
		AutomaticSize = auto,
		LayoutOrder = opts.order or 0,
		RichText = opts.rich or false,
		Parent = parent,
	})
	Theme.bind(l, "TextColor3", opts.color or "text")
	return l
end

-- BuilderIcons glyph. opts: name, size, color, filled, order, position, anchor
function UI.icon(parent: Instance?, opts)
	local s = opts.size or 18
	local l = UI.new("TextLabel", {
		BackgroundTransparency = 1,
		Text = opts.name,
		FontFace = ICON_FONTS[if opts.filled then 2 else 1],
		TextSize = s,
		Size = UDim2.fromOffset(s, s),
		Position = opts.position or UDim2.new(),
		AnchorPoint = opts.anchor or Vector2.zero,
		LayoutOrder = opts.order or 0,
		Parent = parent,
	})
	Theme.bind(l, "TextColor3", opts.color or "text")
	return l
end

function UI.setIcon(label: TextLabel, name: string, filled: boolean?)
	label.Text = name
	label.FontFace = ICON_FONTS[if filled then 2 else 1]
end

-------------------------------------------------------------------------------
-- Tooltip (looks for an ancestor tagged with attribute ASRoot to draw into)
-------------------------------------------------------------------------------
function UI.tooltip(target: GuiObject, text: string)
	local tip
	local token = 0
	target.MouseEnter:Connect(function()
		token += 1
		local my = token
		task.delay(0.45, function()
			if my ~= token or not target:IsDescendantOf(game) then
				return
			end
			-- draw on the LayerCollector so the tooltip never resizes auto-sized parents
			local root = target:FindFirstAncestorWhichIsA("LayerCollector")
			if not root then
				return
			end
			tip = UI.box(root, "titlebar", {
				Size = UDim2.fromOffset(0, 24),
				AutomaticSize = Enum.AutomaticSize.X,
				ZIndex = 20000,
			}, 4)
			UI.stroke(tip, "border")
			UI.padding(tip, 8, 8, 0, 0)
			local l = UI.label(tip, { text = text, textSize = 12, color = "text", autoX = true, size = UDim2.new(0, 0, 1, 0) })
			l.ZIndex = 20001
			local rel = target.AbsolutePosition
			local x = math.clamp(rel.X, 4, math.max(4, root.AbsoluteSize.X - 160))
			local y = rel.Y + target.AbsoluteSize.Y + 4
			if y + 28 > root.AbsoluteSize.Y then
				y = rel.Y - 28
			end
			tip.Position = UDim2.fromOffset(x, y)
			-- MouseLeave doesn't fire when the button moves to another window (dock <-> viewport)
			-- or gets hidden: drop the tooltip once the mouse is no longer over the button
			local shown = tip
			task.spawn(function()
				while tip == shown and shown.Parent do
					task.wait(0.25)
					local inside = false
					if target:IsDescendantOf(root) and target.Visible then
						local p = UI.mousePosition(target)
						local a, s = target.AbsolutePosition, target.AbsoluteSize
						inside = p.X >= a.X and p.X <= a.X + s.X and p.Y >= a.Y and p.Y <= a.Y + s.Y
					end
					if not inside and tip == shown then
						shown:Destroy()
						tip = nil
					end
				end
			end)
		end)
	end)
	-- clicking usually changes what's under the mouse (menus, window switches)
	target.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 and tip then
			token += 1
			tip:Destroy()
			tip = nil
		end
	end)
	target.MouseLeave:Connect(function()
		token += 1
		if tip then
			tip:Destroy()
			tip = nil
		end
	end)
	target.Destroying:Connect(function()
		if tip then
			tip:Destroy()
		end
	end)
end

-------------------------------------------------------------------------------
-- Button
-- opts: text, icon, iconRight, kind ("primary"|"secondary"|"ghost"|"chip"|"danger"|"link"),
--       size, position, anchor, order, textSize, onClick, align, autoX, tooltip, iconSize, radius
-------------------------------------------------------------------------------
function UI.button(parent: Instance, opts)
	local kind = opts.kind or "secondary"
	local state = { hover = false, pressed = false, selected = false, enabled = true }

	local b = UI.new("TextButton", {
		Text = "",
		AutoButtonColor = false,
		BorderSizePixel = 0,
		Size = opts.size or UDim2.new(1, 0, 0, 30),
		Position = opts.position or UDim2.new(),
		AnchorPoint = opts.anchor or Vector2.zero,
		AutomaticSize = if opts.autoX then Enum.AutomaticSize.X else Enum.AutomaticSize.None,
		LayoutOrder = opts.order or 0,
		Parent = parent,
	})
	UI.corner(b, opts.radius or (if kind == "chip" then 8 else 6))

	local content = UI.frame(b, { AutomaticSize = if opts.autoX then Enum.AutomaticSize.X else Enum.AutomaticSize.None })
	if opts.autoX then
		content.Size = UDim2.fromScale(0, 1)
	end
	local layout = UI.list(content, 6, true, Enum.VerticalAlignment.Center, opts.align or Enum.HorizontalAlignment.Center)
	local _ = layout
	local hasText = (opts.text or "") ~= ""
	UI.padding(content, if hasText then (if kind == "link" then 0 else 12) else 0, nil, 0, 0)

	local icon, iconRight
	if opts.icon then
		icon = UI.icon(content, { name = opts.icon, size = opts.iconSize or 18, order = 1 })
	end
	local label = UI.new("TextLabel", {
		BackgroundTransparency = 1,
		Text = opts.text or "",
		FontFace = UI.font(if kind == "primary" or kind == "chip" then "SemiBold" else "Medium"),
		TextSize = opts.textSize or 14,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.new(0, 0, 1, 0),
		TextTruncate = Enum.TextTruncate.AtEnd,
		LayoutOrder = 2,
		Visible = hasText,
		Parent = content,
	})
	if opts.iconRight then
		iconRight = UI.icon(content, { name = opts.iconRight, size = opts.iconSize or 16, order = 3 })
	end

	local function colors()
		local bg, bgT, fg
		if kind == "primary" or kind == "danger" then
			local base = if kind == "danger" then Theme.c("error") else Theme.c("accent")
			bg = if state.pressed
				then base:Lerp(Color3.new(0, 0, 0), 0.18)
				elseif state.hover then base:Lerp(Color3.new(1, 1, 1), 0.12)
				else base
			bgT, fg = 0, Theme.c("onAccent")
		elseif state.selected then
			if kind == "chip" or kind == "secondary" then
				bg, bgT, fg = Theme.c("accent"), 0, Theme.c("onAccent")
			else
				bg, bgT, fg = Theme.c("surfaceHover"), 0, Theme.c("text")
			end
		elseif kind == "ghost" or kind == "link" then
			bg = Theme.c(if state.pressed then "surfacePress" else "surfaceHover")
			bgT = if kind == "link" then 1 elseif state.hover or state.pressed then 0 else 1
			fg = if kind == "link" then (if state.hover then Theme.c("text") else Theme.c("text2")) else Theme.c(opts.textColor or "text")
		else
			bg = Theme.c(if state.pressed then "surfacePress" elseif state.hover then "surfaceHover" else "surface")
			bgT, fg = 0, Theme.c("text")
		end
		if not state.enabled then
			fg = Theme.c("text3")
			if kind == "primary" then
				bg = Theme.c("surface")
			end
		end
		b.BackgroundColor3 = bg
		b.BackgroundTransparency = bgT
		label.TextColor3 = fg
		if icon then
			icon.TextColor3 = if opts.iconColor and state.enabled then Theme.c(opts.iconColor) else fg
		end
		if iconRight then
			iconRight.TextColor3 = fg
		end
	end
	Theme.hook(b, colors)

	b.MouseEnter:Connect(function()
		state.hover = true
		colors()
	end)
	b.MouseLeave:Connect(function()
		state.hover = false
		state.pressed = false
		colors()
	end)
	b.MouseButton1Down:Connect(function()
		state.pressed = true
		colors()
	end)
	b.MouseButton1Up:Connect(function()
		state.pressed = false
		colors()
	end)
	if opts.onClick then
		b.Activated:Connect(function()
			if state.enabled then
				opts.onClick()
			end
		end)
	end
	if opts.tooltip then
		UI.tooltip(b, opts.tooltip)
	end

	local obj = { inst = b, label = label, icon = icon }
	function obj.setSelected(v: boolean)
		state.selected = v
		colors()
	end
	function obj.setEnabled(v: boolean)
		state.enabled = v
		colors()
	end
	function obj.setText(t: string)
		label.Text = t
		label.Visible = t ~= ""
	end
	function obj.setIcon(name: string, filled: boolean?)
		if icon then
			UI.setIcon(icon, name, filled)
		end
	end
	function obj.refresh()
		colors()
	end
	return obj
end

-- Square icon-only ghost button. opts: icon, size, iconSize, tooltip, onClick, order, position, anchor, kind
function UI.iconButton(parent: Instance, opts)
	local s = opts.size or 30
	return UI.button(parent, {
		icon = opts.icon,
		iconSize = opts.iconSize or 18,
		kind = opts.kind or "ghost",
		size = UDim2.fromOffset(s, s),
		position = opts.position,
		anchor = opts.anchor,
		order = opts.order,
		tooltip = opts.tooltip,
		onClick = opts.onClick,
		iconColor = opts.iconColor,
	})
end

-------------------------------------------------------------------------------
-- Text input with optional leading icon. Returns TextBox, container
-- opts: placeholder, icon, size, position, order, text, textSize
-------------------------------------------------------------------------------
function UI.input(parent: Instance, opts)
	local holder = UI.box(parent, "field", {
		Size = opts.size or UDim2.new(1, 0, 0, 30),
		Position = opts.position or UDim2.new(),
		LayoutOrder = opts.order or 0,
	}, 6)
	local focused, hovered = false, false
	local s = UI.new("UIStroke", { ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = holder })
	local refresh = Theme.bind(s, "Color", function()
		return if focused then "accent" elseif hovered then "text3" else "border"
	end)
	local left = 10
	if opts.icon then
		UI.icon(holder, { name = opts.icon, size = 16, color = "text3", position = UDim2.new(0, 9, 0.5, -8) })
		left = 32
	end
	local box = UI.new("TextBox", {
		Text = opts.text or "",
		PlaceholderText = opts.placeholder or "",
		ClearTextOnFocus = false,
		BackgroundTransparency = 1,
		FontFace = UI.font(),
		TextSize = opts.textSize or 14,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Size = UDim2.new(1, -(left + 8), 1, 0),
		Position = UDim2.fromOffset(left, 0),
		Parent = holder,
	})
	Theme.bind(box, "TextColor3", "text")
	Theme.bind(box, "PlaceholderColor3", "text3")
	box.Focused:Connect(function()
		focused = true
		refresh()
	end)
	box.FocusLost:Connect(function()
		focused = false
		refresh()
	end)
	holder.MouseEnter:Connect(function()
		hovered = true
		refresh()
	end)
	holder.MouseLeave:Connect(function()
		hovered = false
		refresh()
	end)
	return box, holder
end

function UI.scroll(parent: Instance, props: { [string]: any }?)
	local s = UI.new("ScrollingFrame", {
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 6,
		VerticalScrollBarInset = Enum.ScrollBarInset.ScrollBar,
		Parent = parent,
	})
	for k, v in props or {} do
		s[k] = v
	end
	Theme.bind(s, "ScrollBarImageColor3", "text3")
	return s
end

-------------------------------------------------------------------------------
-- Underline tabs. opts: items {{id,label}}, value, onChange, size, position, order
-------------------------------------------------------------------------------
function UI.tabs(parent: Instance, opts)
	local row = UI.frame(parent, {
		Size = opts.size or UDim2.new(1, 0, 0, 34),
		Position = opts.position or UDim2.new(),
		LayoutOrder = opts.order or 0,
	})
	local line = UI.box(row, "divider", { Size = UDim2.new(1, 0, 0, 1), Position = UDim2.new(0, 0, 1, -1) })
	local _ = line
	local inner = UI.frame(row)
	UI.list(inner, 0, true)
	local n = #opts.items
	local obj = { value = opts.value }
	local tabs = {}
	for i, item in opts.items do
		local id = item[1]
		local selected = function()
			return obj.value == id
		end
		local hovered = false
		local b = UI.new("TextButton", {
			Text = item[2],
			AutoButtonColor = false,
			BackgroundTransparency = 1,
			FontFace = UI.font("SemiBold"),
			TextSize = 14,
			Size = UDim2.new(1 / n, 0, 1, 0),
			LayoutOrder = i,
			Parent = inner,
		})
		local bar = UI.box(b, "accent", { Size = UDim2.new(1, -16, 0, 2), Position = UDim2.new(0, 8, 1, -2) })
		local function paint()
			b.TextColor3 = Theme.c(if selected() or hovered then "text" else "text3")
			bar.Visible = selected()
		end
		Theme.hook(b, paint)
		b.MouseEnter:Connect(function()
			hovered = true
			paint()
		end)
		b.MouseLeave:Connect(function()
			hovered = false
			paint()
		end)
		b.Activated:Connect(function()
			obj.set(id)
			if opts.onChange then
				opts.onChange(id)
			end
		end)
		tabs[id] = paint
	end
	function obj.set(id)
		obj.value = id
		for _, paint in tabs do
			paint()
		end
	end
	obj.inst = row
	return obj
end

-------------------------------------------------------------------------------
-- Status line. returns {inst, set(text, kind, clearAfter)}
-------------------------------------------------------------------------------
function UI.status(parent: Instance, props: { [string]: any }?)
	local kind = "info"
	local l = UI.new("TextLabel", {
		BackgroundTransparency = 1,
		Text = "",
		FontFace = UI.font(),
		TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Size = UDim2.new(1, 0, 0, 18),
		Parent = parent,
	})
	for k, v in props or {} do
		l[k] = v
	end
	local refresh = Theme.bind(l, "TextColor3", function()
		return if kind == "error" then "error" elseif kind == "warn" then "warn" elseif kind == "ok" then "success" else "text2"
	end)
	local token = 0
	return {
		inst = l,
		set = function(text: string, k: string?, clearAfter: number?)
			kind = k or "info"
			l.Text = text
			refresh()
			token += 1
			if clearAfter then
				local my = token
				task.delay(clearAfter, function()
					if my == token then
						l.Text = ""
					end
				end)
			end
		end,
	}
end

-------------------------------------------------------------------------------
-- Pointer capture: transparent full-size button that receives move/up events
-------------------------------------------------------------------------------
--
-- Mouse position is polled every frame (DockWidget: GetRelativeMousePosition,
-- viewport/CoreGui: UserInputService) because GUI move events stop arriving once
-- the cursor leaves the pressed element. Release is caught from several sources.
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local GuiService = game:GetService("GuiService")

function UI.mousePosition(gui: Instance): Vector2
	local pluginGui = gui:FindFirstAncestorWhichIsA("PluginGui")
	if pluginGui then
		return pluginGui:GetRelativeMousePosition()
	end
	local loc = UserInputService:GetMouseLocation()
	local screen = gui:FindFirstAncestorWhichIsA("ScreenGui")
	if screen and not screen.IgnoreGuiInset then
		loc -= GuiService:GetGuiInset()
	end
	return loc
end

function UI.capture(root: GuiObject, onMove: (Vector2) -> (), onEnd: () -> (), handle: GuiObject?)
	local overlay = UI.new("TextButton", {
		Text = "",
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 30000,
		Parent = root,
	})
	local inPluginGui = root:FindFirstAncestorWhichIsA("PluginGui") ~= nil
	local conns = {}
	local ended = false
	local last = UI.mousePosition(root)
	local sawPressed = false

	local function finish()
		if ended then
			return
		end
		ended = true
		for _, c in conns do
			c:Disconnect()
		end
		overlay:Destroy()
		onEnd()
	end
	local function moved(p: Vector2)
		if not ended and (p - last).Magnitude > 0 then
			last = p
			onMove(p)
		end
	end
	local function isRelease(input)
		return input.UserInputType == Enum.UserInputType.MouseButton1
	end

	table.insert(conns, RunService.Heartbeat:Connect(function()
		moved(UI.mousePosition(root))
		if not inPluginGui then
			local down = UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1)
			if down then
				sawPressed = true
			elseif sawPressed then
				finish()
			end
		end
	end))
	table.insert(conns, overlay.InputChanged:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseMovement then
			moved(Vector2.new(input.Position.X, input.Position.Y))
		end
	end))
	table.insert(conns, overlay.InputEnded:Connect(function(input)
		if isRelease(input) then
			finish()
		end
	end))
	-- released outside the widget: the next press anywhere ends the drag
	table.insert(conns, overlay.InputBegan:Connect(function(input)
		if isRelease(input) then
			finish()
		end
	end))
	table.insert(conns, UserInputService.InputEnded:Connect(function(input)
		if isRelease(input) then
			finish()
		end
	end))
	if handle then
		table.insert(conns, handle.InputEnded:Connect(function(input)
			if isRelease(input) then
				finish()
			end
		end))
	end
	return finish
end

-------------------------------------------------------------------------------
-- Popups
-------------------------------------------------------------------------------
local TweenService = game:GetService("TweenService")
local FAST = TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

-- Dimmed backdrop that closes on click. Children placed inside must be
-- buttons (UI.sheet) so clicks on them don't fall through to the backdrop.
function UI.backdrop(root: GuiObject, onClick: () -> (), dim: boolean?)
	local b = UI.new("TextButton", {
		Text = "",
		AutoButtonColor = false,
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 500,
		Parent = root,
	})
	if dim ~= false then
		TweenService:Create(b, FAST, { BackgroundTransparency = 0.45 }):Play()
	end
	b.Activated:Connect(onClick)
	return b
end

-- Click-absorbing panel.
function UI.sheet(parent: Instance, props: { [string]: any }?, radius: number?)
	local s = UI.new("TextButton", { Text = "", AutoButtonColor = false, BorderSizePixel = 0, Selectable = false })
	for k, v in props or {} do
		s[k] = v
	end
	Theme.bind(s, "BackgroundColor3", "bg")
	if radius then
		UI.corner(s, radius)
	end
	UI.stroke(s, "border")
	s.Parent = parent
	return s
end

-- Centered modal. returns {panel, body, close}
function UI.modal(root: GuiObject, opts)
	local obj = {}
	local closing = false
	local backdrop
	function obj.close()
		if closing then
			return
		end
		closing = true
		backdrop:Destroy()
		if opts.onClose then
			opts.onClose()
		end
	end
	backdrop = UI.backdrop(root, obj.close)
	local w = math.min(opts.width or 360, root.AbsoluteSize.X - 24)
	local h = math.min(opts.height or 480, root.AbsoluteSize.Y - 24)
	local panel = UI.sheet(backdrop, {
		Size = UDim2.fromOffset(w, h),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
	}, 10)
	local scale = UI.new("UIScale", { Scale = 0.96, Parent = panel })
	TweenService:Create(scale, FAST, { Scale = 1 }):Play()

	local titleH = 0
	if opts.title then
		titleH = 48
		local head = UI.frame(panel, { Size = UDim2.new(1, 0, 0, titleH) })
		UI.padding(head, 16, 8, 0, 0)
		UI.label(head, { text = opts.title, weight = "Bold", textSize = 16, size = UDim2.new(1, -40, 1, 0) })
		UI.iconButton(head, { icon = "x", position = UDim2.new(1, 0, 0.5, 0), anchor = Vector2.new(1, 0.5), onClick = obj.close })
		UI.box(panel, "divider", { Size = UDim2.new(1, 0, 0, 1), Position = UDim2.fromOffset(0, titleH) })
	end
	local footH = opts.footer and 56 or 0
	obj.body = UI.scroll(panel, {
		Size = UDim2.new(1, 0, 1, -(titleH + footH + (if titleH > 0 then 1 else 0))),
		Position = UDim2.fromOffset(0, titleH + (if titleH > 0 then 1 else 0)),
	})
	UI.padding(obj.body, 16, 16, 12, 12)
	UI.list(obj.body, 10)
	if opts.footer then
		UI.box(panel, "divider", { Size = UDim2.new(1, 0, 0, 1), Position = UDim2.new(0, 0, 1, -footH) })
		obj.footer = UI.frame(panel, { Size = UDim2.new(1, 0, 0, footH - 1), Position = UDim2.new(0, 0, 1, -(footH - 1)) })
		UI.padding(obj.footer, 16, 16, 11, 11)
	end
	obj.panel = panel
	obj.backdrop = backdrop
	return obj
end

-- Small panel under an anchor element; transparent backdrop closes it.
function UI.popover(root: GuiObject, anchor: GuiObject, opts)
	local obj = {}
	local backdrop
	local closing = false
	function obj.close()
		if closing then
			return
		end
		closing = true
		backdrop:Destroy()
		if opts.onClose then
			opts.onClose()
		end
	end
	backdrop = UI.backdrop(root, obj.close, false)
	local w = math.min(opts.width or 260, root.AbsoluteSize.X - 16)
	local panel = UI.sheet(backdrop, {
		Size = UDim2.fromOffset(w, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
	}, 8)
	UI.padding(panel, 12, 12, 10, 10)
	UI.list(panel, 8)
	-- follow the anchor (e.g. when the page underneath scrolls)
	local function place()
		if not anchor.Parent or not anchor.Visible then
			obj.close()
			return
		end
		local rel = anchor.AbsolutePosition - root.AbsolutePosition
		local x = math.clamp(rel.X, 8, math.max(8, root.AbsoluteSize.X - w - 8))
		local y = rel.Y + anchor.AbsoluteSize.Y + 6
		if y + panel.AbsoluteSize.Y > root.AbsoluteSize.Y - 8 and rel.Y - panel.AbsoluteSize.Y - 6 > 8 then
			y = rel.Y - panel.AbsoluteSize.Y - 6 -- flip above
		end
		panel.Position = UDim2.fromOffset(x, y)
	end
	place()
	task.defer(place)
	local follow = anchor:GetPropertyChangedSignal("AbsolutePosition"):Connect(place)
	-- content that loads later can grow the panel past the screen edge: re-place (and flip)
	panel:GetPropertyChangedSignal("AbsoluteSize"):Connect(place)
	backdrop.Destroying:Connect(function()
		follow:Disconnect()
	end)
	local scale = UI.new("UIScale", { Scale = 0.97, Parent = panel })
	TweenService:Create(scale, FAST, { Scale = 1 }):Play()
	obj.panel = panel
	return obj
end

-- Side drawer that slides in from the left.
function UI.drawer(root: GuiObject, width: number)
	local obj = {}
	local backdrop, panel
	local closing = false
	function obj.close()
		if closing then
			return
		end
		closing = true
		TweenService:Create(backdrop, FAST, { BackgroundTransparency = 1 }):Play()
		local t = TweenService:Create(panel, FAST, { Position = UDim2.fromOffset(-width - 2, 0) })
		t:Play()
		t.Completed:Wait()
		backdrop:Destroy()
	end
	backdrop = UI.backdrop(root, function()
		task.spawn(obj.close)
	end)
	panel = UI.sheet(backdrop, { Size = UDim2.new(0, width, 1, 0), Position = UDim2.fromOffset(-width - 2, 0) })
	TweenService:Create(panel, TweenInfo.new(0.18, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), { Position = UDim2.fromOffset(0, 0) }):Play()
	obj.panel = panel
	return obj
end

-------------------------------------------------------------------------------
-- Slider. opts: label, min, max, step, value, format, order, onChange, onCommit
-------------------------------------------------------------------------------
local function knobFrame(parent)
	local k = UI.box(parent, "accent", {
		Size = UDim2.fromOffset(16, 16),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		ZIndex = 3,
	}, 8)
	return k
end

function UI.slider(parent: Instance, root: GuiBase, opts)
	local value = opts.value or opts.min
	local lo, hi = opts.min, opts.max
	local holder = UI.frame(parent, { Size = UDim2.new(1, 0, 0, 42), LayoutOrder = opts.order or 0 })
	UI.label(holder, { text = opts.label, textSize = 13, color = "text2", size = UDim2.new(1, -70, 0, 18) })
	-- value is a text box: click it to type an exact number
	local valueLabel = UI.new("TextBox", {
		Text = "",
		ClearTextOnFocus = false,
		BackgroundTransparency = 1,
		FontFace = UI.font("SemiBold"),
		TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Right,
		Size = UDim2.new(0, 70, 0, 18),
		Position = UDim2.new(1, -70, 0, 0),
		Parent = holder,
	})
	Theme.bind(valueLabel, "TextColor3", "text")
	local valueLine = UI.box(valueLabel, "border", { Size = UDim2.new(1, 0, 0, 1), Position = UDim2.new(0, 0, 1, 0), Visible = false })
	valueLabel.MouseEnter:Connect(function()
		valueLine.Visible = true
	end)
	valueLabel.MouseLeave:Connect(function()
		valueLine.Visible = valueLabel:IsFocused()
	end)
	local hit = UI.new("TextButton", {
		Text = "",
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		Size = UDim2.new(1, 0, 0, 20),
		Position = UDim2.fromOffset(0, 20),
		Parent = holder,
	})
	local track = UI.box(hit, "border", { Size = UDim2.new(1, -16, 0, 4), Position = UDim2.new(0, 8, 0.5, -2) }, 2)
	local fill = UI.box(track, "accent", { Size = UDim2.fromScale(0, 1) }, 2)
	local knob = knobFrame(track)

	local function render()
		local a = if hi > lo then (value - lo) / (hi - lo) else 0
		fill.Size = UDim2.fromScale(a, 1)
		knob.Position = UDim2.fromScale(a, 0.5)
		valueLabel.Text = if opts.format then opts.format(value) else string.format("%.2f", value)
	end

	local function setFromX(x: number)
		local a = math.clamp((x - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1), 0, 1)
		local v = lo + a * (hi - lo)
		if opts.step then
			v = math.floor(v / opts.step + 0.5) * opts.step
		end
		v = math.clamp(v, lo, hi)
		if v ~= value then
			value = v
			render()
			if opts.onChange then
				opts.onChange(v)
			end
		end
	end

	valueLabel.Focused:Connect(function()
		valueLine.Visible = true
		valueLabel.Text = string.gsub(valueLabel.Text, "[^%d%.%-]", "")
		valueLabel.CursorPosition = #valueLabel.Text + 1
		valueLabel.SelectionStart = 1
	end)
	valueLabel.FocusLost:Connect(function()
		valueLine.Visible = false
		local n = tonumber((string.gsub(valueLabel.Text, "[^%d%.%-]", "")))
		if n then
			local v = if opts.parse then opts.parse(n) else n
			v = math.clamp(v, lo, hi)
			value = v
			render()
			if opts.onCommit then
				opts.onCommit(v)
			end
		else
			render()
		end
	end)

	hit.InputBegan:Connect(function(input)
		if input.UserInputType ~= Enum.UserInputType.MouseButton1 then
			return
		end
		setFromX(input.Position.X)
		UI.capture(root, function(pos)
			setFromX(pos.X)
		end, function()
			if opts.onCommit then
				opts.onCommit(value)
			end
		end, hit)
	end)

	render()
	return {
		inst = holder,
		set = function(v: number)
			value = math.clamp(v, lo, hi)
			render()
		end,
		setRange = function(newLo: number, newHi: number)
			lo, hi = newLo, newHi
			value = math.clamp(value, lo, hi)
			render()
		end,
		get = function()
			return value
		end,
	}
end

-------------------------------------------------------------------------------
-- Two-knob range slider. opts: min, max, step, low, high, order, onChange(lo,hi), onCommit(lo,hi)
-------------------------------------------------------------------------------
function UI.rangeSlider(parent: Instance, root: GuiBase, opts)
	local low, high = opts.low or opts.min, opts.high or opts.max
	local enabled = true
	local holder = UI.frame(parent, { Size = UDim2.new(1, 0, 0, 24), LayoutOrder = opts.order or 0 })
	local track = UI.box(holder, "border", { Size = UDim2.new(1, -16, 0, 4), Position = UDim2.new(0, 8, 0.5, -2) }, 2)
	local fill = UI.box(track, "accent", { Size = UDim2.fromScale(1, 1) }, 2)
	local kLow, kHigh = knobFrame(track), knobFrame(track)

	local function alpha(v)
		return (v - opts.min) / (opts.max - opts.min)
	end
	local function render()
		local col = Theme.c(if enabled then "accent" else "text3")
		fill.BackgroundColor3 = col
		kLow.BackgroundColor3 = col
		kHigh.BackgroundColor3 = col
		local a, b = alpha(low), alpha(high)
		kLow.Position = UDim2.fromScale(a, 0.5)
		kHigh.Position = UDim2.fromScale(b, 0.5)
		fill.Position = UDim2.fromScale(a, 0)
		fill.Size = UDim2.fromScale(b - a, 1)
	end
	local function valueAt(x)
		local a = math.clamp((x - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1), 0, 1)
		local v = opts.min + a * (opts.max - opts.min)
		return math.floor(v / (opts.step or 1) + 0.5) * (opts.step or 1)
	end

	local hit = UI.new("TextButton", { Text = "", BackgroundTransparency = 1, AutoButtonColor = false, Size = UDim2.fromScale(1, 1), Parent = holder })
	hit.InputBegan:Connect(function(input)
		if input.UserInputType ~= Enum.UserInputType.MouseButton1 or not enabled then
			return
		end
		local v = valueAt(input.Position.X)
		local which = if math.abs(v - low) <= math.abs(v - high) then "low" else "high"
		local function set(x)
			local nv = valueAt(x)
			if which == "low" then
				low = math.min(nv, high)
			else
				high = math.max(nv, low)
			end
			render()
			if opts.onChange then
				opts.onChange(low, high)
			end
		end
		set(input.Position.X)
		UI.capture(root, function(pos)
			set(pos.X)
		end, function()
			if opts.onCommit then
				opts.onCommit(low, high)
			end
		end, hit)
	end)
	Theme.hook(holder, render)
	return {
		inst = holder,
		set = function(l, h)
			low, high = l, h
			render()
		end,
		setEnabled = function(v)
			enabled = v
			render()
		end,
	}
end

-------------------------------------------------------------------------------
-- Radio group. opts: items {{id,label}}, value, onChange, order
-------------------------------------------------------------------------------
function UI.radioGroup(parent: Instance, opts)
	local group = UI.frame(parent, { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = opts.order or 0 })
	UI.list(group, 2)
	local obj = { value = opts.value }
	local paints = {}
	for i, item in opts.items do
		local row = UI.new("TextButton", {
			Text = "",
			AutoButtonColor = false,
			BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, 28),
			LayoutOrder = i,
			Parent = group,
		})
		local ring = UI.frame(row, { Size = UDim2.fromOffset(18, 18), Position = UDim2.new(0, 0, 0.5, -9) })
		UI.corner(ring, 9)
		local ringStroke = UI.new("UIStroke", { Thickness = 2, Parent = ring })
		local dot = UI.box(ring, "accent", { Size = UDim2.fromOffset(8, 8), Position = UDim2.fromOffset(5, 5) }, 4)
		UI.label(row, { text = item[2], textSize = 14, weight = "Medium", position = UDim2.fromOffset(28, 0), size = UDim2.new(1, -28, 1, 0) })
		local function paint()
			local on = obj.value == item[1]
			ringStroke.Color = Theme.c(if on then "accent" else "text3")
			dot.Visible = on
		end
		Theme.hook(row, paint)
		paints[item[1]] = paint
		row.Activated:Connect(function()
			obj.set(item[1])
			if opts.onChange then
				opts.onChange(item[1])
			end
		end)
	end
	function obj.set(id)
		obj.value = id
		for _, p in paints do
			p()
		end
	end
	obj.inst = group
	return obj
end

-------------------------------------------------------------------------------
-- Checkbox. opts: label, value, onChange, order, hint
-------------------------------------------------------------------------------
function UI.checkbox(parent: Instance, opts)
	local value = opts.value == true
	local row = UI.new("TextButton", {
		Text = "",
		AutoButtonColor = false,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 28),
		LayoutOrder = opts.order or 0,
		Parent = parent,
	})
	local box = UI.frame(row, { Size = UDim2.fromOffset(16, 16), Position = UDim2.new(0, 1, 0.5, -8), BackgroundTransparency = 0 })
	UI.corner(box, 3)
	local stroke = UI.new("UIStroke", { Thickness = 1.5, Parent = box })
	local check = UI.icon(box, { name = "check", size = 14, color = "onAccent", position = UDim2.fromOffset(1, 1) })
	UI.label(row, { text = opts.label, textSize = 14, weight = "Medium", position = UDim2.fromOffset(28, 0), size = UDim2.new(1, -28, 1, 0) })
	local function paint()
		box.BackgroundColor3 = Theme.c(if value then "accent" else "field")
		stroke.Color = Theme.c(if value then "accent" else "text3")
		check.Visible = value
	end
	Theme.hook(row, paint)
	row.Activated:Connect(function()
		value = not value
		paint()
		if opts.onChange then
			opts.onChange(value)
		end
	end)
	return {
		inst = row,
		set = function(v)
			value = v
			paint()
		end,
		get = function()
			return value
		end,
	}
end

-------------------------------------------------------------------------------
-- Section header: title + optional "모두 보기 >" link
-------------------------------------------------------------------------------
function UI.sectionHeader(parent: Instance, opts)
	local row = UI.frame(parent, { Size = UDim2.new(1, 0, 0, 26), LayoutOrder = opts.order or 0 })
	UI.label(row, { text = opts.title, weight = "Bold", textSize = opts.textSize or 15, size = UDim2.new(1, -100, 1, 0) })
	if opts.linkText then
		UI.button(row, {
			text = opts.linkText,
			iconRight = "chevron-small-right",
			kind = "link",
			textSize = 13,
			autoX = true,
			size = UDim2.new(0, 0, 1, 0),
			position = UDim2.new(1, 0, 0, 0),
			anchor = Vector2.new(1, 0),
			onClick = opts.onLink,
		})
	end
	return row
end

function UI.section(parent: Instance, title: string?, order: number?)
	local f = UI.frame(parent, { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = order or 0 })
	UI.list(f, 8)
	if title then
		UI.label(f, { text = title, weight = "Bold", textSize = 15, order = 0 })
	end
	return f
end

function UI.divider(parent: Instance, order: number?)
	return UI.box(parent, "divider", { Size = UDim2.new(1, 0, 0, 1), LayoutOrder = order or 0 })
end

function UI.clear(frame: Instance)
	for _, c in frame:GetChildren() do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
end

-------------------------------------------------------------------------------
-- Skeletons: grey placeholder shapes that pulse while content loads, so a
-- section shows its shape right away instead of "loading..." text.
-------------------------------------------------------------------------------
local PULSE = TweenInfo.new(0.7, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)

function UI.skeleton(parent: Instance, props: { [string]: any }?, radius: number?): Frame
	local f = UI.box(parent, "thumb", props, radius or 6)
	f.Name = "Skeleton"
	local tween = TweenService:Create(f, PULSE, { BackgroundTransparency = 0.6 })
	tween:Play()
	f.Destroying:Connect(function()
		tween:Cancel()
	end)
	return f
end

-- A card-shaped skeleton for item grids (square thumbnail + two text lines).
function UI.skeletonCard(parent: Instance, order: number?): Frame
	local cell = UI.frame(parent, { LayoutOrder = order or 0, Name = "SkeletonCard" })
	local thumb = UI.skeleton(cell, { Size = UDim2.fromScale(1, 1) }, 8)
	UI.new("UIAspectRatioConstraint", { AspectRatio = 1, DominantAxis = Enum.DominantAxis.Width, Parent = thumb })
	UI.skeleton(cell, { Size = UDim2.new(0.8, 0, 0, 10), Position = UDim2.new(0, 0, 1, -28) }, 4)
	UI.skeleton(cell, { Size = UDim2.new(0.4, 0, 0, 10), Position = UDim2.new(0, 0, 1, -10) }, 4)
	return cell
end

-- n skeleton cards in a grid; returns a function that removes them
function UI.skeletonCards(grid: Instance, n: number, startOrder: number?): () -> ()
	local cells = {}
	for i = 1, n do
		table.insert(cells, UI.skeletonCard(grid, (startOrder or 100000) + i))
	end
	return function()
		for _, c in cells do
			c:Destroy()
		end
		table.clear(cells)
	end
end

-------------------------------------------------------------------------------
-- Item tags: Roblox's limited icon (with "#" for serialized / collectible
-- limiteds, like the Roblox UI) and an "in-game" tag for items that are only
-- handed out inside experiences.
-------------------------------------------------------------------------------
UI.LIMITED_ICON = { Image = "rbxassetid://79631388640574", ImageRectOffset = Vector2.new(232, 462), ImageRectSize = Vector2.new(32, 32) }

function UI.itemTag(thumb: GuiObject, item, z: number?): Frame
	local tag = UI.new("Frame", {
		Name = "ItemTag",
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.35,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 18),
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 4, 1, -4),
		ZIndex = z or 3,
		Parent = thumb,
	})
	UI.corner(tag, 5)
	UI.padding(tag, 3, 5, 0, 0)
	UI.list(tag, 2, true, Enum.VerticalAlignment.Center)
	if item.Limited then
		UI.new("ImageLabel", {
			BackgroundTransparency = 1,
			Image = UI.LIMITED_ICON.Image,
			ImageRectOffset = UI.LIMITED_ICON.ImageRectOffset,
			ImageRectSize = UI.LIMITED_ICON.ImageRectSize,
			Size = UDim2.fromOffset(14, 14),
			ZIndex = (z or 3) + 1,
			LayoutOrder = 1,
			Parent = tag,
		})
		if item.Limited == "LimitedU" then
			UI.new("TextLabel", {
				BackgroundTransparency = 1,
				Text = "#",
				FontFace = UI.font("Bold"),
				TextSize = 12,
				TextColor3 = Color3.fromRGB(255, 255, 255),
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromOffset(0, 14),
				ZIndex = (z or 3) + 1,
				LayoutOrder = 2,
				Parent = tag,
			})
		end
	end
	if item.InGameOnly then
		local l = UI.new("TextLabel", {
			BackgroundTransparency = 1,
			Text = "게임",
			FontFace = UI.font("SemiBold"),
			TextSize = 11,
			TextColor3 = Color3.fromRGB(255, 255, 255),
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, 14),
			ZIndex = (z or 3) + 1,
			LayoutOrder = 3,
			Parent = tag,
		})
		local _ = l
	end
	return tag
end

-- Keep a floating frame (viewport panel, cards) inside the viewport: a saved
-- position from a bigger window could leave it off screen. Moves it in when the
-- viewport or the frame changes size; the saved position itself is untouched.
function UI.keepOnScreen(frame: GuiObject, screen: LayerCollector)
	local function fix()
		local s = screen.AbsoluteSize
		if s.X <= 0 or s.Y <= 0 or not frame.Visible then
			return
		end
		local p = frame.AbsolutePosition - screen.AbsolutePosition
		local z = frame.AbsoluteSize
		local dx, dy = 0, 0
		if p.X + z.X > s.X then
			dx = s.X - (p.X + z.X)
		end
		if p.X + dx < 0 then
			dx = -p.X
		end
		if p.Y + z.Y > s.Y then
			dy = s.Y - (p.Y + z.Y)
		end
		if p.Y + dy < 0 then
			dy = -p.Y
		end
		if dx ~= 0 or dy ~= 0 then
			frame.Position += UDim2.fromOffset(math.floor(dx), math.floor(dy))
		end
	end
	screen:GetPropertyChangedSignal("AbsoluteSize"):Connect(fix)
	frame:GetPropertyChangedSignal("AbsoluteSize"):Connect(fix)
	frame:GetPropertyChangedSignal("Visible"):Connect(fix)
	task.defer(fix)
end

return UI
