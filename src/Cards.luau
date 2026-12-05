-- Floating viewport cards opened from the panel:
--   * layered clothing order (drag rows to reorder)
--   * accessory fine-tuning (position / rotation / scale)
-- Cards are anchored at their bottom-right corner, draggable by the ⠿ grip,
-- and remember where they were left.
local UI = require(script.Parent.UI)
local Theme = require(script.Parent.Theme)
local Catalog = require(script.Parent.Catalog)
local TweenService = game:GetService("TweenService")

local Cards = {}

local AXIS_COLORS = { Color3.fromRGB(235, 87, 87), Color3.fromRGB(80, 200, 120), Color3.fromRGB(70, 140, 255) }

-- Generic floating card. returns {card, body, open, close, toggle, isOpen, setTitle}
local function floatCard(host, Store, id: string, title: string, width: number, height: number, defaultOffset: Vector2)
	local screen = host.overlayGui()
	local saved = Store.window(id)
	local card = UI.sheet(screen, {
		Name = id,
		Size = UDim2.fromOffset(width, height),
		AnchorPoint = Vector2.new(1, 1),
		Position = if saved.x then UDim2.fromOffset(saved.x, saved.y) else UDim2.new(1, -defaultOffset.X, 1, -defaultOffset.Y),
		Visible = false,
		ZIndex = 5,
	}, 10)
	card:SetAttribute("ASRoot", true)
	UI.keepOnScreen(card, screen)

	local head = UI.frame(card, { Size = UDim2.new(1, 0, 0, 36) })
	UI.padding(head, 6, 6, 0, 0)
	local grip = UI.new("TextButton", { Text = "", BackgroundTransparency = 1, Size = UDim2.fromOffset(20, 36), Parent = head })
	UI.icon(grip, { name = "six-dots-two-column-grid", size = 14, color = "text3", position = UDim2.new(0, 3, 0.5, -7) })
	UI.tooltip(grip, "드래그해서 옮기기")
	local titleLabel = UI.label(head, { text = title, weight = "SemiBold", textSize = 13, position = UDim2.fromOffset(24, 0), size = UDim2.new(1, -60, 1, 0) })
	local obj = {}
	UI.iconButton(head, { icon = "x", size = 26, iconSize = 15, position = UDim2.new(1, 0, 0.5, 0), anchor = Vector2.new(1, 0.5), tooltip = "닫기", onClick = function()
		obj.close()
	end })
	UI.box(card, "divider", { Size = UDim2.new(1, 0, 0, 1), Position = UDim2.fromOffset(0, 36) })
	local body = UI.frame(card, { Size = UDim2.new(1, 0, 1, -37), Position = UDim2.fromOffset(0, 37), ClipsDescendants = true })

	grip.InputBegan:Connect(function(input)
		if input.UserInputType ~= Enum.UserInputType.MouseButton1 then
			return
		end
		local start = Vector2.new(input.Position.X, input.Position.Y)
		local br = card.AbsolutePosition + card.AbsoluteSize -- bottom-right corner
		UI.capture(screen, function(pos)
			local v = screen.AbsoluteSize
			local x = math.clamp(br.X + (pos.X - start.X), card.AbsoluteSize.X, v.X)
			local y = math.clamp(br.Y + (pos.Y - start.Y), card.AbsoluteSize.Y, v.Y)
			card.Position = UDim2.fromOffset(x, y)
		end, function()
			saved.x, saved.y = card.Position.X.Offset, card.Position.Y.Offset
			Store.save()
		end, grip)
	end)

	local listeners, closeListeners = {}, {}
	function obj.open()
		card.Visible = true
		saved.open = true
		Store.save()
		for _, fn in listeners do
			task.spawn(fn)
		end
	end
	function obj.close()
		card.Visible = false
		saved.open = false
		Store.save()
		for _, fn in closeListeners do
			task.spawn(fn)
		end
	end
	function obj.onClose(fn)
		table.insert(closeListeners, fn)
	end
	function obj.toggle()
		if card.Visible then
			obj.close()
		else
			obj.open()
		end
	end
	function obj.isOpen()
		return card.Visible
	end
	function obj.onOpen(fn)
		table.insert(listeners, fn)
	end
	function obj.setTitle(t)
		titleLabel.Text = t
	end
	obj.card = card
	obj.body = body
	obj.restore = function()
		if saved.open then
			obj.open()
		end
	end
	return obj
