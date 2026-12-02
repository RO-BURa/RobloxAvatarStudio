-- Avatar editor: rig preview, wearing list, skin, body shape, import, outfits.
local StudioService = game:GetService("StudioService")
local UserService = game:GetService("UserService")

local UI = require(script.Parent.UI)
local Theme = require(script.Parent.Theme)
local Catalog = require(script.Parent.Catalog)
local Util = require(script.Parent.Util)
local Preview = require(script.Parent.Preview)
local ColorPicker = require(script.Parent.ColorPicker)
local Anim = require(script.Parent.Anim)

local HEADER_H = 44
local PREVIEW_H = 250
local FOOTER_H = 28

local SKIN_TONES = {
	Color3.fromRGB(255, 224, 189),
	Color3.fromRGB(255, 204, 153),
	Color3.fromRGB(234, 184, 146),
	Color3.fromRGB(215, 160, 120),
	Color3.fromRGB(204, 142, 105),
	Color3.fromRGB(175, 117, 82),
	Color3.fromRGB(160, 95, 53),
	Color3.fromRGB(124, 92, 70),
	Color3.fromRGB(105, 64, 40),
	Color3.fromRGB(86, 66, 54),
	Color3.fromRGB(58, 40, 30),
	Color3.fromRGB(253, 234, 141),
	Color3.fromRGB(245, 205, 48),
	Color3.fromRGB(242, 243, 243),
	Color3.fromRGB(229, 228, 223),
	Color3.fromRGB(163, 162, 165),
	Color3.fromRGB(99, 95, 98),
	Color3.fromRGB(27, 42, 53),
	Color3.fromRGB(196, 40, 28),
	Color3.fromRGB(255, 102, 204),
	Color3.fromRGB(140, 91, 159),
	Color3.fromRGB(13, 105, 172),
	Color3.fromRGB(180, 210, 228),
	Color3.fromRGB(75, 151, 75),
}

local Editor = {}

