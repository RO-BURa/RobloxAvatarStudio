-- Marketplace, laid out like Studio's Creator Store (Toolbox):
-- header (menu · title · search · bookmarks · filters), home with category tiles
-- and item rows, result grids, item page, filter modal, pill popovers, side menu,
-- settings.
local StudioService = game:GetService("StudioService")
local Players = game:GetService("Players")

local UI = require(script.Parent.UI)
local Theme = require(script.Parent.Theme)
local Catalog = require(script.Parent.Catalog)
local Util = require(script.Parent.Util)
local Lang = require(script.Parent.Lang)
local Preview = require(script.Parent.Preview)
local Anim = require(script.Parent.Anim)
local PriceChart = require(script.Parent.PriceChart)

local MIN_CELL = 92
local MAX_CELL = 125 -- cards never grow past this; another column is added instead
local GAP = 10
local FOOTER_H = 32
local HEADER_H = 84

local Shop = {}

function Shop.mount(gui: GuiObject, ctx)
	local Rig, Store = ctx.Rig, ctx.Store
	local connections = {}
	local function conn(c)
		table.insert(connections, c)
		return c
	end

	local root = UI.box(gui, "bg", { Name = "ShopRoot", ClipsDescendants = true })
	local navigate, goHome, openItem, openFilters, rerunWithFilters -- forward

	---------------------------------------------------------------------------
	-- Header (Toolbox layout: title row, then search row)
	---------------------------------------------------------------------------
	ctx.pageHeader(root, "마켓플레이스", { onTitle = function()
		goHome()
	end })
	local searchRow = UI.frame(root, { Size = UDim2.new(1, 0, 0, 40), Position = UDim2.fromOffset(0, 44) })
	UI.padding(searchRow, 10, 8, 0, 8)
	local searchBox = UI.input(searchRow, { placeholder = "검색", icon = "magnifying-glass", size = UDim2.new(1, -72, 1, 0) })
	UI.iconButton(searchRow, { icon = "bookmark", kind = "secondary", size = 32, position = UDim2.new(1, -34, 0, 0), anchor = Vector2.new(1, 0), tooltip = "즐겨찾기", onClick = function()
		navigate({ kind = "list", source = "favorites" })
	end })
	UI.iconButton(searchRow, { icon = "three-sliders-horizontal", kind = "secondary", size = 32, position = UDim2.new(1, 0, 0, 0), anchor = Vector2.new(1, 0), tooltip = "필터", onClick = function()
		openFilters()
	end })
	UI.box(root, "divider", { Size = UDim2.new(1, 0, 0, 1), Position = UDim2.fromOffset(0, HEADER_H) })

	---------------------------------------------------------------------------
	-- Body + footer
	---------------------------------------------------------------------------
	local body = UI.frame(root, {
		Size = UDim2.new(1, 0, 1, -(HEADER_H + 1 + FOOTER_H)),
		Position = UDim2.fromOffset(0, HEADER_H + 1),
		ClipsDescendants = true,
	})
	local footer = UI.box(root, "titlebar", { Size = UDim2.new(1, 0, 0, FOOTER_H), Position = UDim2.new(0, 0, 1, -FOOTER_H) })
	UI.padding(footer, 10, 6, 0, 0)
	local status = ctx.rigFooter(footer, root)
	ctx.shopStatus = status

	---------------------------------------------------------------------------
	-- Cards
	---------------------------------------------------------------------------
	local liveCards = {}
	-- one description per selected rig (main target first); counts[id] = rigs wearing it
	local targetDescs: { HumanoidDescription } = {}
	local counts: { [number]: number } = {}
	local currentDesc: HumanoidDescription? = nil

	-- "all" | "some" | "none" across the selected rigs
	local function itemState(item): string
		local n = #targetDescs
		if n == 0 then
			return "none"
		end
		local c = 0
		if item.ItemType == "Bundle" then
			local info = Rig.cachedBundleInfo(item.Id)
			if info then
				for _, d in targetDescs do
					if Rig.isBundleEquipped(d, info) then
						c += 1
					end
				end
			end
		else
			c = counts[item.Id] or 0
		end
		return if c == 0 then "none" elseif c >= n then "all" else "some"
	end

	local function isItemEquipped(item): boolean
		return itemState(item) == "all"
	end

	local function canUse(item): boolean
		return Rig.isSupported(item) or Anim.isEmote(item)
	end

	local function playEmote(item)
		if not Rig.target then
			status.set("먼저 리그를 선택하세요", "warn", 4)
			return
		end
		if Rig.rigType() == "R6" then
			status.set("R6 리그는 감정표현 불가 — 아바타 편집 ··· 에서 R15로 변환", "warn", 6)
			return
		end
		status.set("재생 준비 중...")
		Store.pushRecent(item)
		task.spawn(function()
			local ok, err = Anim.playEmote(Rig.target, item)
			status.set(if ok then (if Anim.state.paused then "일시정지 · " else "재생 중 · ") .. item.Name else tostring(err), if ok then "ok" else "error", 6)
		end)
	end

	local function tryOn(item, forceOff: boolean?)
		if Anim.isEmote(item) then
			playEmote(item)
			return
		end
		if not Rig.target then
			status.set("먼저 리그를 선택하거나 + 로 만드세요", "warn", 4)
			return
		end
		if not Rig.isSupported(item) then
			status.set("리그에 입힐 수 없는 종류: " .. tostring(item.AssetType or item.BundleType), "warn", 4)
			return
		end
		status.set("적용 중...")
		if not forceOff then
			Store.pushRecent(item)
		end
		task.spawn(function()
			local ok, res
			if item.ItemType ~= "Bundle" and item.AssetType == "Gear" then
				-- gear is a Tool in the rig, not part of the description
				local want = if forceOff then false elseif #Rig.allTargets() > 1 then itemState(item) ~= "all" else nil
				local n
				ok, res, n = Rig.setGearAll(item.Id, want)
				if ok then
					status.set((if res then "입음 · " else "벗음 · ") .. item.Name .. (if n > 1 then (" (리그 %d개)"):format(n) else ""), "ok", 3)
				else
					status.set(tostring(res), "error", 6)
				end
				return
			end
			if #Rig.allTargets() > 1 then
				-- several rigs: partly worn -> put it on all of them; worn by all -> take it off all
				local want = not forceOff and itemState(item) ~= "all"
				local n
				ok, res, n = Rig.editAll((if want then "Wear " else "Remove ") .. item.Id, function(desc)
					if item.ItemType == "Bundle" then
						Rig.setBundle(desc, item.Id, want)
					else
						Rig.setAsset(desc, item.Id, item.AssetType, want)
					end
				end)
				if ok then
					status.set((if want then "입음 · " else "벗음 · ") .. item.Name .. (" (리그 %d개)"):format(n), "ok", 3)
				else
					status.set(tostring(res), "error", 6)
				end
				return
			elseif forceOff then
				ok, res = Rig.edit("Remove item", function(desc)
					if item.ItemType == "Bundle" then
						Rig.setBundle(desc, item.Id, false)
					else
						Rig.setAsset(desc, item.Id, item.AssetType, false)
					end
				end)
				res = false
			else
				ok, res = Rig.toggleItem(item)
			end
			if ok then
				status.set((if res then "입음 · " else "벗음 · ") .. item.Name, "ok", 3)
			else
				status.set(tostring(res), "error", 6)
			end
		end)
	end

	-- opts.mode: "detail" (click opens item page) | "remove" (click takes it off)
	local function makeCard(parent: Instance, item, order: number, mode: string?)
		mode = mode or "detail"
		local hovered = false
		local shiftAtPress = false
		local cell = UI.frame(parent, { LayoutOrder = order, Size = UDim2.fromOffset(MIN_CELL, MIN_CELL + 46) })
		local thumb = UI.new("TextButton", { Text = "", AutoButtonColor = false, BorderSizePixel = 0, Size = UDim2.new(1, 0, 1, 0), Parent = cell })
		UI.new("UIAspectRatioConstraint", { AspectRatio = 1, DominantAxis = Enum.DominantAxis.Width, Parent = thumb })
		UI.corner(thumb, 8)
		local ring = UI.new("UIStroke", { ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Thickness = 2, Parent = thumb })
		UI.new("ImageLabel", {
			BackgroundTransparency = 1,
			Image = Catalog.thumb(item, 150),
			Size = UDim2.new(1, -8, 1, -8),
			Position = UDim2.fromOffset(4, 4),
			ScaleType = Enum.ScaleType.Fit,
			Parent = thumb,
		})
		if item.Limited or item.InGameOnly then
			UI.itemTag(thumb, item)
		end
		local badge = UI.box(thumb, "accent", { Size = UDim2.fromOffset(20, 20), Position = UDim2.fromOffset(5, 5), Visible = false }, 10)
		UI.icon(badge, { name = "check", size = 14, color = "onAccent", position = UDim2.fromOffset(3, 3) })

		local function chip(icon, anchorX)
			local b = UI.new("TextButton", {
				Text = "",
				AutoButtonColor = false,
				Size = UDim2.fromOffset(26, 26),
				AnchorPoint = Vector2.new(anchorX, 0),
				BorderSizePixel = 0,
				Parent = thumb,
			})
			UI.corner(b, 13)
			Theme.bind(b, "BackgroundColor3", "bg")
			local ic = UI.icon(b, { name = icon, size = 16, position = UDim2.fromOffset(5, 5) })
			return b, ic
		end
		local fav, favIcon = chip("bookmark", 1)
		fav.Position = UDim2.new(1, -4, 0, 4)
		local wear, wearIcon = chip("shirt", 1)
		wear.AnchorPoint = Vector2.new(1, 1)
		wear.Position = UDim2.new(1, -4, 1, -4)

		local name = UI.new("TextLabel", {
			BackgroundTransparency = 1,
			Text = item.Name,
			FontFace = UI.font("Medium"),
			TextSize = 13,
			TextWrapped = true,
			TextTruncate = Enum.TextTruncate.AtEnd,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
			Size = UDim2.new(1, 0, 0, 30),
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.new(0, 0, 1, -16),
			Parent = cell,
		})
		local priceRow = UI.frame(cell, { Size = UDim2.new(1, 0, 0, 16), AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 0, 1, 0) })
		UI.list(priceRow, 3, true, Enum.VerticalAlignment.Center)
		local paid = not item.OffSale and (item.Price or 0) > 0
		if paid then
			UI.icon(priceRow, { name = "robux", size = 13, color = "text2", order = 1 })
		end
		UI.label(priceRow, {
			text = if paid then Util.formatNumber(item.Price) else Catalog.priceText(item),
			textSize = 12,
			weight = "SemiBold",
			color = if item.OffSale then "text3" else "text2",
			autoX = true,
			size = UDim2.new(0, 0, 1, 0),
			order = 2,
		})
		if item.ItemType == "Bundle" then
			UI.label(priceRow, { text = "· 번들", textSize = 12, color = "text3", autoX = true, size = UDim2.new(0, 0, 1, 0), order = 3 })
		end
		local supported = canUse(item)

		local card = { item = item }
		function card.update()
			local state = itemState(item)
			local on = state == "all"
			local partial = state == "some" -- worn by some of the selected rigs
			thumb.BackgroundColor3 = Theme.c(if hovered then "surfaceHover" else "thumb")
			ring.Color = Theme.c(if partial then "partial" else "accent")
			ring.Transparency = if on or partial then 0 else 1
			badge.Visible = on or partial
			badge.BackgroundColor3 = Theme.c(if partial then "partial" else "accent")
			local isFav = Store.isFavorite(item.Id, item.ItemType)
			UI.setIcon(favIcon, "bookmark", isFav)
			favIcon.TextColor3 = Theme.c(if isFav then "accent" else "text")
			fav.Visible = isFav or hovered
			wear.Visible = hovered and supported and mode ~= "remove"
			local playing = Anim.isEmote(item) and Anim.isPlayingKey(Anim.emoteKey(item)) and not Anim.state.paused
			UI.setIcon(wearIcon, if playing then "pause-small" elseif Anim.isEmote(item) then "play-small" elseif on then "x" else "shirt")
			if playing then
				wear.Visible = true -- keep the pause button up while it plays
			end
			wearIcon.TextColor3 = Theme.c("text")
			name.TextColor3 = Theme.c(if supported then "text" else "text3")
		end
		Theme.hook(thumb, card.update)
		liveCards[card] = true
		cell.Destroying:Connect(function()
			liveCards[card] = nil
		end)

		thumb.MouseEnter:Connect(function()
			hovered = true
			card.update()
		end)
		thumb.MouseLeave:Connect(function()
			hovered = false
			card.update()
		end)
		thumb.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 then
				local ok, shift = pcall(function()
					return input:IsModifierKeyDown(Enum.ModifierKey.Shift)
				end)
				shiftAtPress = ok and shift
			end
		end)
		thumb.Activated:Connect(function()
			if mode == "remove" then
				tryOn(item, true)
			elseif shiftAtPress then
				tryOn(item)
			else
				openItem(item)
			end
		end)
		wear.Activated:Connect(function()
			tryOn(item)
		end)
		fav.Activated:Connect(function()
			local on = Store.toggleFavorite(item)
			status.set((if on then "즐겨찾기에 추가 · " else "즐겨찾기 해제 · ") .. item.Name, "info", 3)
			card.update()
		end)
		UI.tooltip(fav, "즐겨찾기")
		if mode == "remove" then
			UI.tooltip(thumb, "클릭하면 벗음")
		elseif not supported then
			UI.tooltip(thumb, "리그에 입힐 수 없는 종류")
		end
		return card, cell
	end

	local function refreshEquipped()
		table.clear(targetDescs)
		table.clear(counts)
		for _, m in Rig.allTargets() do
			local d = Rig.descriptionOf(m)
			if d then
				table.insert(targetDescs, d)
				for id in Rig.equippedSet(d) do
					counts[id] = (counts[id] or 0) + 1
				end
				for id in Rig.gearOf(m) do
					counts[id] = (counts[id] or 0) + 1
				end
			end
		end
		currentDesc = targetDescs[1]
		for card in liveCards do
			card.update()
		end
	end

	local function warmBundles(items)
		task.spawn(function()
			local any = false
			for _, item in items do
				if item.ItemType == "Bundle" and not Rig.cachedBundleInfo(item.Id) then
					pcall(Rig.bundleInfo, item.Id)
					any = true
				end
			end
			if any then
				refreshEquipped()
			end
		end)
	end

	local function makeGrid(parent: Instance, order: number?)
		local grid = UI.frame(parent, { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = order or 0 })
		local layout = UI.new("UIGridLayout", {
			CellPadding = UDim2.fromOffset(GAP, 14),
			CellSize = UDim2.fromOffset(MIN_CELL, MIN_CELL + 46),
			SortOrder = Enum.SortOrder.LayoutOrder,
			Parent = grid,
		})
		local function cols()
			return math.max(2, math.ceil((grid.AbsoluteSize.X + GAP) / (MAX_CELL + GAP)))
		end
		local function fit()
			local width = grid.AbsoluteSize.X
			if width <= 0 then
				return
			end
			local c = cols()
			local w = math.floor((width - (c - 1) * GAP) / c)
			layout.CellSize = UDim2.fromOffset(w, w + 50)
		end
		conn(grid:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit))
		task.defer(fit)
		return grid, cols
	end

	---------------------------------------------------------------------------
	-- Filter state + shared filter sections (used by modal and popovers)
	---------------------------------------------------------------------------
	-- category picked in the filters' "advanced" part; applied by rerunWithFilters
	local categoryOverride: string? = nil
	local currentView = nil -- the view on screen (set by navigate below)
	local function currentSpec(extra)
		local creator, creatorId, creatorType = "", 0, ""
		local mode = Store.pref("creatorMode")
		if mode == "roblox" then
			creator = "Roblox"
		elseif mode == "name" then
			creator = Store.pref("creatorName")
			creatorId, creatorType = Store.pref("creatorId"), Store.pref("creatorType")
		end
		local spec = {
			keyword = searchBox.Text,
			sort = Store.pref("sort"),
			creator = creator,
			creatorId = creatorId,
			creatorType = creatorType,
			minPrice = Store.pref("minPrice"),
			maxPrice = Store.pref("priceMax"),
			freeOnly = Store.pref("freeOnly"),
			includeOffsale = Store.pref("includeOffsale"),
			limitedOnly = Store.pref("limitedOnly"),
			excludeRoblox = mode == "community",
			filter = canUse,
		}
		for k, v in extra or {} do
			spec[k] = v
		end
		return spec
	end

	local function priceSummary(): string
		if Store.pref("freeOnly") then
			return if Store.pref("limitedOnly") then "무료 · 리미티드" else "무료"
		end
		if Store.pref("limitedOnly") then
			local lo0, hi0 = Store.pref("minPrice"), Store.pref("priceMax")
			return if lo0 <= 0 and not Catalog.hasMaxPrice(hi0) then "리미티드" else ("리미티드 · %d~%s"):format(lo0, if Catalog.hasMaxPrice(hi0) then tostring(hi0) else "")
		end
		local lo, hi = Store.pref("minPrice"), Store.pref("priceMax")
		if lo <= 0 and not Catalog.hasMaxPrice(hi) then
			return "전체"
		end
		return ("%d~%s"):format(lo, if Catalog.hasMaxPrice(hi) then tostring(hi) else "")
	end

	local function creatorSummary(): string
		local mode = Store.pref("creatorMode")
		if mode == "roblox" then
			return "Roblox"
		elseif mode == "community" then
			return "커뮤니티"
		elseif mode == "name" and Store.pref("creatorName") ~= "" then
			return Store.pref("creatorName")
		end
		return "전체"
	end

	---------------------------------------------------------------------------
	-- Roblox links (typed in the search box, or inside item descriptions)
	---------------------------------------------------------------------------
	local function showCreator(name: string, id: number, kind: string)
		Store.setPref("creatorMode", "name")
		Store.setPref("creatorName", name)
		Store.setPref("creatorId", id)
		Store.setPref("creatorType", kind)
		searchBox.Text = ""
		navigate({ kind = "results", spec = currentSpec({ keyword = "" }), title = name })
	end

	-- { name, thumb, action } for a parsed link (yields), or nil
	local function resolveLink(link)
		if link.kind == "catalog" or link.kind == "bundle" then
			local itemType = if link.kind == "bundle" then "Bundle" else "Asset"
			local full = Catalog.itemDetails(link.id, itemType)
			if not full then
				return nil
			end
			return {
				name = full.Name,
				sub = if link.kind == "bundle" then "번들" else (Rig.TYPE_LABEL[full.AssetType] or tostring(full.AssetType or "")),
				thumb = Catalog.thumb(full, 150),
				action = "자세히 보기",
				open = function()
					openItem(full)
				end,
			}
		elseif link.kind == "user" then
			local ok, name = Util.pcallRetry(Players.GetNameFromUserIdAsync, Players, link.id)
			if not ok then
				return nil
			end
			return {
				name = "@" .. name,
				sub = "유저",
				thumb = ("rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150"):format(link.id),
				action = "만든 아이템 보기",
				open = function()
					showCreator(name, link.id, "User")
				end,
			}
		elseif link.kind == "group" then
			local name = Catalog.groupName(link.id)
			if not name then
				return nil
			end
			return {
				name = name,
				sub = "그룹",
				thumb = ("rbxthumb://type=GroupIcon&id=%d&w=150&h=150"):format(link.id),
				action = "만든 아이템 보기",
				open = function()
					showCreator(name, link.id, "Group")
				end,
			}
		end
		return nil
	end

	-- "Were you looking for this?" box for one link; share links get a note
	local function linkCard(parent, link, order, title)
		local box = UI.box(parent, "surface", { Size = UDim2.new(1, 0, 0, 64), LayoutOrder = order }, 10)
		if link.kind == "share" then
			box.Size = UDim2.new(1, 0, 0, 0)
			box.AutomaticSize = Enum.AutomaticSize.Y
			UI.padding(box, 12, 12, 10, 10)
			UI.label(box, {
				text = "공유 링크는 플러그인에서 열 수 없어요 (로그인한 요청이 필요함). 브라우저에서 열고 주소창의 링크를 붙여넣으세요.",
				textSize = 12,
				color = "text2",
				wrap = true,
				autoY = true,
			})
			return box
		end
		-- right-click: copy the link
		box.InputBegan:Connect(function(io)
			if io.UserInputType == Enum.UserInputType.MouseButton2 and link.url then
				ctx.showLink(root, link.url)
			end
		end)
		UI.tooltip(box, "우클릭: 링크 복사")
		local th = UI.skeleton(box, { Size = UDim2.fromOffset(48, 48), Position = UDim2.fromOffset(8, 8) }, 8)
		local titleL = UI.label(box, { text = title or "이걸 찾고 있었나요?", textSize = 11, color = "text3", position = UDim2.fromOffset(66, 8), size = UDim2.new(1, -190, 0, 14) })
		local nameL = UI.label(box, { text = "불러오는 중...", weight = "SemiBold", textSize = 13, position = UDim2.fromOffset(66, 24), size = UDim2.new(1, -190, 0, 18) })
		local subL = UI.label(box, { text = "", textSize = 11, color = "text3", position = UDim2.fromOffset(66, 42), size = UDim2.new(1, -190, 0, 14) })
		local _ = titleL
		task.spawn(function()
			local r = resolveLink(link)
			if not box.Parent then
				return
			end
			if not r then
				nameL.Text = "찾을 수 없음"
				return
			end
			th:Destroy()
			local img = UI.box(box, "thumb", { Size = UDim2.fromOffset(48, 48), Position = UDim2.fromOffset(8, 8) }, 8)
			UI.new("ImageLabel", { BackgroundTransparency = 1, Image = r.thumb, Size = UDim2.fromScale(1, 1), Parent = img })
			nameL.Text = r.name
			subL.Text = r.sub
			UI.button(box, {
				text = r.action,
				kind = "primary",
				autoX = true,
				size = UDim2.new(0, 0, 0, 30),
				position = UDim2.new(1, -10, 0.5, 0),
				anchor = Vector2.new(1, 0.5),
				textSize = 12,
				onClick = r.open,
			})
		end)
		return box
	end

	local function sortSection(parent, order, onChange)
		local items = {}
		for _, s in Catalog.SORTS do
			table.insert(items, { s[1], s[2] })
		end
		return UI.radioGroup(parent, {
			items = items,
			value = Store.pref("sort"),
			order = order,
			onChange = function(v)
				Store.setPref("sort", v)
				onChange()
			end,
		})
	end

	local function creatorSection(parent, order, onChange)
		local holder = UI.frame(parent, { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = order })
		UI.list(holder, 8)
		local nameBox
		local radio = UI.radioGroup(holder, {
			items = { { "all", "모든 크리에이터" }, { "roblox", "Roblox" }, { "community", "커뮤니티 (Roblox 제외)" }, { "name", "이름으로 찾기" } },
			value = Store.pref("creatorMode"),
			order = 1,
			onChange = function(v)
				Store.setPref("creatorMode", v)
				onChange()
				if v == "name" then
					nameBox:CaptureFocus()
				end
			end,
		})
		nameBox = UI.input(holder, { placeholder = "크리에이터 이름 (Enter)", text = Store.pref("creatorName"), order = 2, size = UDim2.new(1, 0, 0, 32) })
		nameBox.FocusLost:Connect(function()
			if nameBox.Text ~= Store.pref("creatorName") then
				Store.setPref("creatorName", nameBox.Text)
				Store.setPref("creatorId", 0) -- typed name: resolved again when needed
				Store.setPref("creatorType", "")
				if nameBox.Text ~= "" then
					Store.setPref("creatorMode", "name")
					radio.set("name")
				end
				onChange()
			end
		end)
		return holder
	end

	local function priceSection(parent, order, onChange)
		local holder = UI.frame(parent, { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = order })
		UI.list(holder, 8)
		local minBox, maxBox, minHolder, maxHolder
		local range = UI.rangeSlider(holder, root, {
			min = 0,
			max = Catalog.PRICE_MAX,
			step = 5,
			low = Store.pref("minPrice"),
			-- typed prices above the slider range sit at its top end
			high = if Catalog.hasMaxPrice(Store.pref("priceMax")) then math.min(Store.pref("priceMax"), Catalog.PRICE_MAX) else Catalog.PRICE_MAX,
			order = 1,
			onChange = function(lo, hi)
				minBox.Text = tostring(lo)
				maxBox.Text = if hi >= Catalog.PRICE_MAX then "제한 없음" else tostring(hi)
			end,
			onCommit = function(lo, hi)
				Store.setPref("minPrice", lo)
				Store.setPref("priceMax", if hi >= Catalog.PRICE_MAX then Catalog.NO_LIMIT else hi)
				onChange()
			end,
		})
		local boxes = UI.frame(holder, { Size = UDim2.new(1, 0, 0, 32), LayoutOrder = 2 })
		minBox, minHolder = UI.input(boxes, { text = tostring(Store.pref("minPrice")), size = UDim2.new(0.5, -6, 1, 0), icon = "robux" })
		maxBox, maxHolder = UI.input(boxes, {
			text = if Catalog.hasMaxPrice(Store.pref("priceMax")) then tostring(Store.pref("priceMax")) else "제한 없음",
			size = UDim2.new(0.5, -6, 1, 0),
			position = UDim2.new(0.5, 6, 0, 0),
			icon = "robux",
		})
		local function fromBoxes()
			-- typed values aren't limited to the slider range; an empty / non-number max = no limit
			local lo = math.clamp(math.floor(tonumber(minBox.Text) or 0), 0, Catalog.PRICE_TYPED_MAX)
			local typedMax = tonumber(maxBox.Text)
			local hi = if typedMax then math.clamp(math.floor(typedMax), lo, Catalog.PRICE_TYPED_MAX) else Catalog.NO_LIMIT
			minBox.Text = tostring(lo)
			maxBox.Text = if Catalog.hasMaxPrice(hi) then tostring(hi) else "제한 없음"
			if lo ~= Store.pref("minPrice") or hi ~= Store.pref("priceMax") then
				Store.setPref("minPrice", lo)
				Store.setPref("priceMax", hi)
				onChange()
			end
			range.set(math.min(lo, Catalog.PRICE_MAX), if Catalog.hasMaxPrice(hi) then math.min(hi, Catalog.PRICE_MAX) else Catalog.PRICE_MAX)
		end
		minBox.FocusLost:Connect(fromBoxes)
		maxBox.FocusLost:Connect(fromBoxes)

		local function applyFree()
			local free = Store.pref("freeOnly")
			range.setEnabled(not free)
			for _, pair in { { minBox, minHolder }, { maxBox, maxHolder } } do
				pair[1].TextEditable = not free
				pair[1].TextTransparency = if free then 0.6 else 0
				pair[2].BackgroundTransparency = if free then 0.5 else 0
			end
		end
		UI.checkbox(holder, {
			label = "무료만",
			value = Store.pref("freeOnly"),
			order = 3,
			onChange = function(v)
				Store.setPref("freeOnly", v)
				applyFree()
				onChange()
			end,
		})
		UI.checkbox(holder, {
			label = "판매 중지된 아이템 포함",
			value = Store.pref("includeOffsale"),
			order = 4,
			onChange = function(v)
				Store.setPref("includeOffsale", v)
				onChange()
			end,
		})
		UI.checkbox(holder, {
			label = "리미티드만",
			value = Store.pref("limitedOnly"),
			order = 5,
			onChange = function(v)
				Store.setPref("limitedOnly", v)
				onChange()
			end,
		})
		-- advanced: category (closed by default; open / closed is remembered)
		local advBody
		local advToggle
		advToggle = UI.button(holder, {
			text = "고급",
			icon = if Store.pref("filterAdvancedOpen") then "chevron-small-up" else "chevron-small-down",
			kind = "link",
			autoX = true,
			size = UDim2.new(0, 0, 0, 24),
			textSize = 13,
			order = 6,
			onClick = function()
				local open = not Store.pref("filterAdvancedOpen")
				Store.setPref("filterAdvancedOpen", open)
				advBody.Visible = open
				advToggle.setIcon(if open then "chevron-small-up" else "chevron-small-down")
			end,
		})
		advBody = UI.frame(holder, { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 7, Visible = Store.pref("filterAdvancedOpen") })
		UI.list(advBody, 6)
		UI.label(advBody, { text = "카테고리", textSize = 12, weight = "SemiBold", color = "text2", order = 1 })
		local catItems = { { "", "전체" } }
		for _, c in Catalog.CATEGORIES do
			table.insert(catItems, { c.id, c.label })
		end
		local currentCat = categoryOverride
		if currentCat == nil then
			currentCat = if currentView and currentView.spec and currentView.spec.category then currentView.spec.category else ""
		end
		UI.radioGroup(advBody, {
			items = catItems,
			value = currentCat,
			order = 2,
			onChange = function(v)
				categoryOverride = v
				onChange()
			end,
		})
		applyFree()
		return holder
	end

	---------------------------------------------------------------------------
	-- Views
	---------------------------------------------------------------------------
	local history = {}
	local viewFrame = nil
	local viewToken = 0

	local function breadcrumb(parent: Instance, text: string, order: number?)
		local row = UI.frame(parent, { Size = UDim2.new(1, 0, 0, 28), LayoutOrder = order or 0 })
		UI.list(row, 4, true, Enum.VerticalAlignment.Center)
		UI.button(row, {
			text = "홈",
			icon = "chevron-small-left",
			kind = "link",
			autoX = true,
			size = UDim2.new(0, 0, 1, 0),
			order = 1,
			onClick = function()
				goHome()
			end,
		})
		if text ~= "" then
			UI.label(row, { text = "/", color = "text3", autoX = true, size = UDim2.new(0, 0, 1, 0), order = 2 })
			UI.label(row, { text = text, weight = "Bold", autoX = true, size = UDim2.new(0, 0, 1, 0), order = 3 })
		end
		return row
	end

	-- Results / list view --------------------------------------------------
	local function buildResults(view, frame, my)
		local scroll = UI.scroll(frame)
		UI.padding(scroll, 12, 12, 10, 16)
		UI.list(scroll, 10)

		local titleText = view.title or ""
		if view.kind == "list" then
			titleText = ({ favorites = "즐겨찾기", recent = "최근 입어본 아이템", wearing = "착용 중" })[view.source]
		end
		breadcrumb(scroll, titleText, 1)

		local cat = Catalog.category(view.spec and view.spec.category)
		-- a creator's items: category chips, since every search stops at 1000
		-- results and each category is its own search
		local isCreatorView = view.kind == "results" and view.spec and view.spec.creator ~= nil and view.spec.creator ~= "" and view.spec.creator ~= "Roblox"
		if isCreatorView then
			local catChips = UI.frame(scroll, { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 2 })
			UI.list(catChips, 6, true).Wraps = true
			local function catChip(id, label, order)
				local b = UI.button(catChips, {
					text = label,
					kind = "chip",
					autoX = true,
					size = UDim2.new(0, 0, 0, 28),
					textSize = 13,
					order = order,
					onClick = function()
						local spec = table.clone(view.spec)
						spec.category = id
						spec.sub = nil
						navigate({ kind = "results", spec = spec, title = view.title }, true)
					end,
				})
				b.setSelected(view.spec.category == id)
			end
			catChip(nil, "전체", 0)
			for i, c in Catalog.CATEGORIES do
				catChip(c.id, c.label, i)
			end
		end
		if view.kind == "results" and cat and cat.subs then
			local chips = UI.frame(scroll, { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 3 })
			UI.list(chips, 6, true).Wraps = true
			local function chip(id, label, order)
				local b = UI.button(chips, {
					text = label,
					kind = "chip",
					autoX = true,
					size = UDim2.new(0, 0, 0, 28),
					textSize = 13,
					order = order,
					onClick = function()
						local spec = table.clone(view.spec)
						spec.sub = id
						navigate({ kind = "results", spec = spec, title = view.title }, true)
					end,
				})
				b.setSelected(view.spec.sub == id)
			end
			chip(nil, "전체", 0)
			for i, s in cat.subs do
				chip(s.id, s.label, i)
			end
		end

		if view.kind == "results" then
			local pills = UI.frame(scroll, { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 4 })
			UI.list(pills, 6, true).Wraps = true
			local function pill(order, text, build)
				local b
				b = UI.button(pills, {
					text = text,
					iconRight = "chevron-small-down",
					kind = "secondary",
					autoX = true,
					size = UDim2.new(0, 0, 0, 28),
					textSize = 13,
					order = order,
					onClick = function()
						local changed = false
						local pop = UI.popover(root, b.inst, {
							width = 260,
							onClose = function()
								if changed then
									rerunWithFilters()
								end
							end,
						})
						build(pop.panel, function()
							changed = true
						end, pop)
					end,
				})
			end
			pill(1, "정렬: " .. Catalog.sortLabel(Store.pref("sort")), function(panel, mark, pop)
				sortSection(panel, 1, function()
					mark()
					pop.close()
				end)
			end)
			pill(2, "가격: " .. priceSummary(), function(panel, mark)
				priceSection(panel, 1, mark)
			end)
			pill(3, "크리에이터: " .. creatorSummary(), function(panel, mark)
				creatorSection(panel, 1, mark)
			end)
		end

		if view.kind == "results" and view.spec and (view.spec.keyword or "") ~= "" then
			local links = Catalog.parseLinks(view.spec.keyword)
			if links[1] then
				linkCard(scroll, links[1], 5)
			end
		end
		local countLabel = UI.label(scroll, { text = "불러오는 중...", textSize = 13, color = "text2", order = 5 })
		local grid = makeGrid(scroll, 6)
		local emptyLabel = UI.label(scroll, { text = "", textSize = 13, color = "text3", wrap = true, autoY = true, order = 7, align = Enum.TextXAlignment.Center })
		emptyLabel.Visible = false
		local fillView -- defined below
		-- shown when 12 pages in a row had nothing matching the filters
		local moreButton = UI.button(scroll, {
			text = "더 찾기",
			icon = "magnifying-glass",
			kind = "secondary",
			autoX = true,
			size = UDim2.new(0, 0, 0, 30),
			textSize = 13,
			order = 8,
			onClick = function()
				fillView(true)
			end,
		})
		moreButton.inst.Visible = false

		local count = 0
		local cardMode = if view.kind == "list" and view.source == "wearing" then "remove" else "detail"
		local function add(items)
			for _, item in items do
				count += 1
				makeCard(grid, item, count, cardMode)
			end
			refreshEquipped()
			warmBundles(items)
		end
		local function setEmpty(text)
			emptyLabel.Text = text
			emptyLabel.Visible = true
		end

		if view.kind == "list" then
			if view.source == "favorites" or view.source == "recent" then
				local list = if view.source == "favorites" then Store.data.favorites else Store.data.recent
				add(list)
				countLabel.Text = ("%d개"):format(count)
				if count == 0 then
					setEmpty(if view.source == "favorites"
						then "저장한 아이템이 없음\n썸네일 위 북마크를 누르면 여기 모임"
						else "아직 입어본 아이템이 없음")
				end
				return
			end
			if not Rig.target then
				countLabel.Text = ""
				setEmpty("대상 리그가 없음 — 뷰포트에서 리그를 선택하세요")
				return
			end
			local worn = Rig.wearing(Rig.currentDescription(), Rig.target)
			if #worn == 0 then
				countLabel.Text = ""
				setEmpty("입고 있는 아이템이 없음")
				return
			end
			task.spawn(function()
				local ids = {}
				for _, w in worn do
					table.insert(ids, w.id)
				end
				local details = Catalog.assetDetails(ids)
				if my ~= viewToken then
					return
				end
				local items = {}
				for _, w in worn do
					local it = details[w.id] or { Id = w.id, ItemType = "Asset", Name = "#" .. w.id, OffSale = true }
					it.AssetType = it.AssetType or w.assetType
					table.insert(items, it)
				end
				add(items)
				countLabel.Text = ("%d개 · 클릭하면 벗음"):format(count)
			end)
			return
		end

		local pager
		local loading = false
		local clearSkeleton = UI.skeletonCards(grid, 8)
		task.spawn(function()
			local p, err = Catalog.search(view.spec)
			if my ~= viewToken then
				return
			end
			clearSkeleton()
			if not p then
				countLabel.Text = ""
				setEmpty("검색 실패: " .. tostring(err))
				return
			end
			pager = p
			add(p.items)
			countLabel.Text = ("결과 %d%s개"):format(count, if p.finished then "" else "+") .. (if p.source == "web" then " · 판매 중지 포함" else "")
			fillView()
		end)
		local function nearBottom(): boolean
			return scroll.CanvasPosition.Y + scroll.AbsoluteWindowSize.Y >= scroll.AbsoluteCanvasSize.Y - 300
		end
		-- Load the next page. Filters applied here (price, type) can leave a page
		-- empty, so keep loading while the list doesn't reach past the bottom of the
		-- view (no scrolling happens then) — up to 12 pages in a row.
		function fillView(force: boolean?)
			if loading or not pager or my ~= viewToken then
				return
			end
			loading = true
			moreButton.inst.Visible = false
			task.spawn(function()
				local loads = 0
				while not pager.finished and (nearBottom() or (force and loads == 0)) and loads < 12 and my == viewToken do
					loads += 1
					countLabel.Text = ("결과 %d개 · 더 찾는 중..."):format(count)
					local items = pager.nextPage()
					if my ~= viewToken then
						return
					end
					if items then
						add(items)
					end
					task.wait() -- let the grid update its size
				end
				if my == viewToken then
					countLabel.Text = ("결과 %d%s개"):format(count, if pager.finished then "" else "+") .. (if pager.source == "web" then " · 판매 중지 포함" else "")
					emptyLabel.Visible = false
					if count == 0 then
						setEmpty(if pager.finished then "결과 없음 — 필터를 바꿔보세요" else "앞쪽 결과에는 조건에 맞는 아이템이 없음")
					end
					-- stopped early with nothing (or too little) to scroll: offer to keep going
					moreButton.inst.Visible = not pager.finished and nearBottom()
				end
				loading = false
			end)
		end
		conn(scroll:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
			if nearBottom() then
				fillView()
			end
		end))
	end

	-- Home view ------------------------------------------------------------
	local function buildHome(_view, frame, my)
		local scroll = UI.scroll(frame)
		UI.padding(scroll, 12, 12, 12, 20)
		UI.list(scroll, 18)

		local catSection = UI.section(scroll, nil, 1)
		UI.sectionHeader(catSection, { title = "카테고리", order = 0 })
		local tiles = UI.frame(catSection, { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 1 })
		UI.new("UIGridLayout", { CellSize = UDim2.new(0.5, -4, 0, 54), CellPadding = UDim2.fromOffset(8, 8), SortOrder = Enum.SortOrder.LayoutOrder, Parent = tiles })
		for i, cat in Catalog.CATEGORIES do
			local hovered = false
			local tile = UI.new("TextButton", { Text = "", AutoButtonColor = false, BorderSizePixel = 0, LayoutOrder = i, Parent = tiles })
			UI.corner(tile, 8)
			local stack = UI.frame(tile)
			UI.list(stack, 3, false, Enum.VerticalAlignment.Center, Enum.HorizontalAlignment.Center)
			UI.icon(stack, { name = cat.icon, size = 18, color = "text2", order = 1 })
			UI.label(stack, { text = cat.label, textSize = 13, weight = "Medium", autoX = true, order = 2, size = UDim2.new(0, 0, 0, 18) })
			local function paint()
				tile.BackgroundColor3 = Theme.c(if hovered then "surfaceHover" else "surface")
			end
			Theme.hook(tile, paint)
			tile.MouseEnter:Connect(function()
				hovered = true
				paint()
			end)
			tile.MouseLeave:Connect(function()
				hovered = false
				paint()
			end)
			tile.Activated:Connect(function()
				searchBox.Text = ""
				navigate({ kind = "results", spec = currentSpec({ category = cat.id, keyword = "" }), title = cat.label })
			end)
		end

		-- one row per section: a page of results is fetched once, and the row
		-- shows as many as fit across (refilled when the window is resized)
		local function row(order, titleText, onLink, fetch)
			local sec = UI.section(scroll, nil, order)
			UI.sectionHeader(sec, { title = titleText, linkText = "모두 보기", onLink = onLink, order = 0 })
			local grid, cols = makeGrid(sec, 1)
			local clearSkeleton = UI.skeletonCards(grid, 4)
			local items, shown = nil, 0
			local function fill()
				if not items or my ~= viewToken then
					return
				end
				local want = math.min(cols(), #items)
				if want == shown then
					return
				end
				UI.clear(grid)
				for i = 1, want do
					makeCard(grid, items[i], i)
				end
				shown = want
				refreshEquipped()
			end
			conn(grid:GetPropertyChangedSignal("AbsoluteSize"):Connect(fill))
			task.spawn(function()
				local got = fetch()
				if my ~= viewToken then
					return
				end
				clearSkeleton()
				items = got
				fill()
				warmBundles(items)
				if #items == 0 then
					UI.label(sec, { text = "아이템 없음", textSize = 12, color = "text3", order = 3 })
				end
			end)
		end

		local order = 2
		if #Store.data.recent > 0 then
			row(order, "최근 입어본 아이템", function()
				navigate({ kind = "list", source = "recent" })
			end, function()
				return Store.data.recent
			end)
			order += 1
		end
		for _, s in Catalog.HOME_SECTIONS do
			row(order, s.title, function()
				navigate({
					kind = "results",
					spec = currentSpec({ sort = s.sort, freeOnly = s.freeOnly or Store.pref("freeOnly"), keyword = "" }),
					title = s.title,
				})
			end, function()
				local p = Catalog.search({ sort = s.sort, freeOnly = s.freeOnly, keyword = "", filter = canUse })
				return if p then p.items else {}
			end)
			order += 1
		end

		-- below the rows: everything, page after page, like an empty search
		-- (current filters apply; the sort can be changed right here)
		-- Toolbox-style: title, then a row of filter pills (sort / price / creator)
		local feed = UI.section(scroll, nil, order + 1)
		UI.label(feed, { text = "둘러보기", weight = "Bold", textSize = 15, order = 0 })
		local startFeed -- forward
		local pillRow = UI.frame(feed, { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 1 })
		UI.list(pillRow, 6, true).Wraps = true
		local pillButtons = {}
		local function feedPill(i, getText, build, closeOnPick)
			local b
			b = UI.button(pillRow, {
				text = getText(),
				iconRight = "chevron-small-down",
				kind = "secondary",
				autoX = true,
				size = UDim2.new(0, 0, 0, 28),
				textSize = 13,
				order = i,
				onClick = function()
					local changed = false
					local pop
					pop = UI.popover(root, b.inst, {
						width = 260,
						onClose = function()
							if changed then
								startFeed()
							end
						end,
					})
					build(pop.panel, function()
						changed = true
						if closeOnPick then
							pop.close()
						end
					end)
				end,
			})
			pillButtons[i] = { b, getText }
		end
		feedPill(1, function()
			return "정렬: " .. Catalog.sortLabel(Store.pref("sort"))
		end, function(panel, mark)
			sortSection(panel, 1, mark)
		end, true)
		feedPill(2, function()
			return "가격: " .. priceSummary()
		end, function(panel, mark)
			priceSection(panel, 1, mark)
		end)
		feedPill(3, function()
			return "크리에이터: " .. creatorSummary()
		end, function(panel, mark)
			creatorSection(panel, 1, mark)
		end)
		local feedGrid = makeGrid(feed, 2)
		local feedStatus = UI.label(feed, { text = "", textSize = 12, color = "text3", order = 3 })
		local feedToken, feedPager, feedLoading, feedCount = 0, nil, false, 0
		local function nearBottom(): boolean
			return scroll.CanvasPosition.Y + scroll.AbsoluteWindowSize.Y >= scroll.AbsoluteCanvasSize.Y - 300
		end
		local function feedMore()
			if feedLoading or my ~= viewToken or (feedPager and feedPager.finished) then
				return
			end
			feedLoading = true
			local myF = feedToken
			task.spawn(function()
				local loads = 0
				while nearBottom() and loads < 12 and my == viewToken and myF == feedToken do
					loads += 1
					feedStatus.Text = ""
					local clearSkeleton = UI.skeletonCards(feedGrid, 4, feedCount)
					local items
					if not feedPager then
						local p, err = Catalog.search(currentSpec({ keyword = "" }))
						if myF ~= feedToken then
							break
						end
						if not p then
							clearSkeleton()
							feedStatus.Text = "불러오지 못함: " .. tostring(err)
							break
						end
						feedPager = p
						items = p.items
					else
						items = feedPager.nextPage()
					end
					clearSkeleton()
					if my ~= viewToken or myF ~= feedToken then
						break
					end
					for _, item in items or {} do
						feedCount += 1
						makeCard(feedGrid, item, feedCount)
					end
					refreshEquipped()
					warmBundles(items or {})
					feedStatus.Text = if feedPager.finished then ("%d개 · 끝"):format(feedCount) else ""
					if feedPager.finished then
						break
					end
					task.wait() -- let the grid grow before checking again
				end
				if myF == feedToken then
					feedLoading = false
				end
			end)
		end
		function startFeed()
			feedToken += 1
			feedPager, feedLoading, feedCount = nil, false, 0
			UI.clear(feedGrid)
			feedStatus.Text = ""
			for _, p in pillButtons do
				p[1].setText(p[2]())
			end
			feedMore()
		end
		conn(scroll:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
			if nearBottom() then
				feedMore()
			end
		end))
		startFeed() -- loads only once the bottom is in view
	end

	-- Item page ------------------------------------------------------------
	local function buildItem(view, frame, my)
		local item = view.item
		local scroll = UI.scroll(frame)
		UI.padding(scroll, 12, 12, 10, 20)
		UI.list(scroll, 10)

		local top = UI.frame(scroll, { Size = UDim2.new(1, 0, 0, 28), LayoutOrder = 1 })
		UI.button(top, {
			text = "뒤로",
			icon = "chevron-small-left",
			kind = "link",
			autoX = true,
			size = UDim2.new(0, 0, 1, 0),
			onClick = function()
				Shop.back()
			end,
		})

		-- hero: thumbnail <-> 3D try-on preview
		local hero = UI.frame(scroll, { Size = UDim2.new(1, 0, 0, 260), LayoutOrder = 2 })
		local thumbBox = UI.box(hero, "thumb", {}, 10)
		UI.new("ImageLabel", {
			BackgroundTransparency = 1,
			Image = Catalog.thumb(item, 420),
			Size = UDim2.new(1, -24, 1, -24),
			Position = UDim2.fromOffset(12, 12),
			ScaleType = Enum.ScaleType.Fit,
			Parent = thumbBox,
		})
		local preview = Preview.new(hero, { size = UDim2.fromScale(1, 1), root = root, scrollParent = scroll })
		preview.inst.Visible = false
		local loadingLabel = UI.label(hero, {
			text = "",
			textSize = 12,
			color = "text2",
			position = UDim2.fromOffset(12, 10),
			size = UDim2.new(1, -24, 0, 16),
		})
		loadingLabel.ZIndex = 5
		-- icon toggles in the corner: [person] (my avatar, only while trying on) above [shirt] (try on)
		local toggle3D = UI.iconButton(hero, {
			icon = "shirt",
			kind = "secondary",
			size = 32,
			position = UDim2.new(1, -8, 1, -8),
			anchor = Vector2.new(1, 1),
			tooltip = "입혀서 보기",
		})
		toggle3D.inst.ZIndex = 5
		local toggleMe = UI.iconButton(hero, {
			icon = "person",
			kind = "secondary",
			size = 32,
			position = UDim2.new(1, -8, 1, -46),
			anchor = Vector2.new(1, 1),
			tooltip = "내 아바타로 보기 (끄면 회색 더미)",
		})
		toggleMe.inst.ZIndex = 5
		-- animation packs / single pack animations: the 3D preview loops the
		-- animation; for a pack, chips pick the slot (idle, walk, ...)
		local animated = Anim.isPack(item) or Anim.isPackAnim(item)
		local slotRow = UI.frame(hero, {
			Size = UDim2.new(1, -56, 0, 26),
			Position = UDim2.new(0, 8, 1, -8),
			AnchorPoint = Vector2.new(0, 1),
			Visible = false,
		})
		slotRow.ZIndex = 5
		UI.list(slotRow, 4, true).Wraps = true
		local previewSlot = "idle"
		local function startPreviewAnim()
			if not animated then
				return
			end
			task.spawn(function()
				if Anim.isPackAnim(item) then
					local anim = Anim.packAssetAnimation(item)
					if my == viewToken then
						preview.playAnimation(anim)
					end
					return
				end
				local ok, anims = pcall(Anim.packAnimations, item.Id)
				if my ~= viewToken or not ok then
					return
				end
				UI.clear(slotRow)
				local chips = {}
				local function pick(slot)
					previewSlot = slot
					for s, c in chips do
						c.setSelected(s == slot)
					end
					preview.playAnimation(anims[slot])
				end
				for i, slot in Anim.PACK_SLOTS do
					if anims[slot[1]] then
						local chip = UI.button(slotRow, {
							text = slot[2],
							kind = "chip",
							autoX = true,
							size = UDim2.new(0, 0, 0, 24),
							textSize = 11,
							order = i,
							onClick = function()
								pick(slot[1])
							end,
						})
						chip.inst.ZIndex = 6
						chips[slot[1]] = chip
					end
				end
				slotRow.Visible = preview.inst.Visible
				pick(if anims[previewSlot] then previewSlot else next(anims))
			end)
		end
		local builtFor = nil
		local function build()
			local who = if Store.pref("previewAvatar") == "me" then "내 아바타" else "회색 더미"
			if builtFor == who then
				return
			end
			builtFor = who
			loadingLabel.Text = who .. "에 입히는 중..."
			task.spawn(function()
				if who == "내 아바타" and not Store.data.myAvatar then
					ctx.loadMyAvatar()
				end
				local ok, model = pcall(Rig.previewModel, ctx.previewBase(), item)
				if my ~= viewToken or builtFor ~= who then
					if ok and model then
						model:Destroy()
					end
					return
				end
				if ok then
					preview.setModel(model, true)
					startPreviewAnim()
					loadingLabel.Text = who .. " · 드래그 회전 · 휠 확대"
				else
					loadingLabel.Text = "미리보기 실패: " .. tostring(model)
					builtFor = nil
				end
			end)
		end
		local function setMode3D(on: boolean)
			Store.setPref("preview3D", on)
			preview.inst.Visible = on
			thumbBox.Visible = not on
			loadingLabel.Visible = on
			toggle3D.setSelected(on)
			toggleMe.inst.Visible = on
			slotRow.Visible = on and #slotRow:GetChildren() > 1
			toggleMe.setSelected(Store.pref("previewAvatar") == "me")
			if on then
				build()
			end
		end
		toggle3D.inst.Activated:Connect(function()
			setMode3D(not preview.inst.Visible)
		end)
		toggleMe.inst.Activated:Connect(function()
			Store.setPref("previewAvatar", if Store.pref("previewAvatar") == "me" then "dummy" else "me")
			toggleMe.setSelected(Store.pref("previewAvatar") == "me")
			build()
		end)
		setMode3D(Store.pref("preview3D") and Rig.isSupported(item))
		toggle3D.inst.Visible = Rig.isSupported(item)

		UI.label(scroll, { text = item.Name, weight = "Bold", textSize = 18, wrap = true, autoY = true, order = 3 })
		local creatorRow = UI.frame(scroll, { Size = UDim2.new(1, 0, 0, 20), LayoutOrder = 4 })
		UI.list(creatorRow, 4, true, Enum.VerticalAlignment.Center)
		UI.label(creatorRow, { text = "by", textSize = 13, color = "text3", autoX = true, size = UDim2.new(0, 0, 1, 0), order = 1 })
		local creatorButton = UI.button(creatorRow, {
			text = item.CreatorName or "…",
			kind = "link",
			autoX = true,
			size = UDim2.new(0, 0, 1, 0),
			textSize = 13,
			order = 2,
			tooltip = "이 크리에이터의 아이템 보기",
			onClick = function()
				if item.CreatorName then
					Store.setPref("creatorMode", "name")
					Store.setPref("creatorName", item.CreatorName)
					Store.setPref("creatorId", tonumber(item.CreatorTargetId) or 0)
					Store.setPref("creatorType", tostring(item.CreatorType or ""))
					navigate({ kind = "results", spec = currentSpec({ keyword = "" }), title = item.CreatorName })
				end
			end,
		})

		local meta = UI.frame(scroll, { Size = UDim2.new(1, 0, 0, 22), LayoutOrder = 5 })
		UI.list(meta, 6, true, Enum.VerticalAlignment.Center)
		local function metaRefresh()
			UI.clear(meta)
			local paid = not item.OffSale and (item.Price or 0) > 0
			if paid then
				UI.icon(meta, { name = "robux", size = 16, order = 1 })
			end
			UI.label(meta, { text = if paid then tostring(item.Price) else Catalog.priceText(item), weight = "Bold", textSize = 15, autoX = true, size = UDim2.new(0, 0, 1, 0), order = 2 })
			local typeText = if item.ItemType == "Bundle"
				then "번들 · " .. tostring(item.BundleType or "")
				else (Rig.TYPE_LABEL[item.AssetType] or tostring(item.AssetType or ""))
			UI.label(meta, { text = "·  " .. typeText, textSize = 13, color = "text2", autoX = true, size = UDim2.new(0, 0, 1, 0), order = 3 })
			if item.FavoriteCount then
				UI.label(meta, { text = "·  즐겨찾기 " .. Util.formatNumber(item.FavoriteCount), textSize = 13, color = "text2", autoX = true, size = UDim2.new(0, 0, 1, 0), order = 4 })
			end
			creatorButton.setText(item.CreatorName or "…")
		end
		metaRefresh()

		-- limited / in-game-only details, and the resale price chart on request
		local limitedBox = UI.frame(scroll, { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 5, Visible = false })
		UI.list(limitedBox, 6)
		local function limitedRefresh()
			UI.clear(limitedBox)
			limitedBox.Visible = item.Limited ~= nil or item.InGameOnly == true
			if not limitedBox.Visible then
				return
			end
			local line = UI.frame(limitedBox, { Size = UDim2.new(1, 0, 0, 20), LayoutOrder = 1 })
			UI.list(line, 6, true, Enum.VerticalAlignment.Center)
			local tag = UI.itemTag(line, item)
			tag.AnchorPoint = Vector2.zero
			tag.Position = UDim2.new()
			tag.LayoutOrder = 1
			local parts = {}
			if item.Limited then
				table.insert(parts, if item.Limited == "LimitedU" then "리미티드 U" else "리미티드")
				if item.Remaining and item.Total then
					table.insert(parts, if item.Remaining > 0
						then ("남은 수량 %s / %s"):format(Util.formatNumber(item.Remaining), Util.formatNumber(item.Total))
						else ("매진 (%s개)"):format(Util.formatNumber(item.Total)))
				end
				if item.Resale then
					table.insert(parts, "재판매가")
				end
			end
			if item.InGameOnly then
				table.insert(parts, "게임 안에서만 받을 수 있음")
			end
			UI.label(line, { text = table.concat(parts, " · "), textSize = 12, color = "text2", autoX = true, size = UDim2.new(0, 0, 1, 0), order = 2 })
			if item.Limited then
				local chartHolder = UI.frame(limitedBox, { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 3 })
				UI.list(chartHolder, 4)
				local loadBtn
				loadBtn = UI.button(limitedBox, {
					text = "가격 차트 불러오기",
					icon = "chart-line",
					kind = "secondary",
					autoX = true,
					size = UDim2.new(0, 0, 0, 28),
					textSize = 12,
					order = 2,
					onClick = function()
						loadBtn.inst.Visible = false
						UI.label(chartHolder, { text = "불러오는 중...", textSize = 12, color = "text3" })
						UI.skeleton(chartHolder, { Size = UDim2.new(1, 0, 0, 110), LayoutOrder = 2 }, 6)
						task.spawn(function()
							local data, err = Catalog.resaleData(item)
							if my ~= viewToken then
								return
							end
							if not data then
								UI.clear(chartHolder)
								UI.label(chartHolder, { text = "가격 기록을 불러오지 못함: " .. tostring(err), textSize = 12, color = "error", wrap = true, autoY = true })
								loadBtn.inst.Visible = true
								return
							end
							PriceChart.draw(chartHolder, data, item)
						end)
					end,
				})
			end
		end
		limitedRefresh()

		-- [입어보기] [bookmark] [...]
		local actions = UI.frame(scroll, { Size = UDim2.new(1, 0, 0, 34), LayoutOrder = 6 })
		local wear = UI.button(actions, {
			text = "",
			kind = "primary",
			icon = "shirt",
			size = UDim2.new(1, -80, 1, 0),
			onClick = function()
				-- bundle with no rig selected: create a new rig wearing it
				if item.ItemType == "Bundle" and not Rig.target and Rig.isSupported(item) then
					task.spawn(function()
						local model = ctx.newRig(root)
						if model then
							tryOn(item)
						end
					end)
					return
				end
				tryOn(item)
			end,
		})
		local favBtn = UI.iconButton(actions, {
			icon = "bookmark",
			kind = "secondary",
			size = 34,
			position = UDim2.new(1, -40, 0, 0),
			anchor = Vector2.new(1, 0),
			tooltip = "즐겨찾기",
			onClick = function()
				Store.toggleFavorite(item)
			end,
		})
		local more
		more = UI.iconButton(actions, {
			icon = "three-dots-horizontal",
			kind = "secondary",
			size = 34,
			position = UDim2.new(1, 0, 0, 0),
			anchor = Vector2.new(1, 0),
			tooltip = "더 보기",
			onClick = function()
				local pop = UI.popover(root, more.inst, { width = 230 })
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
				if item.ItemType ~= "Bundle" then
					entry(1, "arrow-down-to-line", "아이템 불러오기 (Workspace)", function()
						task.spawn(function()
							local inst, err = Rig.insertAsset(item.Id)
							status.set(if inst then "불러왔음: " .. inst.Name else "불러오기 실패: " .. tostring(err), if inst then "ok" else "error", 4)
						end)
					end)
				end
				entry(2, "person-standing", "이 아이템을 입힌 새 리그", function()
					task.spawn(function()
						local model = ctx.newRig(root)
						if model then
							tryOn(item)
						end
					end)
				end)
				-- plugins can't write the clipboard: show the link selected, ready for Ctrl+C
				entry(4, "two-stacked-squares", "링크 복사", function()
					ctx.showLink(root, ("https://www.roblox.com/%s/%d"):format(if item.ItemType == "Bundle" then "bundles" else "catalog", item.Id))
				end)
				entry(3, "magnifying-glass", "이 크리에이터의 다른 아이템", function()
					if item.CreatorName then
						Store.setPref("creatorMode", "name")
						Store.setPref("creatorName", item.CreatorName)
						Store.setPref("creatorId", tonumber(item.CreatorTargetId) or 0)
						Store.setPref("creatorType", tostring(item.CreatorType or ""))
						navigate({ kind = "results", spec = currentSpec({ keyword = "" }), title = item.CreatorName })
					end
				end)
			end,
		})
		local isEmote = Anim.isEmote(item)
		local function actionRefresh()
			if isEmote then
				local playingThis = Anim.isPlayingKey(Anim.emoteKey(item))
				wear.setText(if playingThis and not Anim.state.paused then "일시정지" elseif playingThis then "계속 재생" else "리그에서 재생")
				wear.setIcon(if playingThis and not Anim.state.paused then "pause-small" else "play-small")
				wear.setEnabled(true)
			else
				if item.ItemType == "Bundle" and not Rig.target then
					wear.setText("생성하기")
					wear.setIcon("person-standing")
				else
					local st = itemState(item)
				wear.setText(if st == "all" then "벗기" elseif st == "some" then "선택한 리그 모두에 입히기" else "입어보기")
					wear.setIcon("shirt")
				end
				wear.setEnabled(Rig.isSupported(item))
			end
			favBtn.setIcon("bookmark", Store.isFavorite(item.Id, item.ItemType))
		end
		if isEmote then
			conn(Anim.changed:Connect(function()
				if my == viewToken then
					actionRefresh()
				end
			end))
			-- loop toggle + emote favorite under the main button
			local opts = UI.frame(scroll, { Size = UDim2.new(1, 0, 0, 28), LayoutOrder = 6 })
			UI.list(opts, 8, true, Enum.VerticalAlignment.Center)
			local loopBox = UI.checkbox(opts, { label = "반복 재생", value = Anim.state.loop, onChange = Anim.setLoop })
			loopBox.inst.Size = UDim2.new(0, 110, 1, 0)
			local favE = UI.button(opts, {
				text = if Store.isEmoteFavorite(item.Id, item.ItemType) then "감정표현 즐겨찾기됨" else "애니메이션 창 즐겨찾기",
				icon = "person-jumping",
				kind = "ghost",
				autoX = true,
				size = UDim2.new(0, 0, 1, 0),
				textSize = 12,
			})
			favE.inst.Activated:Connect(function()
				local on = Store.toggleEmoteFavorite(item)
				favE.setText(if on then "감정표현 즐겨찾기됨" else "애니메이션 창 즐겨찾기")
			end)
			opts.LayoutOrder = 7
		end
		actionRefresh()
		local card = { update = actionRefresh }
		liveCards[card] = true
		frame.Destroying:Connect(function()
			liveCards[card] = nil
		end)
		if Anim.isPackAnim(item) then
			-- one animation out of a pack: wear it (main button) or just watch it, looping
			local playBtn = UI.button(scroll, { text = "", icon = "play-small", kind = "secondary", size = UDim2.new(1, 0, 0, 30), order = 7, textSize = 13 })
			local function playRefresh()
				local playingThis = Anim.isPlayingKey(Anim.emoteKey(item))
				playBtn.setText(if playingThis and not Anim.state.paused then "일시정지" elseif playingThis then "계속 재생" else "리그에서 재생 (반복)")
				playBtn.setIcon(if playingThis and not Anim.state.paused then "pause-small" else "play-small")
			end
			playBtn.inst.Activated:Connect(function()
				playEmote(item)
			end)
			conn(Anim.changed:Connect(function()
				if my == viewToken then
					playRefresh()
				end
			end))
			playRefresh()
		end

		if item.ItemType ~= "Bundle" then
			local adv = UI.frame(scroll, { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 8 })
			UI.list(adv, 6)
			local advList
			local advBtn
			advBtn = UI.button(adv, {
				text = "고급 정보 보기",
				icon = "chevron-small-down",
				kind = "link",
				autoX = true,
				size = UDim2.new(0, 0, 0, 22),
				textSize = 12,
				order = 1,
				onClick = function()
					if advList then
						advList.Visible = not advList.Visible
						advBtn.setIcon(if advList.Visible then "chevron-small-up" else "chevron-small-down")
						return
					end
					advBtn.setIcon("chevron-small-up")
					advList = UI.box(adv, "surface", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 2 }, 8)
					UI.padding(advList, 10, 10, 8, 8)
					UI.list(advList, 4)
					local loadingL = UI.label(advList, { text = "불러오는 중...", textSize = 12, color = "text3" })
					task.spawn(function()
						local info, err = Catalog.assetInfo(item.Id)
						if my ~= viewToken then
							return
						end
						loadingL:Destroy()
						if not info then
							UI.label(advList, { text = "불러오지 못함: " .. tostring(err), textSize = 12, color = "error", wrap = true, autoY = true })
							return
						end
						local function when(iso: string?): string?
							local ok, dt = pcall(DateTime.fromIsoDate, iso)
							return if ok and dt then dt:FormatLocalTime("YYYY-MM-DD HH:mm", "en-us") else nil
						end
						local rows = {
							{ "카테고리", info.category, "Roblox 마켓플레이스 분류" },
							{ "착용 부위", Rig.TYPE_LABEL[item.AssetType] or item.AssetType, "이 아이템이 붙는 자리 (에셋 종류)" },
							{ "만든 날짜", when(info.created), "처음 올라온 때 (내 컴퓨터 시간)" },
							{ "수정한 날짜", when(info.updated), "마지막으로 바뀐 때 (내 컴퓨터 시간)" },
							{ "1인당 구매 한도", if info.limitPerUser and info.limitPerUser > 0 then tostring(info.limitPerUser) else nil, "한 계정이 원가로 살 수 있는 개수" },
							{ "판매 위치", info.saleLocation, "Shop = 마켓플레이스, Experiences = 게임 안" },
							{ "판매량", if info.sales and info.sales > 0 then Util.formatNumber(info.sales) else nil, "Roblox가 공개하는 판매 수 (대부분 0으로 나옴)" },
						}
						for i, r in rows do
							if r[2] then
								local row = UI.frame(advList, { Size = UDim2.new(1, 0, 0, 20), LayoutOrder = i })
								local nameL = UI.label(row, { text = r[1], textSize = 12, color = "text2", autoX = true, size = UDim2.new(0, 0, 1, 0) })
								local tipIcon = UI.icon(row, { name = "circle-i", size = 14, color = "text3", position = UDim2.new(0, 0, 0.5, -7) })
								task.defer(function()
									-- right after the label's width is known
									tipIcon.Position = UDim2.new(0, nameL.TextBounds.X + 4, 0.5, -7)
								end)
								UI.tooltip(tipIcon, r[3])
								UI.label(row, { text = tostring(r[2]), textSize = 12, weight = "Medium", align = Enum.TextXAlignment.Right, size = UDim2.new(0.6, 0, 1, 0), position = UDim2.new(1, 0, 0, 0), anchor = Vector2.new(1, 0) })
							end
						end
					end)
				end,
			})
		end

		local idRow = UI.frame(scroll, { Size = UDim2.new(1, 0, 0, 30), LayoutOrder = 8 })
		UI.label(idRow, { text = "ID", textSize = 13, color = "text2", size = UDim2.new(0, 30, 1, 0) })
		local idBox = UI.input(idRow, { text = tostring(item.Id), size = UDim2.new(1, -30, 1, 0), position = UDim2.fromOffset(30, 0), textSize = 13 })
		idBox.TextEditable = false

		local desc = UI.label(scroll, { text = "", textSize = 13, color = "text2", wrap = true, autoY = true, order = 9 })
		desc.TextYAlignment = Enum.TextYAlignment.Top
		local included = UI.section(scroll, nil, 10)
		local related = UI.section(scroll, nil, 11)
		-- shown right away with skeletons; hidden again if nothing comes back
		UI.sectionHeader(related, { title = "비슷한 아이템", order = 0 })
		local relatedGrid, relatedCols = makeGrid(related, 1)
		local clearRelated = UI.skeletonCards(relatedGrid, 4)
		included.Visible = item.ItemType == "Bundle"
		local includedTitle = UI.label(included, { text = "포함된 아이템", weight = "Bold", textSize = 14, order = 0 })
		local includedSkeleton = UI.frame(included, { Size = UDim2.new(1, 0, 0, 56), LayoutOrder = 1 })
		UI.list(includedSkeleton, 6, true)
		for _ = 1, 5 do
			UI.skeleton(includedSkeleton, { Size = UDim2.fromOffset(56, 56) }, 6)
		end
		desc.RichText = true
		local descLinks = UI.frame(scroll, { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 9 })
		UI.list(descLinks, 6)
		local linksShown = false
		local function fillDesc()
			local text = string.gsub(item.Description or "", "\r", "")
			text = string.gsub(text, "[<>&]", { ["<"] = "&lt;", [">"] = "&gt;", ["&"] = "&amp;" })
			-- links look like links (underlined, accent colour)
			local accent = Theme.accent():ToHex()
			text = string.gsub(text, "(https?://[^%s]+)", ('<font color="#%s"><u>%%1</u></font>'):format(accent))
			desc.Text = text
			if not linksShown then
				local links = Catalog.parseLinks(item.Description)
				for i, link in links do
					if i > 4 then
						break
					end
					linksShown = true
					linkCard(descLinks, link, i, "설명 속 링크")
				end
			end
		end
		fillDesc()

		task.spawn(function()
			if not item._full then
				local full = Catalog.itemDetails(item.Id, item.ItemType)
				if my ~= viewToken then
					return
				end
				if full then
					for k, v in full do
						if item[k] == nil or k == "FavoriteCount" or k == "Description" then
							item[k] = v
						end
					end
					item._full = true
					metaRefresh()
					limitedRefresh()
					fillDesc()
				end
			end
			-- related items (Roblox recommendations)
			task.spawn(function()
				local AvatarEditorService = game:GetService("AvatarEditorService")
				local items = {}
				if item.ItemType == "Bundle" then
					local ok, recs = Util.pcallRetry(AvatarEditorService.GetRecommendedBundlesAsync, AvatarEditorService, item.Id)
					if ok then
						for _, b in recs do
							table.insert(items, {
								Id = b.Id,
								ItemType = "Bundle",
								Name = b.Name,
								BundleType = item.BundleType,
								Price = b.Product and b.Product.PriceInRobux,
								OffSale = b.Product == nil,
								CreatorName = b.Creator and b.Creator.Name,
							})
						end
					end
				elseif item.AssetType and Enum.AvatarAssetType[item.AssetType] then
					local ok, recs = Util.pcallRetry(AvatarEditorService.GetRecommendedAssetsAsync, AvatarEditorService, Enum.AvatarAssetType[item.AssetType], item.Id)
					if ok then
						local ids = {}
						for _, rec in recs do
							if rec.Item and rec.Item.AssetId then
								table.insert(ids, rec.Item.AssetId)
							end
						end
						local details = Catalog.assetDetails(ids)
						for _, id in ids do
							if details[id] then
								table.insert(items, details[id])
							end
						end
					end
				end
				if my ~= viewToken then
					return
				end
				clearRelated()
				if #items == 0 then
					related.Visible = false
					return
				end
				task.wait()
				local first = math.min(#items, relatedCols() * 2)
				for i = 1, first do
					makeCard(relatedGrid, items[i], i)
				end
				if #items > first then
					local moreBtn
					moreBtn = UI.button(related, {
						text = ("더 보기 (%d)"):format(#items - first),
						kind = "secondary",
						autoX = true,
						size = UDim2.new(0, 0, 0, 28),
						textSize = 12,
						order = 2,
						onClick = function()
							moreBtn.inst:Destroy()
							for i = first + 1, #items do
								makeCard(relatedGrid, items[i], i)
							end
							refreshEquipped()
						end,
					})
				end
				refreshEquipped()
				warmBundles(items)
			end)
			if item.ItemType == "Bundle" then
				local ok, binfo = pcall(Rig.bundleInfo, item.Id)
				if my ~= viewToken then
					return
				end
				includedSkeleton:Destroy()
				if not ok then
					included.Visible = false
					return
				end
				included.Visible = #binfo.assets > 0
				local _ = includedTitle
				local strip = UI.frame(included, { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 1 })
				UI.new("UIGridLayout", { CellSize = UDim2.fromOffset(56, 56), CellPadding = UDim2.fromOffset(6, 6), Parent = strip })
				for _, a in binfo.assets do
					local t = UI.box(strip, "thumb", {}, 6)
					UI.new("ImageLabel", { BackgroundTransparency = 1, Image = ("rbxthumb://type=Asset&id=%d&w=150&h=150"):format(a.id), Size = UDim2.fromScale(1, 1), Parent = t })
					UI.tooltip(t, (Rig.TYPE_LABEL[a.assetType] or a.assetType) .. " · 클릭해서 자세히 보기")
					-- click: open the included item's own page
					local hit = UI.new("TextButton", { BackgroundTransparency = 1, Text = "", Size = UDim2.fromScale(1, 1), ZIndex = 3, Parent = t })
					local stroke = UI.new("UIStroke", { Thickness = 1.5, Transparency = 1, Color = Theme.accent(), ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = t })
					hit.MouseEnter:Connect(function()
						stroke.Transparency = 0
					end)
					hit.MouseLeave:Connect(function()
						stroke.Transparency = 1
					end)
					local opening = false
					hit.Activated:Connect(function()
						if opening then
							return
						end
						opening = true
						status.set("불러오는 중...")
						task.spawn(function()
							local full = Catalog.itemDetails(a.id, "Asset")
							opening = false
							if full then
								full.AssetType = full.AssetType or a.assetType
								status.set("")
								openItem(full)
							else
								status.set("아이템 정보를 못 불러왔음", "error", 4)
							end
						end)
					end)
				end
				actionRefresh()
			end
		end)
	end

	-- Settings view --------------------------------------------------------
	local function buildSettings(_view, frame, my)
		local scroll = UI.scroll(frame)
		UI.padding(scroll, 12, 12, 10, 20)
		UI.list(scroll, 18)
		breadcrumb(scroll, "설정", 0)

		-- language (labels are bilingual on purpose so they read the same either way)
		local langSec = UI.section(scroll, "언어 / Language", 1)
		local detected = if Lang.detect() == "ko" then "한국어" else "English"
		UI.radioGroup(langSec, {
			items = {
				{ "auto", ("Auto / 자동  (Studio · Windows → %s)"):format(detected) },
				{ "ko", "한국어" },
				{ "en", "English" },
			},
			value = Store.pref("language") or "auto",
			order = 1,
			onChange = function(v)
				Store.setPref("language", v)
				Lang.set(v)
			end,
		})

		local win = UI.section(scroll, "창 위치", 2)
		for i, w in { { "main", "Avatar Studio 메인 창" }, { "anim", "애니메이션 창" } } do
			local widget = ctx.widgets[w[1]]
			UI.label(win, { text = w[2], textSize = 13, color = "text2", order = i * 10 })
			local radio = UI.radioGroup(win, {
				items = { { "dock", "Studio 패널 (DockWidget)" }, { "overlay", "뷰포트 위에 띄우기 (CoreGui)" } },
				value = widget.getMode(),
				order = i * 10 + 1,
				onChange = function(mode)
					widget.setMode(mode)
				end,
			})
			conn(widget.onModeChanged(function(m)
				radio.set(m)
			end))
		end
		UI.checkbox(win, {
			label = "뷰포트 패널 표시",
			value = Store.pref("quickBar"),
			order = 40,
			onChange = function(v)
				Store.setPref("quickBar", v)
				ctx.quickBar.setVisible(v)
			end,
		})

		local rigSec = UI.section(scroll, "새 리그", 3)
		UI.radioGroup(rigSec, {
			items = { { "ask", "매번 R6 / R15 물어보기" }, { "R15", "항상 R15" }, { "R6", "항상 R6" } },
			value = Store.pref("newRigMode"),
			order = 1,
			onChange = function(v)
				Store.setPref("newRigMode", v)
			end,
		})

		local prevSec = UI.section(scroll, "아이템 미리보기 아바타", 4)
		local meStatus
		UI.radioGroup(prevSec, {
			items = { { "dummy", "회색 더미" }, { "me", "내 아바타" } },
			value = Store.pref("previewAvatar"),
			order = 1,
			onChange = function(v)
				Store.setPref("previewAvatar", v)
				if v == "me" and not Store.data.myAvatar then
					task.spawn(function()
						meStatus.Text = "내 아바타 불러오는 중..."
						local ok, err = ctx.loadMyAvatar()
						meStatus.Text = if ok then "불러와서 저장했음" else "실패: " .. tostring(err)
					end)
				end
			end,
		})
		local meRow = UI.frame(prevSec, { Size = UDim2.new(1, 0, 0, 30), LayoutOrder = 2 })
		meStatus = UI.label(meRow, { text = "", textSize = 12, color = "text3", size = UDim2.new(1, -150, 1, 0) })
		local function meText()
			local a = Store.data.myAvatar
			meStatus.Text = if a then ("저장된 내 아바타: %s"):format(os.date("%Y-%m-%d %H:%M", a.saved or 0)) else "저장된 내 아바타 없음"
		end
		meText()
		UI.button(meRow, {
			text = "다시 불러오기",
			icon = "arrow-rotate-right",
			kind = "secondary",
			autoX = true,
			size = UDim2.new(0, 0, 1, 0),
			position = UDim2.new(1, 0, 0, 0),
			anchor = Vector2.new(1, 0),
			textSize = 12,
			onClick = function()
				task.spawn(function()
					meStatus.Text = "불러오는 중..."
					local ok, err = ctx.loadMyAvatar()
					if my == viewToken then
						if ok then
							meText()
						else
							meStatus.Text = "실패: " .. tostring(err)
						end
					end
				end)
			end,
		})

		local pathSec = UI.section(scroll, "플레이스 아바타 저장 위치", 5)
		local pathRow = UI.frame(pathSec, { Size = UDim2.new(1, 0, 0, 32), LayoutOrder = 1 })
		local pathBox = UI.input(pathRow, { text = Rig.placePath(), icon = "folder", size = UDim2.new(1, -78, 1, 0), textSize = 13 })
		UI.button(pathRow, {
			text = "적용",
			size = UDim2.new(0, 70, 1, 0),
			position = UDim2.new(1, 0, 0, 0),
			anchor = Vector2.new(1, 0),
			onClick = function()
				Rig.setPlacePath(pathBox.Text)
				pathBox.Text = Rig.placePath()
				status.set("저장 위치: " .. Rig.placePath(), "ok", 3)
			end,
		})
		UI.label(pathSec, {
			text = "예: ServerStorage/AvatarStudio_Outfits, ReplicatedStorage/Avatars. 이 값은 플레이스(ServerStorage 속성)에 저장돼서 Team Create로 함께 작업하는 사람들도 같은 위치를 씀.",
			textSize = 12,
			color = "text3",
			wrap = true,
			autoY = true,
			order = 2,
		})

		local wearSec = UI.section(scroll, "착용 규칙", 6)
		UI.checkbox(wearSec, {
			label = "Roblox 착용 한도 무시 (우회)",
			value = Store.pref("bypassLimits"),
			order = 1,
			onChange = function(v)
				Store.setPref("bypassLimits", v)
				Rig.bypassLimits = v
			end,
		})
		UI.label(wearSec, {
			text = "끄면 Roblox 규칙대로 모자 3개, 헤어·바지 등은 종류마다 1개만 입고, 넘치면 가장 먼저 입은 것을 벗음. 켜면 바지 여러 벌, 헤어 여러 개처럼 제한 없이 겹쳐 입힘 (Studio에서는 그대로 보임, 게임 안 플레이어 아바타에는 적용 안 될 수 있음).",
			textSize = 12,
			color = "text3",
			wrap = true,
			autoY = true,
			order = 2,
		})

		-- Roblox web APIs (creator off-sale search, group lookup, user creations)
		local Relay = require(script.Parent.LocalRobloxRelay)
		local webSec = UI.section(scroll, "Roblox 웹 요청", 7)
		-- status + re-check, always visible
		local statusRow = UI.frame(webSec, { Size = UDim2.new(1, 0, 0, 28), LayoutOrder = 2 })
		local relayStatus = UI.label(statusRow, { text = "", textSize = 12, color = "text2", size = UDim2.new(1, -110, 1, 0) })
		local function proxyName(): string
			return string.match(Relay.proxyTemplate, "^https?://([^/]+)") or Relay.proxyTemplate
		end
		local function refreshRelay(force: boolean?)
			relayStatus.Text = "로컬 중계 확인 중..."
			task.spawn(function()
				local port = if Relay.mode == "off" or Relay.mode == "proxy" then nil else Relay.findPort(force)
				if my ~= viewToken then
					return
				end
				relayStatus.Text = if Relay.mode == "off"
					then "웹 요청 꺼짐 — 크리에이터 판매 중지 검색과 크리에이션은 쓸 수 없음"
					elseif Relay.mode == "proxy" then ("프록시 사이트 사용 중 (%s)"):format(proxyName())
					elseif port then ("로컬 중계 연결됨 (127.0.0.1:%d)"):format(port)
					else ("로컬 중계 꺼져 있음 — 프록시 사이트 사용 중 (%s)"):format(proxyName())
			end)
		end
		UI.button(statusRow, {
			text = "다시 확인",
			icon = "arrow-spin-clockwise",
			kind = "secondary",
			autoX = true,
			size = UDim2.new(0, 0, 1, 0),
			position = UDim2.new(1, 0, 0, 0),
			anchor = Vector2.new(1, 0),
			textSize = 12,
			onClick = function()
				refreshRelay(true)
			end,
		})
		UI.radioGroup(webSec, {
			items = {
				{ "auto", "자동 (로컬 중계 → 프록시 사이트)" },
				{ "proxy", "프록시 사이트만" },
				{ "off", "끄기 (Studio API만)" },
			},
			value = Store.pref("webMode"),
			order = 1,
			onChange = function(v)
				Store.setPref("webMode", v)
				Relay.mode = v
				refreshRelay(true)
			end,
		})
		UI.label(webSec, {
			text = "Studio는 roblox.com에 직접 요청할 수 없어서 중계를 거침. 로컬 중계(LocalRobloxRelay의 start-relay.cmd)를 켜두면 내 PC 안에서만 처리돼서 빠르고 요청 제한에 덜 걸림. 꺼져 있으면 프록시 사이트(기본 roproxy.com)를 씀.",
			textSize = 12,
			color = "text3",
			wrap = true,
			autoY = true,
			order = 3,
		})

		-- advanced: relay port, proxy website
		local advanced = UI.frame(webSec, { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 5 })
		UI.list(advanced, 6)
		local advOpen = Store.pref("relayPort") > 0 or Store.pref("proxyTemplate") ~= ""
		advanced.Visible = advOpen
		UI.button(webSec, {
			text = "고급: 중계 포트 · 프록시 사이트",
			iconRight = "chevron-small-down",
			kind = "link",
			autoX = true,
			size = UDim2.new(0, 0, 0, 22),
			textSize = 12,
			order = 4,
			onClick = function()
				advOpen = not advOpen
				advanced.Visible = advOpen
			end,
		})
		UI.label(advanced, { text = "로컬 중계 포트", weight = "Medium", textSize = 12, order = 1 })
		local portBox = UI.input(advanced, {
			placeholder = "포트 (비우면 22600~22609 자동)",
			text = if Store.pref("relayPort") > 0 then tostring(Store.pref("relayPort")) else "",
			size = UDim2.new(1, 0, 0, 30),
			textSize = 12,
			order = 2,
		})
		portBox.FocusLost:Connect(function()
			local n = tonumber(portBox.Text)
			n = if n and n >= 1 and n <= 65535 then math.floor(n) else 0
			portBox.Text = if n > 0 then tostring(n) else ""
			Store.setPref("relayPort", n)
			Relay.manualPort = if n > 0 then n else nil
			refreshRelay(true)
		end)
		UI.label(advanced, {
			text = "중계를 다른 포트로 켰을 때만 입력 (start-relay.cmd -Port 23000 / node relay.js 23000). 이 포트를 먼저 확인하고, 없으면 22600~22609도 찾아봄.",
			textSize = 11,
			color = "text3",
			wrap = true,
			autoY = true,
			order = 3,
		})

		UI.label(advanced, { text = "프록시 사이트", weight = "Medium", textSize = 12, order = 4 })
		local proxyBox = UI.input(advanced, {
			placeholder = Relay.DEFAULT_PROXY,
			text = Store.pref("proxyTemplate"),
			size = UDim2.new(1, 0, 0, 30),
			textSize = 12,
			order = 5,
		})
		local proxyNote = UI.label(advanced, { text = "", textSize = 11, color = "text3", wrap = true, autoY = true, order = 6 })
		local function showProxyNote(err: string?)
			if err then
				proxyNote.Text = err
				proxyNote.TextColor3 = Theme.c("error")
				return
			end
			proxyNote.TextColor3 = Theme.c("text3")
			proxyNote.Text = ("{sub} = catalog · {host} = catalog.roblox.com · {path} = /v2/...?query. 비우면 기본값(roproxy). 예: https://{sub}.roproxy.com{path} 또는 https://내프록시.com/{host}{path}. 쿠키 없이 공개 정보만 보내지만, 믿을 수 있는 곳만 쓰세요.\n지금: %s"):format(
				Relay.proxyUrl("catalog.roblox.com", "/v2/search/items/details?Keyword=hat") or "-"
			)
		end
		proxyBox.FocusLost:Connect(function()
			local t = string.gsub(proxyBox.Text, "^%s+", "")
			t = string.gsub(t, "%s+$", "")
			if t ~= "" and not Relay.isValidTemplate(t) then
				showProxyNote("주소는 http(s):// 로 시작하고 {path} 가 들어가야 함 (예: https://{sub}.roproxy.com{path})")
				return
			end
			proxyBox.Text = t
			Store.setPref("proxyTemplate", t)
			Relay.proxyTemplate = if t ~= "" then t else Relay.DEFAULT_PROXY
			showProxyNote()
			refreshRelay(false)
		end)
		showProxyNote()
		refreshRelay(false)

		-- external API on _G (scripts, other plugins, AI tools)
		local apiSec = UI.section(scroll, "외부 API (_G)", 8)
		local apiStatus = UI.label(apiSec, { text = "", textSize = 12, color = "text2", wrap = true, autoY = true, order = 2 })
		local function refreshApi()
			local name = ctx.exposeApi()
			apiStatus.Text = if name
				then ("켜짐 — _G.%s (명령창에서 print(select(2, _G.%s.help())) 로 목록 확인)"):format(name, name)
				else "꺼짐"
		end
		UI.checkbox(apiSec, {
			label = "_G에 API 노출 (스크립트 · 다른 플러그인 · AI 도구에서 사용)",
			value = Store.pref("apiEnabled"),
			order = 1,
			onChange = function(v)
				Store.setPref("apiEnabled", v)
				refreshApi()
			end,
		})
		local apiNameRow = UI.frame(apiSec, { Size = UDim2.new(1, 0, 0, 30), LayoutOrder = 3 })
		local apiNameBox = UI.input(apiNameRow, {
			placeholder = "AvatarStudio_akspp",
			text = Store.pref("apiName"),
			size = UDim2.new(1, -96, 1, 0),
			textSize = 12,
		})
		UI.button(apiNameRow, {
			text = "기본값",
			kind = "secondary",
			autoX = true,
			size = UDim2.new(0, 0, 1, 0),
			position = UDim2.new(1, 0, 0, 0),
			anchor = Vector2.new(1, 0),
			textSize = 12,
			onClick = function()
				apiNameBox.Text = "AvatarStudio_akspp"
				Store.setPref("apiName", "AvatarStudio_akspp")
				refreshApi()
			end,
		})
		local apiNote = UI.label(apiSec, {
			text = "속성 이름은 영문 · 숫자 · _ 만 (숫자로 시작 불가). 함수 설명: 저장소의 docs/API.md",
			textSize = 11,
			color = "text3",
			wrap = true,
			autoY = true,
			order = 4,
		})
		apiNameBox.FocusLost:Connect(function()
			local t = string.gsub(string.gsub(apiNameBox.Text, "^%s+", ""), "%s+$", "")
			if not string.match(t, "^[%a_][%w_]*$") then
				apiNote.TextColor3 = Theme.c("error")
				apiNameBox.Text = Store.pref("apiName")
				return
			end
			apiNote.TextColor3 = Theme.c("text3")
			Store.setPref("apiName", t)
			refreshApi()
		end)
		refreshApi()

		local dataSec = UI.section(scroll, "저장 데이터", 9)
		local MONO = Font.new("rbxasset://fonts/families/BuilderMono.json")
		local KEY_COLORS = { main = "accent", index = "warn", outfits = "partial" }
		local function kb(bytes: number): string
			return if bytes < 1024 then ("%d B"):format(bytes) else ("%.1f KB"):format(bytes / 1024)
		end
		-- selectable (Ctrl+A / Ctrl+C) monospace text
		local function monoBox(parent, text, props)
			local box = UI.new("TextBox", {
				Text = text,
				TextEditable = false,
				ClearTextOnFocus = false,
				BackgroundTransparency = 1,
				FontFace = MONO,
				TextSize = 13,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
				Parent = parent,
			})
			Theme.bind(box, "TextColor3", "text")
			for k, v in props or {} do
				box[k] = v
			end
			return box
		end
		local function dot(parent, color, pos)
			local d = UI.box(parent, color, { Size = UDim2.fromOffset(8, 8), Position = pos }, 4)
			return d
		end

		-- summary: total + one bar split by key
		local head = UI.frame(dataSec, { Size = UDim2.new(1, 0, 0, 34), LayoutOrder = 1 })
		local totalLabel = UI.label(head, { text = "", weight = "Bold", textSize = 22, autoX = true, size = UDim2.new(0, 0, 1, 0) })
		local totalSub = UI.label(head, { text = "", textSize = 12, color = "text3", size = UDim2.new(0.6, 0, 1, 0), position = UDim2.new(1, 0, 0, 0), anchor = Vector2.new(1, 0), align = Enum.TextXAlignment.Right })
		local bar = UI.box(dataSec, "surface", { Size = UDim2.new(1, 0, 0, 8), LayoutOrder = 2, ClipsDescendants = true }, 4)
		UI.list(bar, 2, true)

		local keyCard = UI.box(dataSec, "surface", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 3 }, 10)
		UI.padding(keyCard, 12, 12, 10, 10)
		UI.list(keyCard, 10)

		local okId, uid = pcall(StudioService.GetUserId, StudioService)
		local pathRow = UI.box(dataSec, "field", { Size = UDim2.new(1, 0, 0, 32), LayoutOrder = 4 }, 8)
		UI.icon(pathRow, { name = "folder", size = 16, color = "text3", position = UDim2.new(0, 10, 0.5, -8) })
		monoBox(pathRow, ("%%LOCALAPPDATA%%\\Roblox\\%s\\InstalledPlugins\\0\\settings.json"):format(if okId then tostring(uid) else "<UserId>"), {
			Size = UDim2.new(1, -40, 1, 0),
			Position = UDim2.fromOffset(32, 0),
			TextSize = 12,
		})
		UI.label(dataSec, {
			text = "이 PC · 이 Roblox 계정 전용 (다른 PC와 동기화 안 됨). 이 파일은 로컬 플러그인과 Studio 기본 플러그인이 같이 쓰므로 키마다 AvatarStudio_ 를 붙임. 키 이름은 클릭해서 Ctrl+C로 복사 가능.",
			textSize = 11,
			color = "text3",
			wrap = true,
			autoY = true,
			order = 5,
		})

		-- what lives in the place itself
		local placeCard = UI.box(dataSec, "surface", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 6 }, 10)
		UI.padding(placeCard, 12, 12, 10, 10)
		UI.list(placeCard, 8)

		local expanded = false
		local function keyRow(parent, order, color, key, size, desc, onToggle)
			local row = UI.frame(parent, { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = order })
			UI.list(row, 2)
			local top = UI.frame(row, { Size = UDim2.new(1, 0, 0, 20), LayoutOrder = 1 })
			if color then
				dot(top, color, UDim2.new(0, 0, 0.5, -4))
			end
			monoBox(top, key, { Size = UDim2.new(1, -(if onToggle then 110 else 86), 1, 0), Position = UDim2.fromOffset(if color then 16 else 0, 0) })
			UI.label(top, { text = size, textSize = 12, weight = "Medium", color = "text2", size = UDim2.new(0, 70, 1, 0), position = UDim2.new(1, if onToggle then -26 else 0, 0, 0), anchor = Vector2.new(1, 0), align = Enum.TextXAlignment.Right })
			if onToggle then
				UI.iconButton(top, {
					icon = if expanded then "chevron-small-up" else "chevron-small-down",
					size = 22,
					position = UDim2.new(1, 0, 0.5, 0),
					anchor = Vector2.new(1, 0.5),
					tooltip = "펼치기 / 접기",
					onClick = onToggle,
				})
			end
			if desc then
				local holder = UI.frame(row, { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 2 })
				UI.padding(holder, if color then 16 else 0, 0, 0, 0)
				UI.label(holder, { text = desc, textSize = 11, color = "text3", wrap = true, autoY = true })
			end
			return row
		end

		local function refreshUsage()
			UI.clear(bar)
			UI.list(bar, 2, true)
			UI.clear(keyCard)
			UI.list(keyCard, 10)
			local info = Store.keyInfo()
			local total = 0
			for _, k in info do
				total += k.bytes
			end
			totalLabel.Text = kb(total)
			totalSub.Text = ("settings.json 안의 키 %d개"):format(2 + info[3].count)
			for _, k in info do
				if k.bytes > 0 then
					local seg = UI.box(bar, KEY_COLORS[k.kind], { Size = UDim2.new(k.bytes / math.max(total, 1), -2, 1, 0) }, 0)
					local _ = seg
				end
			end
			local d = Store.data
			keyRow(keyCard, 1, KEY_COLORS.main, info[1].key, kb(info[1].bytes), ("설정 · 즐겨찾기 %d · 최근 %d · 감정표현 즐겨찾기 %d · 색 %d · 창 위치"):format(#d.favorites, #d.recent, #d.emoteFavorites, #d.customColors))
			keyRow(keyCard, 2, KEY_COLORS.index, info[2].key, kb(info[2].bytes), ("저장한 아바타 ID 목록 (%d개, 최신 순)"):format(info[2].count))
			keyRow(keyCard, 3, KEY_COLORS.outfits, info[3].key .. (" ×%d"):format(info[3].count), kb(info[3].bytes), "아바타 하나에 키 하나 (이름 · 모습 · 썸네일 각도 · 커스텀 액세서리/툴)", if info[3].count > 0
				then function()
					expanded = not expanded
					refreshUsage()
				end
				else nil)
			if expanded then
				local list = UI.frame(keyCard, { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 4 })
				UI.list(list, 4)
				UI.padding(list, 16, 0, 0, 0)
				for i, c in info[3].children do
					local r = UI.frame(list, { Size = UDim2.new(1, 0, 0, 18), LayoutOrder = i })
					monoBox(r, c.key, { Size = UDim2.new(0.62, 0, 1, 0), TextSize = 11 })
					UI.label(r, {
						text = c.name .. (if c.extras then " · 커스텀" else ""),
						textSize = 11,
						color = "text2",
						size = UDim2.new(0.38, -60, 1, 0),
						position = UDim2.new(0.62, 6, 0, 0),
					})
					UI.label(r, { text = kb(c.bytes), textSize = 11, color = "text3", size = UDim2.new(0, 56, 1, 0), position = UDim2.new(1, 0, 0, 0), anchor = Vector2.new(1, 0), align = Enum.TextXAlignment.Right })
				end
			end

			-- place
			UI.clear(placeCard)
			UI.list(placeCard, 8)
			UI.label(placeCard, { text = "이 플레이스에 저장되는 것", weight = "Bold", textSize = 13, order = 0 })
			local ServerStorage = game:GetService("ServerStorage")
			local pathAttr = ServerStorage:GetAttribute("AvatarStudio_OutfitPath")
			local folder = Rig.placeFolder(false)
			local placed = if folder then #Rig.placeOutfits() else 0
			keyRow(placeCard, 1, "text3", "ServerStorage@AvatarStudio_OutfitPath", if pathAttr then "설정됨" else "기본값",
				if pathAttr then ("플레이스 아바타 저장 위치 = %s (팀원과 공유)"):format(tostring(pathAttr)) else ("저장 위치를 바꾸면 생기는 속성 (지금은 기본값 %s)"):format(Rig.DEFAULT_PLACE_PATH))
			keyRow(placeCard, 2, "text3", Rig.placePath(), ("%d개"):format(placed), "플레이스에 저장한 아바타 (HumanoidDescription, 커스텀은 AS_Extras 폴더, 썸네일 각도는 AS_ViewYaw/Pitch/Zoom 속성)")
			keyRow(placeCard, 3, "text3", "AS_Custom · AS_Pos · AS_Rot · AS_Scale", "속성", "커스텀 액세서리·툴과 그 미세 조정값 (AS_BaseAtt · AS_BaseSize 포함). 화살표 도구 사용 중엔 AS_JointOff 가 잠깐 붙음")
		end
		refreshUsage()
		local btns = UI.frame(dataSec, { Size = UDim2.new(1, 0, 0, 30), LayoutOrder = 7 })
		UI.list(btns, 8, true)
		local function confirmButton(text, order, action)
			local armed = false
			local b
			b = UI.button(btns, {
				text = text,
				kind = "secondary",
				autoX = true,
				size = UDim2.new(0, 0, 1, 0),
				textSize = 13,
				order = order,
				onClick = function()
					if not armed then
						armed = true
						b.setText("한 번 더 누르면 삭제")
						task.delay(3, function()
							if armed then
								armed = false
								b.setText(text)
							end
						end)
						return
					end
					armed = false
					b.setText(text)
					action()
					refreshUsage()
				end,
			})
		end
		confirmButton("최근 기록 지우기", 1, Store.clearRecent)
		confirmButton("즐겨찾기 비우기", 2, function()
			table.clear(Store.data.favorites)
			Store.save()
		end)

		local about = UI.section(scroll, "정보", 10)
		UI.label(about, {
			text = ("Avatar Studio v%s · MIT 라이선스. Roblox Corporation과 관계없는 비공식 플러그인이며, Roblox가 만들거나 승인·지원하지 않음. \"Roblox\"는 Roblox Corporation의 상표."):format(require(script.Parent.Version)),
			textSize = 11,
			color = "text3",
			wrap = true,
			autoY = true,
			order = 1,
		})
		UI.button(about, {
			text = "라이선스 보기",
			kind = "secondary",
			autoX = true,
			size = UDim2.new(0, 0, 0, 28),
			textSize = 12,
			order = 2,
			onClick = function()
				-- src/License.txt (Rojo: a StringValue), a copy of LICENSE
				local sv = script.Parent:FindFirstChild("License")
				local modal = UI.modal(root, { title = "라이선스", width = 460, height = 520 })
				local l = UI.label(modal.body, { text = if sv and sv:IsA("StringValue") then sv.Value else "MIT", textSize = 12, color = "text2", wrap = true, autoY = true, order = 1 })
				l.TextYAlignment = Enum.TextYAlignment.Top
			end,
		})
	end

	---------------------------------------------------------------------------
	-- Navigation
	---------------------------------------------------------------------------
	local builders = { home = buildHome, results = buildResults, list = buildResults, item = buildItem, settings = buildSettings }

	-- Pages you leave are kept (hidden) so going back returns to the same scroll
	-- position and loaded results; only the last KEEP_FRAMES stay alive, older
	-- history entries are rebuilt. Each page gets a unique token: async work of a
	-- page only applies while its token is the current one.
	local KEEP_FRAMES = 5
	local nextToken = 0

	local function build(view)
		nextToken += 1
		viewToken = nextToken
		currentView = view
		viewFrame = UI.frame(body)
		builders[view.kind](view, viewFrame, viewToken)
	end

	local function dropCurrent()
		if viewFrame then
			viewFrame:Destroy()
			viewFrame = nil
		end
	end

	local function render(view)
		dropCurrent()
		build(view)
	end

	function navigate(view, replace: boolean?)
		if currentView and viewFrame and not replace then
			viewFrame.Visible = false
			table.insert(history, { view = currentView, frame = viewFrame, token = viewToken })
			local alive = 0
			for i = #history, 1, -1 do
				local h = history[i]
				if h.frame then
					alive += 1
					if alive > KEEP_FRAMES then
						h.frame:Destroy()
						h.frame = nil
					end
				end
			end
			if #history > 30 then
				local old = table.remove(history, 1)
				if old.frame then
					old.frame:Destroy()
				end
			end
			viewFrame = nil
			build(view)
		else
			render(view)
		end
	end

	function goHome()
		for _, h in history do
			if h.frame then
				h.frame:Destroy()
			end
		end
		table.clear(history)
		render({ kind = "home" })
	end

	function Shop.back()
		local h = table.remove(history)
		if not h then
			render({ kind = "home" })
			return
		end
		dropCurrent()
		if h.frame and h.frame.Parent then
			-- the page as it was: same scroll position, same loaded results
			currentView, viewFrame, viewToken = h.view, h.frame, h.token
			viewFrame.Visible = true
		else
			build(h.view)
		end
	end

	function openItem(item)
		navigate({ kind = "item", item = item })
	end

	local function runSearch()
		local text = searchBox.Text
		local spec = currentSpec({ keyword = text })
		if currentView and currentView.kind == "results" and currentView.spec then
			spec.category = currentView.spec.category
			spec.sub = currentView.spec.sub
		end
		local cat = Catalog.category(spec.category)
		local label = if text ~= "" then ("\"%s\""):format(text) elseif cat then cat.label else "전체"
		navigate({ kind = "results", spec = spec, title = label }, currentView ~= nil and currentView.kind == "results")
	end
	searchBox.FocusLost:Connect(function(enter)
		if enter then
			runSearch()
		end
	end)

	function rerunWithFilters()
		local override = categoryOverride
		categoryOverride = nil
		if currentView and currentView.kind == "results" then
			local category, sub, title = currentView.spec.category, currentView.spec.sub, currentView.title
			if override ~= nil and override ~= (category or "") then
				local cat = Catalog.category(override)
				category, sub = if override == "" then nil else override, nil
				if (currentView.spec.keyword or "") == "" then
					title = if cat then cat.label else "전체"
				end
			end
			local spec = currentSpec({ keyword = currentView.spec.keyword, category = category, sub = sub })
			navigate({ kind = "results", spec = spec, title = title }, true)
		elseif override ~= nil and override ~= "" then
			-- picked a category from the home page: show it
			local cat = Catalog.category(override)
			navigate({ kind = "results", spec = currentSpec({ category = override, keyword = searchBox.Text }), title = if cat then cat.label else "" })
		end
	end

	---------------------------------------------------------------------------
	-- Side menu (slides in) and filter modal
	---------------------------------------------------------------------------
	function openFilters()
		local changed = false
		local modal
		modal = UI.modal(root, {
			title = "필터",
			width = 380,
			height = 620,
			footer = true,
			onClose = function()
				if changed then
					rerunWithFilters()
				end
			end,
		})
		local function mark()
			changed = true
		end
		local b = modal.body
		UI.label(b, { text = "정렬 기준", weight = "Bold", textSize = 15, order = 1 })
		sortSection(b, 2, mark)
		UI.divider(b, 3)
		UI.label(b, { text = "크리에이터", weight = "Bold", textSize = 15, order = 4 })
		creatorSection(b, 5, mark)
		UI.divider(b, 6)
		UI.label(b, { text = "가격", weight = "Bold", textSize = 15, order = 7 })
		priceSection(b, 8, mark)

		UI.button(modal.footer, {
			text = "초기화",
			kind = "ghost",
			size = UDim2.new(0, 90, 1, 0),
			onClick = function()
				Store.resetFilters()
				changed = true
				modal.close()
			end,
		})
		UI.button(modal.footer, {
			text = "적용",
			kind = "primary",
			size = UDim2.new(0, 110, 1, 0),
			position = UDim2.new(1, 0, 0, 0),
			anchor = Vector2.new(1, 0),
			onClick = function()
				changed = true
				modal.close()
			end,
		})
	end

	---------------------------------------------------------------------------
	-- Target / state wiring
	---------------------------------------------------------------------------
	local function updateTarget()
		refreshEquipped()
		if currentView and currentView.kind == "list" and currentView.source == "wearing" then
			render(currentView)
		end
	end
	conn(Rig.changed:Connect(updateTarget))
	conn(Store.changed:Connect(function()
		for card in liveCards do
			card.update()
		end
	end))
	-- emote cards show play / pause
	conn(Anim.changed:Connect(function()
		for card in liveCards do
			card.update()
		end
	end))

	updateTarget()
	goHome()

	return {
		root = root,
		navigate = navigate,
		goHome = goHome,
		openItem = openItem,
		openFilters = openFilters,
		openMenu = ctx.openMenu,
		search = function(text)
			searchBox.Text = text
			runSearch()
		end,
		destroy = function()
			for _, c in connections do
				c:Disconnect()
			end
			root:Destroy()
		end,
	}
end

return Shop