end

-------------------------------------------------------------------------------
-- Layered clothing order
-------------------------------------------------------------------------------
function Cards.layerOrder(host, ctx)
	local Rig, Store = ctx.Rig, ctx.Store
	local c = floatCard(host, Store, "card_layers", "레이어 의상 순서", 280, 340, Vector2.new(16, 70))
	local body = c.body
	local hint = UI.label(body, {
		text = "위 = 바깥쪽 · 아래 = 몸쪽. ⠿ 를 끌어서 순서 변경",
		textSize = 11,
		color = "text3",
		position = UDim2.fromOffset(12, 6),
		size = UDim2.new(1, -24, 0, 16),
	})
	local _ = hint
	local listFrame = UI.scroll(body, { Size = UDim2.new(1, 0, 1, -28), Position = UDim2.fromOffset(0, 26) })
	UI.padding(listFrame, 8, 8, 4, 8)
	UI.list(listFrame, GAP)
	local status = UI.label(body, { text = "", textSize = 11, color = "text2", position = UDim2.new(0, 12, 1, -18), size = UDim2.new(1, -24, 0, 16) })
	local ROW_H, GAP = 44, 4
	local STEP = ROW_H + GAP
	local dragging = false
	local function tween(inst: Instance, goal, t: number)
		TweenService:Create(inst, TweenInfo.new(t, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), goal):Play()
	end

	local rows = {} -- {frame, entry}
	local token = 0

	local function render()
		token += 1
		local my = token
		UI.clear(listFrame)
		table.clear(rows)
		if not c.isOpen() then
			return
		end
		local desc = Rig.currentDescription()
		if not Rig.target or not desc then
			UI.label(listFrame, { text = "뷰포트에서 리그를 선택하세요", textSize = 12, color = "text3" })
			return
		end
		local layered = {}
		for _, a in desc:GetAccessories(true) do
			if a.IsLayered then
				table.insert(layered, a)
			end
		end
		-- outermost (highest order) first
		table.sort(layered, function(a, b)
			return (a.Order or 0) > (b.Order or 0)
		end)
		if #layered == 0 then
			UI.label(listFrame, { text = "레이어드(3D) 의상을 입고 있지 않음", textSize = 12, color = "text3", wrap = true, autoY = true })
			return
		end
		local names = {}
		for i, a in layered do
			-- slot keeps the list layout fixed; the visible row inside it slides around while dragging
			local slot = UI.frame(listFrame, { Size = UDim2.new(1, 0, 0, ROW_H), LayoutOrder = i })
			local row = UI.box(slot, "surface", { Size = UDim2.fromScale(1, 1) }, 8)
			local grip = UI.new("TextButton", { Text = "", BackgroundTransparency = 1, Size = UDim2.new(0, 24, 1, 0), Parent = row })
			UI.icon(grip, { name = "six-dots-two-column-grid", size = 14, color = "text2", position = UDim2.new(0, 6, 0.5, -7) })
			local th = UI.box(row, "thumb", { Size = UDim2.fromOffset(34, 34), Position = UDim2.fromOffset(26, 5) }, 6)
			UI.new("ImageLabel", { BackgroundTransparency = 1, Image = ("rbxthumb://type=Asset&id=%d&w=150&h=150"):format(a.AssetId), Size = UDim2.fromScale(1, 1), Parent = th })
			names[a.AssetId] = UI.label(row, { text = "#" .. a.AssetId, textSize = 12, weight = "Medium", position = UDim2.fromOffset(66, 5), size = UDim2.new(1, -74, 0, 17) })
			local assetType = Rig.ACCESSORY_REVERSE[a.AccessoryType.Name] or ""
			UI.label(row, { text = (Rig.TYPE_LABEL[assetType] or assetType) .. "  ·  " .. i .. "번째", textSize = 11, color = "text3", position = UDim2.fromOffset(66, 23), size = UDim2.new(1, -74, 0, 15) })
			table.insert(rows, { slot = slot, frame = row, entry = a, shift = 0 })

			grip.InputBegan:Connect(function(input)
				if input.UserInputType ~= Enum.UserInputType.MouseButton1 or dragging then
					return
				end
				dragging = true
				local from = i
				local target = i
				local n = #rows
				local startY = UI.mousePosition(c.card).Y
				-- lift the dragged row above its siblings
				slot.ZIndex = 10
				local lift = UI.new("UIStroke", { Thickness = 1.5, Color = Theme.accent(), ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = row })
				tween(row, { BackgroundTransparency = 0.15 }, 0.1)
				UI.capture(c.card, function(pos)
					local dy = math.clamp(pos.Y - startY, -(from - 1) * STEP, (n - from) * STEP)
					row.Position = UDim2.fromOffset(0, dy)
					target = math.clamp(from + math.floor(dy / STEP + 0.5), 1, n)
					-- the rows between the old and new slot slide out of the way
					for k, r in rows do
						if k ~= from then
							local shift = 0
							if from < target and k > from and k <= target then
								shift = -STEP
							elseif target < from and k >= target and k < from then
								shift = STEP
							end
							if r.shift ~= shift then
								r.shift = shift
								tween(r.frame, { Position = UDim2.fromOffset(0, shift) }, 0.15)
							end
						end
					end
				end, function()
					dragging = false
					lift:Destroy()
					tween(row, { Position = UDim2.fromOffset(0, (target - from) * STEP), BackgroundTransparency = 0 }, 0.12)
					task.delay(0.12, function()
						if slot.Parent then
							slot.ZIndex = 1
						end
					end)
					if target == from then
						return
					end
					-- new visual order (outer -> inner)
					local order = {}
					for _, r in rows do
						table.insert(order, r.entry.AssetId)
					end
					local moved = table.remove(order, from)
					table.insert(order, target, moved)
					-- keep the slid rows in place (labels follow) until the rig rebuilds the list
					status.Text = "적용 중..."
					task.spawn(function()
						local ok, err = Rig.edit("Layer order", function(d)
							local list = d:GetAccessories(true)
							local n = #order
							for _, entry in list do
								local idx = table.find(order, entry.AssetId)
								if entry.IsLayered and idx then
									entry.Order = n - idx + 1 -- bottom of the list = lowest order = closest to body
								end
							end
							d:SetAccessories(list, true)
						end)
						status.Text = if ok then "순서를 바꿨음" else "실패: " .. tostring(err)
						if not ok then
							render() -- snap rows back
						end
					end)
				end, grip)
			end)
		end
		task.spawn(function()
			local ids = {}
			for _, a in layered do
				table.insert(ids, a.AssetId)
			end
			-- names can fail to load (rate limits): retry the missing ones a few times
			for attempt = 1, 4 do
				local missing = {}
				for _, id in ids do
					if names[id] and string.sub(names[id].Text, 1, 1) == "#" then
						table.insert(missing, id)
					end
				end
				if #missing == 0 then
					break
				end
				if attempt > 1 then
					task.wait(attempt * 3)
				end
				local details = Catalog.assetDetails(missing)
				if my ~= token then
					return
				end
				for id, l in names do
					if details[id] then
						l.Text = details[id].Name
					end
				end
			end
		end)
	end

	Rig.changed:Connect(function()
		if c.isOpen() then
			render()
		end
	end)
	c.onOpen(render)
	c.render = render
	return c
