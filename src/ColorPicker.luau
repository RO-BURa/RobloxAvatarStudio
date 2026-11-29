-- Modal HSV color picker: saturation/value square, hue bar, hex field.
local UI = require(script.Parent.UI)

local ColorPicker = {}

function ColorPicker.open(root: GuiObject, initial: Color3, onApply: (Color3) -> ())
	local h, s, v = initial:ToHSV()
	local modal = UI.modal(root, { title = "색 직접 고르기", width = 320, height = 390, footer = true })
	local body = modal.body

	-- saturation / value square
	local sv = UI.new("TextButton", {
		Text = "",
		AutoButtonColor = false,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 180),
		LayoutOrder = 1,
		Parent = body,
	})
	UI.corner(sv, 6)
	local white = UI.new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, Parent = sv })
	UI.corner(white, 6)
	UI.new("UIGradient", { Transparency = NumberSequence.new(0, 1), Parent = white })
	local black = UI.new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BorderSizePixel = 0, Parent = sv })
	UI.corner(black, 6)
	UI.new("UIGradient", { Transparency = NumberSequence.new(1, 0), Rotation = 90, Parent = black })
	local svCursor = UI.new("Frame", {
		Size = UDim2.fromOffset(14, 14),
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundTransparency = 1,
		ZIndex = 3,
		Parent = sv,
	})
	UI.corner(svCursor, 7)
	UI.new("UIStroke", { Color = Color3.new(1, 1, 1), Thickness = 2, Parent = svCursor })

	-- hue bar
	local hue = UI.new("TextButton", {
		Text = "",
		AutoButtonColor = false,
		BorderSizePixel = 0,
		BackgroundColor3 = Color3.new(1, 1, 1),
		Size = UDim2.new(1, 0, 0, 14),
		LayoutOrder = 2,
		Parent = body,
	})
	UI.corner(hue, 7)
	local keys = {}
	for i = 0, 6 do
		table.insert(keys, ColorSequenceKeypoint.new(i / 6, Color3.fromHSV((i / 6) % 1, 1, 1)))
	end
	UI.new("UIGradient", { Color = ColorSequence.new(keys), Parent = hue })
	local hueCursor = UI.new("Frame", {
		Size = UDim2.fromOffset(6, 18),
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		ZIndex = 3,
		Parent = hue,
	})
	UI.corner(hueCursor, 3)
	UI.new("UIStroke", { Color = Color3.new(0, 0, 0), Transparency = 0.5, Parent = hueCursor })

	-- preview + hex
	local row = UI.frame(body, { Size = UDim2.new(1, 0, 0, 36), LayoutOrder = 3 })
	local swatch = UI.new("Frame", { Size = UDim2.fromOffset(36, 36), BorderSizePixel = 0, Parent = row })
	UI.corner(swatch, 18)
	UI.stroke(swatch, "border")
	local hexBox = UI.input(row, { placeholder = "#RRGGBB", size = UDim2.new(1, -48, 1, 0), position = UDim2.fromOffset(48, 0) })

	local function current(): Color3
		return Color3.fromHSV(h, s, v)
	end
	local function render(skipHex: boolean?)
		sv.BackgroundColor3 = Color3.fromHSV(h, 1, 1)
		svCursor.Position = UDim2.fromScale(s, 1 - v)
		hueCursor.Position = UDim2.fromScale(h, 0.5)
		swatch.BackgroundColor3 = current()
		if not skipHex then
			hexBox.Text = "#" .. current():ToHex():upper()
		end
	end

	local function dragOn(target: GuiObject, set: (Vector2) -> ())
		target.InputBegan:Connect(function(input)
			if input.UserInputType ~= Enum.UserInputType.MouseButton1 then
				return
			end
			set(Vector2.new(input.Position.X, input.Position.Y))
			UI.capture(root, set, function() end, target)
		end)
	end
	dragOn(sv, function(p)
		local rel = (p - sv.AbsolutePosition) / sv.AbsoluteSize
		s = math.clamp(rel.X, 0, 1)
		v = 1 - math.clamp(rel.Y, 0, 1)
		render()
	end)
	dragOn(hue, function(p)
		h = math.clamp((p.X - hue.AbsolutePosition.X) / hue.AbsoluteSize.X, 0, 0.999)
		render()
	end)
	hexBox.FocusLost:Connect(function()
		local ok, c = pcall(Color3.fromHex, (hexBox.Text:gsub("#", ""):gsub("%s", "")))
		if ok then
			h, s, v = c:ToHSV()
			render(true)
		else
			render()
		end
	end)

	UI.button(modal.footer, { text = "취소", kind = "ghost", size = UDim2.new(0, 90, 1, 0), onClick = modal.close })
	UI.button(modal.footer, {
		text = "적용",
		kind = "primary",
		size = UDim2.new(0, 110, 1, 0),
		position = UDim2.new(1, 0, 0, 0),
		anchor = Vector2.new(1, 0),
		onClick = function()
			local c = current()
			modal.close()
			onApply(c)
		end,
	})
	render()
	return modal
end

return ColorPicker