function Editor.mount(gui: GuiObject, ctx)
	local Rig, Store = ctx.Rig, ctx.Store
	local connections = {}
	local function conn(c)
		table.insert(connections, c)
		return c
	end

	local root = UI.box(gui, "bg", { Name = "EditorRoot", ClipsDescendants = true })
	local status -- forward

	---------------------------------------------------------------------------
	-- Header
	---------------------------------------------------------------------------
	ctx.pageHeader(root, "아바타 편집")
	UI.box(root, "divider", { Size = UDim2.new(1, 0, 0, 1), Position = UDim2.fromOffset(0, HEADER_H) })

	---------------------------------------------------------------------------
	-- Preview
	---------------------------------------------------------------------------
	local previewObj = Preview.new(root, {
		size = UDim2.new(1, -24, 0, PREVIEW_H),
		position = UDim2.fromOffset(12, HEADER_H + 12),
		root = root,
		background = "rbxasset://textures/AvatarEditorImages/AvatarEditor.png",
	})
	local preview = previewObj.inst

	local previewName = UI.label(preview, { text = "", weight = "Bold", textSize = 15, color = "onImage", size = UDim2.new(1, -60, 0, 20), position = UDim2.fromOffset(12, 10) })
	local previewSub = UI.label(preview, { text = "", textSize = 12, color = "onImage2", size = UDim2.new(1, -60, 0, 16), position = UDim2.fromOffset(12, 30) })
	previewName.ZIndex = 3
	previewSub.ZIndex = 3
	local focusButton
	focusButton = UI.iconButton(preview, {
		icon = "three-dots-horizontal",
		iconColor = "onImage",
		size = 30,
		position = UDim2.new(1, -8, 0, 8),
		anchor = Vector2.new(1, 0),
		tooltip = "더 보기",
		onClick = function()
			if not Rig.target then
				return
			end
			local pop = UI.popover(root, focusButton.inst, { width = 250 })
			local function entry(order, icon, text, fn)
				UI.button(pop.panel, {
					text = text,
					icon = icon,
					kind = "ghost",
					align = Enum.HorizontalAlignment.Left,
					size = UDim2.new(1, 0, 0, 32),
					order = order,
					textSize = 13,
					onClick = function()
						pop.close()
						fn()
					end,
				})
			end
			local to = if Rig.rigType() == "R6" then "R15" else "R6"
			entry(1, "two-arrows-left-right", to .. "(으)로 변환", function()
				status.set(to .. "(으)로 변환 중...")
				task.spawn(function()
					local ok, err = Rig.convert(to)
					status.set(if ok then to .. "(으)로 변환했음" else "변환 실패: " .. tostring(err), if ok then "ok" else "error", 3)
				end)
			end)
			entry(2, "floppy-disk", "현재 모습 저장", function()
				ctx.selectTab("avatars")
				if ctx.promptSaveLook then
					ctx.promptSaveLook("pc")
				end
			end)
			entry(3, "frame-camera-center", "Studio 카메라를 이 리그로", function()
				Util.focusCamera(Rig.target)
			end)
			entry(4, "pin", "포즈 고정 (재생 중인 자세 저장)", function()
				local ok, err = Anim.bakePose(Rig.target)
				status.set(if ok then "포즈를 고정했음 (Ctrl+Z로 되돌리기)" else tostring(err), if ok then "ok" else "warn", 5)
			end)
			entry(5, "arrow-spin-counter-clockwise", "남은 포즈 초기화", function()
				Anim.resetRig(Rig.target)
			end)
			entry(6, "three-stacked-squares-tilted", "레이어 의상 순서", function()
				ctx.openLayerCard()
			end)
			entry(7, "two-sliders-vertical", "액세서리 미세 조정", function()
				ctx.openAccessoryCard()
			end)
		end,
	})
	focusButton.inst.ZIndex = 4
	local hint = UI.label(preview, {
		text = "드래그: 회전 · 휠: 확대/축소",
		textSize = 11,
		color = "onImage2",
		align = Enum.TextXAlignment.Right,
		size = UDim2.new(1, -24, 0, 14),
		position = UDim2.new(0, 12, 1, -22),
	})
	hint.ZIndex = 3

	local empty = UI.frame(preview, { Size = UDim2.new(1, -40, 0, 100), Position = UDim2.new(0, 20, 0.5, -50), ZIndex = 3 })
	UI.list(empty, 10, false, Enum.VerticalAlignment.Center, Enum.HorizontalAlignment.Center)
	UI.icon(empty, { name = "person-standing", size = 28, color = "text3", order = 0 })
	UI.label(empty, { text = "뷰포트에서 리그를 선택하거나 새로 만드세요", wrap = true, align = Enum.TextXAlignment.Center, color = "text2", textSize = 13, autoY = true, order = 1 })

	local lastPreviewTarget = nil
	local rebuildQueued = false
	local function rebuildPreview()
		if rebuildQueued then
			return
		end
		rebuildQueued = true
		task.delay(0.12, function()
			rebuildQueued = false
			local model = Rig.target
			empty.Visible = model == nil
			hint.Visible = model ~= nil
			focusButton.inst.Visible = model ~= nil
			if not model then
				previewName.Text = ""
				previewSub.Text = ""
				previewObj.setModel(nil)
				lastPreviewTarget = nil
				return
			end
			previewName.Text = model.Name
			previewSub.Text = ("%s · 착용 %d개%s"):format(
				Rig.rigType(),
				#Rig.wearing(Rig.currentDescription()),
				if Rig.hasDescription() then "" else " · HumanoidDescription 없음"
			)
			local archivable = model.Archivable
			model.Archivable = true
			local ok, c = pcall(model.Clone, model)
			model.Archivable = archivable
			if ok and c then
				-- keep the user's orbit/zoom while editing the same rig
				previewObj.setModel(c, lastPreviewTarget == model)
				lastPreviewTarget = model
				-- mirror emotes / poses playing on the real rig
				previewObj.follow(model, function()
					return Anim.state.playing and not Anim.state.paused
				end)
				previewObj.syncOnce()
			end
		end)
	end

	---------------------------------------------------------------------------
	-- Tabs, pages, footer
	---------------------------------------------------------------------------
	local TAB_Y = HEADER_H + 12 + PREVIEW_H + 8
	local pages, refreshers = {}, {}
	local currentTab = "wearing"

	local function showTab(id)
		currentTab = id
		for pid, p in pages do
			p.Visible = pid == id
		end
		if refreshers[id] then
			refreshers[id]()
		end
	end

	local tabs = UI.tabs(root, {
		items = { { "wearing", "착용 중" }, { "skin", "피부" }, { "body", "체형" } },
		value = currentTab,
		size = UDim2.new(1, -24, 0, 34),
		position = UDim2.fromOffset(12, TAB_Y),
		onChange = showTab,
	})

	local function page(id)
		local p = UI.scroll(root, {
			Size = UDim2.new(1, 0, 1, -(TAB_Y + 34 + FOOTER_H)),
			Position = UDim2.fromOffset(0, TAB_Y + 34),
			Visible = id == currentTab,
		})
		UI.padding(p, 12, 12, 12, 16)
		UI.list(p, 12)
		pages[id] = p
		return p
	end

	local footer = UI.box(root, "titlebar", { Size = UDim2.new(1, 0, 0, FOOTER_H), Position = UDim2.new(0, 0, 1, -FOOTER_H) })
	UI.padding(footer, 10, 6, 0, 0)
	status = ctx.rigFooter(footer, root)

	local function needRig(): boolean
		if not Rig.target then
			status.set("대상 리그가 없음 — 뷰포트에서 리그를 선택", "warn", 4)
			return false
		end
		return true
	end

	local function runEdit(label: string, okText: string?, mutate)
		if not needRig() then
			return
		end
		task.spawn(function()
			local ok, err = Rig.edit(label, mutate)
			if ok then
				if okText then
					status.set(okText, "ok", 2)
				end
			else
				status.set("실패: " .. tostring(err), "error")
			end
		end)
	end

	local function rowCard(parent, order, height)
		return UI.box(parent, "surface", { Size = UDim2.new(1, 0, 0, height or 48), LayoutOrder = order }, 8)
	end

	---------------------------------------------------------------------------
	-- Wearing
	---------------------------------------------------------------------------
	local wearingPage = page("wearing")
	local wearingHead = UI.frame(wearingPage, { Size = UDim2.new(1, 0, 0, 28), LayoutOrder = 0 })
	local wearingCount = UI.label(wearingHead, { text = "", weight = "Bold", textSize = 14, size = UDim2.new(1, -150, 1, 0) })
	UI.button(wearingHead, {
		text = "악세서리 모두 벗기",
		kind = "ghost",
		textSize = 12,
		autoX = true,
		size = UDim2.new(0, 0, 1, 0),
		position = UDim2.new(1, 0, 0, 0),
		anchor = Vector2.new(1, 0),
		onClick = function()
			runEdit("Remove accessories", "악세서리를 모두 벗었음", function(desc)
				desc:SetAccessories({}, true)
			end)
		end,
	})
	local wearingList = UI.frame(wearingPage, { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 1 })
	-- custom accessories / tools (not part of the HumanoidDescription)
	local extraHead = UI.frame(wearingPage, { Size = UDim2.new(1, 0, 0, 28), LayoutOrder = 2 })
	local extraCount = UI.label(extraHead, { text = "", weight = "Bold", textSize = 14, size = UDim2.new(1, -150, 1, 0) })
	UI.button(extraHead, {
		text = "선택한 것 붙이기",
		icon = "plus-small",
		kind = "secondary",
		textSize = 12,
		autoX = true,
		size = UDim2.new(0, 0, 1, 0),
		position = UDim2.new(1, 0, 0, 0),
		anchor = Vector2.new(1, 0),
		tooltip = "Explorer에서 고른 Accessory / Tool을 복제해서 리그에 붙임",
		onClick = function()
			if not needRig() then
				return
			end
			local n, last = 0, nil
			for _, inst in game:GetService("Selection"):Get() do
				if (inst:IsA("Accessory") or inst:IsA("Tool")) and not inst:IsDescendantOf(Rig.target) then
					local ok, err = Rig.attachExtra(inst)
					if ok then
						n += 1
					else
						last = err
					end
				end
			end
			if n > 0 then
				status.set(n .. "개 붙였음", "ok", 3)
			else
				status.set(last or "Explorer에서 Accessory나 Tool을 선택한 뒤 누르세요 (선택이 리그로 바뀌니 Ctrl+클릭으로 리그와 함께 선택해도 됨)", "warn", 6)
			end
		end,
	})
	local extraList = UI.frame(wearingPage, { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 3 })
	UI.list(extraList, 6)
	UI.list(wearingList, 6)
	local wearingToken = 0

	refreshers.wearing = function()
		wearingToken += 1
		local my = wearingToken
		UI.clear(wearingList)
		if not Rig.target then
			wearingCount.Text = "대상 리그 없음"
			return
		end
		local worn = Rig.wearing(Rig.currentDescription())
		wearingCount.Text = ("카탈로그 아이템 %d개"):format(#worn)
		-- custom accessories + tools
		UI.clear(extraList)
		local customs = Rig.customAccessories(Rig.target)
		local tools = Rig.tools(Rig.target)
		extraCount.Text = ("커스텀 · 툴 %d개"):format(#customs + #tools)
		local function extraRow(order, icon, title, sub, buttons)
			local row = rowCard(extraList, order, 44)
			UI.icon(row, { name = icon, size = 20, color = "text2", position = UDim2.new(0, 14, 0.5, -10) })
			UI.label(row, { text = title, weight = "Medium", textSize = 13, size = UDim2.new(1, -130, 0, 18), position = UDim2.fromOffset(44, 5) })
			UI.label(row, { text = sub, textSize = 11, color = "text3", size = UDim2.new(1, -130, 0, 15), position = UDim2.fromOffset(44, 23) })
			local holder = UI.frame(row, { Size = UDim2.new(0, 90, 1, 0), Position = UDim2.new(1, -6, 0, 0), AnchorPoint = Vector2.new(1, 0) })
			UI.list(holder, 2, true, Enum.VerticalAlignment.Center, Enum.HorizontalAlignment.Right)
			for i, b in buttons do
				UI.iconButton(holder, { icon = b[1], order = i, tooltip = b[2], onClick = b[3] })
			end
		end
		for i, acc in customs do
			local typeName = acc.AccessoryType.Name
			extraRow(i, "cube", acc.Name, "커스텀 액세서리 · " .. typeName, {
				{ "two-sliders-vertical", "미세 조정", function()
					ctx.accCard.selectCustom(acc)
				end },
				{ "x", "떼기", function()
					Rig.removeExtra(acc)
				end },
			})
		end
		for i, t in tools do
			extraRow(100 + i, "hand-grip", t.Name, "툴 (들고 있음)", {
				{ "x", "빼기", function()
					Rig.removeExtra(t)
				end },
			})
		end
		if #customs + #tools == 0 then
			UI.label(extraList, { text = "없음 — Explorer에서 Accessory / Tool을 고르고 '선택한 것 붙이기'", color = "text3", wrap = true, autoY = true, textSize = 12 })
		end
		if #worn == 0 then
			UI.label(wearingList, { text = "아무것도 안 입었음 — 상점에서 아이템을 입혀보세요", color = "text3", wrap = true, autoY = true, textSize = 13 })
			return
		end
		local names = {}
		for i, w in worn do
			local row = rowCard(wearingList, i, 52)
			local th = UI.box(row, "thumb", { Size = UDim2.fromOffset(40, 40), Position = UDim2.fromOffset(6, 6) }, 6)
			UI.new("ImageLabel", {
				BackgroundTransparency = 1,
				Image = ("rbxthumb://type=Asset&id=%d&w=150&h=150"):format(w.id),
				Size = UDim2.fromScale(1, 1),
				Parent = th,
			})
			names[w.id] = UI.label(row, { text = "#" .. w.id, weight = "Medium", textSize = 13, size = UDim2.new(1, -130, 0, 18), position = UDim2.fromOffset(56, 8) })
			UI.label(row, {
				text = (Rig.TYPE_LABEL[w.assetType] or w.assetType) .. "  ·  " .. w.id,
				textSize = 12,
				color = "text2",
				size = UDim2.new(1, -130, 0, 16),
				position = UDim2.fromOffset(56, 27),
			})
			-- ··· : open in the marketplace / copy link
			local more
			more = UI.iconButton(row, {
				icon = "three-dots-horizontal",
				size = 30,
				position = UDim2.new(1, -42, 0.5, 0),
				anchor = Vector2.new(1, 0.5),
				tooltip = "열기 · 링크 복사",
				onClick = function()
					local pop = UI.popover(root, more.inst, { width = 210 })
					local function entry(order, icon, text, fn)
						UI.button(pop.panel, {
							text = text,
							icon = icon,
							kind = "ghost",
							align = Enum.HorizontalAlignment.Left,
							size = UDim2.new(1, 0, 0, 32),
							order = order,
							textSize = 13,
							onClick = function()
								pop.close()
								fn()
							end,
						})
					end
					entry(1, "shopping-basket", "마켓플레이스에서 열기", function()
						task.spawn(function()
							local item = Catalog.itemDetails(w.id, "Asset")
							if item then
								item.AssetType = item.AssetType or w.assetType
								ctx.selectTab("market")
								ctx.shop.openItem(item)
							else
								status.set("아이템 정보를 불러오지 못함", "error", 4)
							end
						end)
					end)
					entry(2, "two-stacked-squares", "링크 복사", function()
						ctx.showLink(root, ("https://www.roblox.com/catalog/%d"):format(w.id))
					end)
				end,
			})
			UI.iconButton(row, {
				icon = "x",
				size = 30,
				position = UDim2.new(1, -8, 0.5, 0),
				anchor = Vector2.new(1, 0.5),
				tooltip = "벗기",
				onClick = function()
					runEdit("Remove item", "벗었음", function(desc)
						Rig.setAsset(desc, w.id, w.assetType, false)
					end)
				end,
			})
		end
		task.spawn(function()
			local ids = {}
			for _, w in worn do
				table.insert(ids, w.id)
			end
			local details = Catalog.assetDetails(ids)
			if my ~= wearingToken then
				return
			end
			for id, label in names do
				if details[id] then
					label.Text = details[id].Name
				end
			end
		end)
	end

	---------------------------------------------------------------------------
	-- Skin
	---------------------------------------------------------------------------
	local skinPage = page("skin")
	UI.label(skinPage, { text = "적용할 부위", weight = "Bold", textSize = 14, order = 0 })
	local partRow = UI.frame(skinPage, { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 1 })
	local prl = UI.list(partRow, 6, true)
	prl.Wraps = true
	local selectedPart = "All"
	local partButtons = {}
	local partList = { { "All", "전체" } }
	for _, p in Rig.BODY_PARTS do
		table.insert(partList, { p[1], p[2] })
	end
	for i, p in partList do
		partButtons[p[1]] = UI.button(partRow, {
			text = p[2],
			kind = "chip",
			autoX = true,
			size = UDim2.new(0, 0, 0, 28),
			order = i,
			textSize = 13,
			onClick = function()
				selectedPart = p[1]
				for id, b in partButtons do
					b.setSelected(id == selectedPart)
				end
			end,
		})
	end
	partButtons.All.setSelected(true)

	local function applyColor(color: Color3)
		runEdit("Skin color", "피부색을 바꿨음", function(desc)
			for _, p in Rig.BODY_PARTS do
				if selectedPart == "All" or selectedPart == p[1] then
					desc[p[1]] = color
				end
			end
		end)
	end

	UI.label(skinPage, { text = "색상", weight = "Bold", textSize = 14, order = 2 })
	local swatches = UI.frame(skinPage, { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 3 })
	UI.new("UIGridLayout", { CellSize = UDim2.fromOffset(32, 32), CellPadding = UDim2.fromOffset(8, 8), SortOrder = Enum.SortOrder.LayoutOrder, Parent = swatches })
	local lastColor = Rig.DEFAULT_SKIN
	local function renderSwatches()
		UI.clear(swatches)
		local colors = table.clone(SKIN_TONES)
		for _, hex in Store.data.customColors do
			local ok, c = pcall(Color3.fromHex, hex)
			if ok then
				table.insert(colors, c)
			end
		end
		for i, color in colors do
			local sw = UI.new("TextButton", { Text = "", AutoButtonColor = true, BackgroundColor3 = color, BorderSizePixel = 0, LayoutOrder = i, Parent = swatches })
			UI.corner(sw, 16)
			UI.stroke(sw, "border")
			UI.tooltip(sw, "#" .. color:ToHex():upper() .. (if i > #SKIN_TONES then " (내 색)" else ""))
			sw.Activated:Connect(function()
				lastColor = color
				applyColor(color)
			end)
		end
		-- + : custom color picker
		local plus = UI.new("TextButton", { Text = "", AutoButtonColor = false, BorderSizePixel = 0, LayoutOrder = 1000, Parent = swatches })
		UI.corner(plus, 16)
		Theme.bind(plus, "BackgroundColor3", "surface")
		UI.stroke(plus, "border")
		UI.icon(plus, { name = "plus-small", size = 18, color = "text", position = UDim2.fromOffset(7, 7) })
		UI.tooltip(plus, "색 직접 고르기")
		plus.Activated:Connect(function()
			ColorPicker.open(root, lastColor, function(c)
				lastColor = c
				Store.addCustomColor(c:ToHex():upper())
				renderSwatches()
				applyColor(c)
			end)
		end)
	end
	renderSwatches()

	---------------------------------------------------------------------------
	-- Body shape
	---------------------------------------------------------------------------
	local bodyPage = page("body")
	local r6Note = UI.box(bodyPage, "surface", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 0 }, 8)
	UI.padding(r6Note, 10)
	UI.label(r6Note, { text = "R6 리그는 체형 값이 적용되지 않음. 미리보기 오른쪽 위 ··· 에서 R15로 변환하세요.", textSize = 12, color = "warn", wrap = true, autoY = true })

	UI.label(bodyPage, { text = "프리셋", weight = "Bold", textSize = 14, order = 1 })
	local presetRow = UI.frame(bodyPage, { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 2 })
	local psl = UI.list(presetRow, 6, true)
	psl.Wraps = true
	for i, preset in Rig.SCALE_PRESETS do
		UI.button(presetRow, {
			text = preset[1],
			kind = "chip",
			autoX = true,
			size = UDim2.new(0, 0, 0, 28),
			order = i,
			textSize = 13,
			onClick = function()
				runEdit("Body preset", "체형: " .. preset[1], function(desc)
					for prop, v in preset[2] do
						desc[prop] = v
					end
				end)
			end,
		})
	end

	local limitBox = UI.checkbox(bodyPage, {
		label = "Roblox 아바타 허용 범위로 제한",
		value = Store.pref("limitScales"),
		order = 3,
	})

	UI.label(bodyPage, { text = "세부 조절", weight = "Bold", textSize = 14, order = 4 })
	local sliders = {}
	local function rangeFor(s)
		if Store.pref("limitScales") then
			return s[5], s[6]
		end
		return s[3], s[4]
	end
	for i, s in Rig.SCALES do
		local lo, hi = rangeFor(s)
		sliders[s[1]] = UI.slider(bodyPage, root, {
			label = s[2],
			min = lo,
			max = hi,
			step = 0.01,
			value = 1,
			order = 10 + i,
			parse = function(n)
				return n / 100
			end,
			format = function(v)
				return string.format("%d%%", math.floor(v * 100 + 0.5))
			end,
			onCommit = function(v)
				runEdit("Scale " .. s[1], nil, function(desc)
					desc[s[1]] = v
				end)
			end,
		})
	end
	limitBox.inst.Activated:Connect(function()
		task.defer(function()
			Store.setPref("limitScales", limitBox.get())
			for _, s in Rig.SCALES do
				sliders[s[1]].setRange(rangeFor(s))
			end
		end)
	end)

	refreshers.body = function()
		local desc = Rig.currentDescription()
		if desc then
			for prop, slider in sliders do
				slider.set(desc[prop])
			end
		end
		r6Note.Visible = Rig.target ~= nil and Rig.rigType() == "R6"
	end

	---------------------------------------------------------------------------
	-- Wiring
	---------------------------------------------------------------------------
	local function onRigChanged()
		rebuildPreview()
		if refreshers[currentTab] then
			refreshers[currentTab]()
		end
	end
	conn(Rig.changed:Connect(onRigChanged))
	conn(Anim.changed:Connect(function()
		task.defer(function()
			previewObj.syncOnce()
		end)
	end))
	conn(Rig.busyChanged:Connect(function(busy)
		if busy then
			status.set("적용 중...")
		elseif status.inst.Text == "적용 중..." then
			status.set("적용했음", "ok", 2)
		end
	end))
	onRigChanged()

	return {
		root = root,
		status = status,
		selectTab = function(id)
			tabs.set(id)
			showTab(id)
		end,
		destroy = function()
			for _, c in connections do
				c:Disconnect()
			end
			root:Destroy()
		end,
	}
end

return Editor