end

-------------------------------------------------------------------------------
-- Accessory fine-tuning
-------------------------------------------------------------------------------
function Cards.accessoryAdjust(host, ctx)
	local Rig, Store = ctx.Rig, ctx.Store
	local c = floatCard(host, Store, "card_accessory", "액세서리 미세 조정", 300, 470, Vector2.new(312, 70))
	local body = c.body
	local picker = UI.scroll(body, {
		Size = UDim2.new(1, 0, 0, 64),
		ScrollingDirection = Enum.ScrollingDirection.X,
		AutomaticCanvasSize = Enum.AutomaticSize.X,
		ScrollBarThickness = 3,
	})
	UI.padding(picker, 10, 10, 8, 6)
	UI.list(picker, 6, true)
	local editor = UI.scroll(body, { Size = UDim2.new(1, 0, 1, -64 - 40), Position = UDim2.fromOffset(0, 64) })
	UI.padding(editor, 12, 12, 4, 8)
	UI.list(editor, 4)
	local footer = UI.frame(body, { Size = UDim2.new(1, 0, 0, 40), Position = UDim2.new(0, 0, 1, -40) })
	UI.padding(footer, 10, 10, 6, 8)
	local status = UI.label(footer, { text = "", textSize = 11, color = "text2", size = UDim2.new(1, -90, 1, 0) })

	-- selection: catalog entry (by asset id) or a custom Accessory instance
	local token = 0
	if ctx.accTool then
		ctx.accTool.status:Connect(function(text)
			status.Text = text
		end)
	end

	local function select(kind: string, value)
		if kind == "custom" then
			ctx.accSelectedId, ctx.accSelectedCustom = nil, value
		else
			ctx.accSelectedId, ctx.accSelectedCustom = value, nil
		end
		if ctx.accTool then
			ctx.accTool.refresh()
		end
	end
	function c.selectCustom(acc: Accessory)
		select("custom", acc)
		c.open()
		c.render()
	end

	local function applyCatalog(label: string, mutate: (any) -> ())
		local id = ctx.accSelectedId
		status.Text = "적용 중..."
		task.spawn(function()
			local ok, err = Rig.edit(label, function(d)
				local list = d:GetAccessories(true)
				for _, entry in list do
					if entry.AssetId == id and not entry.IsLayered then
						mutate(entry)
					end
				end
				d:SetAccessories(list, true)
			end)
			status.Text = if ok then "적용했음" else "실패: " .. tostring(err)
		end)
	end

	local render
	-- values: pos, rot, scale; commit(key, Vector3)
	local function renderEditor(title: string, values, bounds, commit, note: string?)
		UI.clear(editor)
		if not values then
			UI.label(editor, { text = title, textSize = 12, color = "text3", wrap = true, autoY = true })
			return
		end
		UI.label(editor, {
			text = note or "패널의 이동 · 회전 · 크기 버튼으로 뷰포트에서 화살표로 직접 조정할 수도 있음",
			textSize = 11,
			color = "text3",
			wrap = true,
			autoY = true,
			order = 1,
		})
		if not ctx.accSelectedCustom then
			UI.checkbox(editor, {
				label = "Roblox 허용 범위로 제한",
				value = not Store.pref("refineFree"),
				order = 2,
				onChange = function(v)
					Store.setPref("refineFree", not v)
					Rig.refineFree = not v
					render()
				end,
			})
		end
		local scaleSliders = {}
		local current = { Position = values.pos, Rotation = values.rot, Scale = values.scale }
		local function group(order, gtitle, key, lo: Vector3, hi: Vector3, step, fmt)
			UI.label(editor, { text = gtitle, weight = "Bold", textSize = 12, color = "text2", order = order })
			for i, axis in { "X", "Y", "Z" } do
				local s = UI.slider(editor, c.card, {
					label = "      " .. axis,
					min = lo[axis],
					max = hi[axis],
					step = step,
					value = current[key][axis],
					order = order + i,
					format = fmt,
					onCommit = function(v)
						local cur = current[key]
						local x, y, z = cur.X, cur.Y, cur.Z
						if key == "Scale" and Store.pref("lockScale") then
							x, y, z = v, v, v
							for _, other in scaleSliders do
								other.set(v)
							end
						elseif i == 1 then
							x = v
						elseif i == 2 then
							y = v
						else
							z = v
						end
						current[key] = Vector3.new(x, y, z)
						commit(key, current[key], current)
					end,
				})
				local tag = UI.new("Frame", { Size = UDim2.fromOffset(3, 12), Position = UDim2.fromOffset(0, 3), BackgroundColor3 = AXIS_COLORS[i], BorderSizePixel = 0, Parent = s.inst })
				UI.corner(tag, 2)
				if key == "Scale" then
					table.insert(scaleSliders, s)
				end
			end
		end
		group(10, "위치 (스터드)", "Position", bounds.lo.pos, bounds.hi.pos, 0.01, function(v)
			return string.format("%.2f", v)
		end)
		group(20, "회전 (도)", "Rotation", bounds.lo.rot, bounds.hi.rot, 1, function(v)
			return string.format("%d°", math.floor(v + 0.5))
		end)
		group(30, "크기 (배)", "Scale", bounds.lo.scale, bounds.hi.scale, 0.01, function(v)
			return string.format("%.2fx", v)
		end)
		UI.checkbox(editor, {
			label = "크기 비율 유지 (XYZ 같이)",
			value = Store.pref("lockScale"),
			order = 40,
			onChange = function(v)
				Store.setPref("lockScale", v)
			end,
		})
		UI.button(editor, {
			text = "조정 초기화",
			icon = "arrow-spin-counter-clockwise",
			kind = "secondary",
			size = UDim2.new(1, 0, 0, 30),
			order = 41,
			textSize = 12,
			onClick = function()
				commit("reset", nil, nil)
			end,
		})
	end

	local function chip(order: number, selected: boolean, image: string?, label: string, tip: string, onClick)
		local b = UI.new("TextButton", { Text = "", AutoButtonColor = false, BorderSizePixel = 0, Size = UDim2.fromOffset(48, 48), LayoutOrder = order, Parent = picker })
		UI.corner(b, 8)
		Theme.bind(b, "BackgroundColor3", "thumb")
		local ring = UI.new("UIStroke", { ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Thickness = 2, Parent = b })
		Theme.bind(ring, "Color", "accent")
		ring.Transparency = if selected then 0 else 1
		if image then
			UI.new("ImageLabel", { BackgroundTransparency = 1, Image = image, Size = UDim2.new(1, -6, 1, -6), Position = UDim2.fromOffset(3, 3), Parent = b })
		else
			UI.icon(b, { name = "cube", size = 20, color = "text2", position = UDim2.new(0.5, -10, 0, 7) })
			UI.label(b, { text = label, textSize = 9, color = "text2", align = Enum.TextXAlignment.Center, size = UDim2.new(1, -4, 0, 12), position = UDim2.new(0, 2, 1, -16) })
		end
		UI.tooltip(b, tip)
		b.Activated:Connect(onClick)
	end

	function render()
		token += 1
		UI.clear(picker)
		if not c.isOpen() then
			return
		end
		local desc = Rig.currentDescription()
		if not Rig.target or not desc then
			UI.label(picker, { text = "리그를 선택하세요", textSize = 12, color = "text3", autoX = true, size = UDim2.new(0, 0, 1, 0) })
			renderEditor("리그를 선택하세요", nil)
			return
		end
		local catalog = {}
		for _, a in desc:GetAccessories(true) do
			if not a.IsLayered then
				table.insert(catalog, a)
			end
		end
		local customs = Rig.customAccessories(Rig.target)
		if #catalog == 0 and #customs == 0 then
			UI.label(picker, { text = "액세서리를 입고 있지 않음", textSize = 12, color = "text3", autoX = true, size = UDim2.new(0, 0, 1, 0) })
			renderEditor("액세서리를 입고 있지 않음", nil)
			return
		end
		-- keep or pick a selection
		local selEntry, selCustom = nil, nil
		for _, a in catalog do
			if a.AssetId == ctx.accSelectedId then
				selEntry = a
			end
		end
		if ctx.accSelectedCustom and table.find(customs, ctx.accSelectedCustom) then
			selCustom = ctx.accSelectedCustom
		end
		if not selEntry and not selCustom then
			if catalog[1] then
				selEntry = catalog[1]
				select("catalog", selEntry.AssetId)
			else
				selCustom = customs[1]
				select("custom", selCustom)
			end
		end

		for i, a in catalog do
			local assetType = Rig.ACCESSORY_REVERSE[a.AccessoryType.Name] or ""
			chip(i, a == selEntry, ("rbxthumb://type=Asset&id=%d&w=150&h=150"):format(a.AssetId), "", Rig.TYPE_LABEL[assetType] or assetType, function()
				select("catalog", a.AssetId)
				render()
			end)
		end
		for i, acc in customs do
			chip(100 + i, acc == selCustom, nil, acc.Name, "커스텀 · " .. acc.Name, function()
				select("custom", acc)
				render()
			end)
		end

		if selEntry then
			local assetType = Rig.ACCESSORY_REVERSE[selEntry.AccessoryType.Name] or ""
			local bounds = Rig.refineBounds(assetType)
			if not bounds then
				renderEditor(
					("Roblox 규칙상 %s 은(는) 조정할 수 없음. 아래 체크를 풀거나 설정의 '착용 한도 무시'를 켜면 조정 가능."):format(Rig.TYPE_LABEL[assetType] or assetType),
					nil
				)
				UI.checkbox(editor, {
					label = "Roblox 허용 범위로 제한",
					value = true,
					order = 2,
					onChange = function(v)
						Store.setPref("refineFree", not v)
						Rig.refineFree = not v
						render()
					end,
				})
				return
			end
			renderEditor("", {
				pos = selEntry.Position or Vector3.zero,
				rot = selEntry.Rotation or Vector3.zero,
				scale = selEntry.Scale or Vector3.one,
			}, bounds, function(key, value)
				applyCatalog("Adjust accessory", function(e)
					if key == "reset" then
						e.Position, e.Rotation, e.Scale = Vector3.zero, Vector3.zero, Vector3.one
					else
						e[key] = value
					end
				end)
			end)
		else
			local acc = selCustom :: Accessory
			local pos, rot, scale = Rig.customOffset(acc)
			local free = {
				lo = { pos = Vector3.new(-3, -3, -3), rot = Vector3.new(-180, -180, -180), scale = Vector3.new(0.1, 0.1, 0.1) },
				hi = { pos = Vector3.new(3, 3, 3), rot = Vector3.new(180, 180, 180), scale = Vector3.new(4, 4, 4) },
			}
			renderEditor("", { pos = pos, rot = rot, scale = scale }, free, function(key, _, current)
				if key == "reset" then
					Rig.setCustomOffset(acc, Vector3.zero, Vector3.zero, Vector3.one)
				else
					Rig.setCustomOffset(acc, current.Position, current.Rotation, current.Scale)
				end
				status.Text = "적용했음 (커스텀)"
			end, "커스텀 액세서리: 값은 액세서리 자체에 저장됨 (Roblox 범위 제한 없음)")
		end
	end

	Rig.changed:Connect(function()
		if c.isOpen() and not Rig.busy then
			render()
		end
	end)
	c.onOpen(render)
	c.onClose(function()
		if ctx.accTool then
			ctx.accTool.setMode(nil)
		end
	end)
	c.render = render
	return c
end

return Cards
