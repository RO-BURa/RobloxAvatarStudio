-- "Panel": bar floating over the viewport (CoreGui) with the current rig and
-- grouped quick actions. Toggled from the toolbar; position and collapsed
-- state are saved in plugin settings.
--
--   ⠿ │ rig │ [마켓 편집 내아바타] [애니 ⏸] [레이어 조정] [이동 회전 크기]* [↶ ↷] │ ‹ ✕
--   * only while the accessory adjust card is open
local ChangeHistoryService = game:GetService("ChangeHistoryService")

local UI = require(script.Parent.UI)
local Theme = require(script.Parent.Theme)
local Anim = require(script.Parent.Anim)
local Catalog = require(script.Parent.Catalog)
local Util = require(script.Parent.Util)
local Lang = require(script.Parent.Lang)

local QuickBar = {}

function QuickBar.mount(host, ctx)
	local Rig, Store = ctx.Rig, ctx.Store
	local screen = host.overlayGui()
	local saved = Store.window("quickbar")
	local connections = {}

	local bar = UI.sheet(screen, {
		Name = "Panel",
		Size = UDim2.fromOffset(0, 46),
		AutomaticSize = Enum.AutomaticSize.X,
		AnchorPoint = if saved.x then Vector2.zero else Vector2.new(0.5, 1),
		Position = if saved.x then UDim2.fromOffset(saved.x, saved.y) else UDim2.new(0.5, 0, 1, -14),
	}, 12)
	UI.padding(bar, 6, 6, 6, 6)
	UI.list(bar, 6, true, Enum.VerticalAlignment.Center)
	UI.keepOnScreen(bar, screen)

	-- drag handle
	local grip = UI.new("TextButton", { Text = "", BackgroundTransparency = 1, Size = UDim2.fromOffset(16, 34), LayoutOrder = 0, Parent = bar })
	UI.icon(grip, { name = "six-dots-two-column-grid", size = 14, color = "text3", position = UDim2.new(0, 1, 0.5, -7) })
	grip.InputBegan:Connect(function(input)
		if input.UserInputType ~= Enum.UserInputType.MouseButton1 then
			return
		end
		local start, startAbs = Vector2.new(input.Position.X, input.Position.Y), bar.AbsolutePosition
		UI.capture(screen, function(pos)
			local v = screen.AbsoluteSize
			local x = math.clamp(startAbs.X + (pos.X - start.X), 0, v.X - bar.AbsoluteSize.X)
			local y = math.clamp(startAbs.Y + (pos.Y - start.Y), 0, v.Y - bar.AbsoluteSize.Y)
			bar.AnchorPoint = Vector2.zero
			bar.Position = UDim2.fromOffset(x, y)
		end, function()
			saved.x, saved.y = bar.Position.X.Offset, bar.Position.Y.Offset
			Store.save()
		end, grip)
	end)

	-- everything that hides when collapsed lives in `full`
	local full = UI.frame(bar, { Size = UDim2.fromOffset(0, 34), AutomaticSize = Enum.AutomaticSize.X, LayoutOrder = 1 })
	UI.list(full, 6, true, Enum.VerticalAlignment.Center)

	local target = UI.frame(full, { Size = UDim2.fromOffset(0, 34), AutomaticSize = Enum.AutomaticSize.X, LayoutOrder = 1 })
	UI.list(target, 6, true, Enum.VerticalAlignment.Center)
	UI.padding(target, 4, 6, 0, 0)
	UI.icon(target, { name = "person-standing", size = 16, color = "text2", order = 1 })
	local targetLabel = UI.label(target, { text = "", textSize = 13, rich = true, autoX = true, size = UDim2.new(0, 0, 1, 0), order = 2 })

	-- a grey rounded segment holding related buttons
	local function group(order: number)
		local g = UI.box(full, "surface", { Size = UDim2.fromOffset(0, 34), AutomaticSize = Enum.AutomaticSize.X, LayoutOrder = order }, 9)
		UI.padding(g, 2, 2, 2, 2)
		UI.list(g, 0, true, Enum.VerticalAlignment.Center)
		return g
	end
	local function act(parent, order, icon, tip, fn)
		return UI.iconButton(parent, { icon = icon, order = order, tooltip = tip, onClick = fn })
	end

	local nav = group(2)
	act(nav, 1, "shopping-basket", "마켓플레이스", function()
		ctx.selectTab("market")
	end)
	act(nav, 2, "person-standing-gear", "아바타 편집", function()
		ctx.selectTab("edit")
	end)
	act(nav, 3, "square-person", "내 아바타", function()
		ctx.selectTab("avatars")
	end)

	local animGroup = group(3)
	local animButton = act(animGroup, 1, "person-running", "애니메이션 창", function()
		ctx.widgets.anim.toggle()
	end)
	local pause = act(animGroup, 2, "pause-small", "애니메이션 일시정지 / 계속", Anim.togglePause)

	local tools = group(4)
	local layerButton = act(tools, 1, "three-stacked-squares-tilted", "레이어 의상 순서", function()
		ctx.layerCard.toggle()
	end)
	local accButton = act(tools, 2, "two-sliders-vertical", "액세서리 미세 조정", function()
		ctx.accCard.toggle()
	end)

	-- what the rig is wearing would cost + a list of catalog links to buy it
	local priceButton
	local function showPrice()
		local pop = UI.popover(screen, priceButton.inst, { width = 300 })
		local desc = Rig.currentDescription()
		if not Rig.target or not desc then
			UI.label(pop.panel, { text = "리그를 선택하세요", textSize = 13, color = "text2", order = 1 })
			return
		end
		UI.label(pop.panel, { text = "착용 아이템 가격", weight = "Bold", textSize = 14, order = 1 })
		local loading = UI.label(pop.panel, { text = "가격 불러오는 중...", textSize = 12, color = "text3", order = 2 })
		task.spawn(function()
			local worn = Rig.wearing(desc, Rig.target)
			local ids = {}
			for _, w in worn do
				table.insert(ids, w.id)
			end
			local details, failed = Catalog.assetDetails(ids)
			if not pop.panel.Parent then
				return
			end
			loading.Visible = false
			local rows = {}
			local total, forSale, skipped, unknown = 0, 0, 0, 0
			for _, w in worn do
				local d = details[w.id]
				local item = d or { Id = w.id, Name = "#" .. w.id, AssetType = w.assetType, Unknown = true }
				item.AssetType = item.AssetType or w.assetType
				if item.Unknown then
					unknown += 1
				elseif not item.OffSale then
					total += item.Price or 0
					forSale += 1
				else
					skipped += 1
				end
				table.insert(rows, item)
			end
			-- off-sale parts (body parts are sold only in bundles): find bundles that
			-- contain them; pick on-sale bundles covering the most of them first
			local bundleRows = {}
			local offIds = {}
			for _, item in rows do
				if item.OffSale and not item.Unknown then
					table.insert(offIds, item.Id)
				end
			end
			if #offIds > 0 then
				loading.Visible = true
				loading.Text = "번들 찾는 중..."
				local candidates = Catalog.bundlesForAssets(offIds)
				if not pop.panel.Parent then
					return
				end
				loading.Visible = false
				local uncovered = {}
				for _, id in offIds do
					uncovered[id] = true
				end
				while true do
					local best, bestCount = nil, 0
					for _, b in candidates do
						if not b.OffSale then
							local n = 0
							for _, aid in b.assetIds do
								if uncovered[aid] then
									n += 1
								end
							end
							if n > bestCount or (n == bestCount and n > 0 and best and (b.Price or 0) < (best.Price or 0)) then
								best, bestCount = b, n
							end
						end
					end
					if not best then
						break
					end
					best.covers = bestCount
					table.insert(bundleRows, best)
					candidates[best.Id] = nil
					for _, aid in best.assetIds do
						uncovered[aid] = nil
					end
				end
				for _, item in rows do
					if item.OffSale and not item.Unknown and not uncovered[item.Id] then
						item.InBundle = true
						skipped -= 1
					end
				end
				for _, b in bundleRows do
					total += b.Price or 0
				end
			end
			table.sort(rows, function(a, b)
				return (if a.OffSale or a.Unknown then -1 else a.Price or 0) > (if b.OffSale or b.Unknown then -1 else b.Price or 0)
			end)
			-- total
			local sumRow = UI.frame(pop.panel, { Size = UDim2.new(1, 0, 0, 26), LayoutOrder = 2 })
			UI.list(sumRow, 4, true, Enum.VerticalAlignment.Center)
			UI.icon(sumRow, { name = "robux", size = 18, order = 1 })
			UI.label(sumRow, { text = Util.formatNumber(total), weight = "Bold", textSize = 18, autoX = true, size = UDim2.new(0, 0, 1, 0), order = 2 })
			UI.label(pop.panel, {
				text = if #bundleRows > 0 then ("판매 중 %d개 + 번들 %d개 합계"):format(forSale, #bundleRows) else ("판매 중 %d개 합계"):format(forSale),
				textSize = 11,
				color = "text3",
				wrap = true,
				autoY = true,
				order = 3,
			})
			if skipped > 0 then
				UI.label(pop.panel, { text = ("살 수 없는 %d개 제외 (판매 중지, 파는 번들 없음)"):format(skipped), textSize = 11, color = "text3", wrap = true, autoY = true, order = 3 })
			end
			if unknown > 0 then
				UI.label(pop.panel, {
					text = ("%d개는 가격을 못 불러옴 (요청 제한일 수 있음 — 잠시 후 다시)"):format(unknown),
					textSize = 11,
					color = "warn",
					wrap = true,
					autoY = true,
					order = 3,
				})
			end
			-- item list
			local list = UI.scroll(pop.panel, { Size = UDim2.new(1, 0, 0, math.min(#rows + #bundleRows, 6) * 40), LayoutOrder = 4 })
			UI.list(list, 4)
			-- bundles first (what you'd actually buy for the parts)
			for i, b in bundleRows do
				local row = UI.frame(list, { Size = UDim2.new(1, -6, 0, 36), LayoutOrder = -100 + i })
				local th = UI.box(row, "thumb", { Size = UDim2.fromOffset(36, 36) }, 6)
				UI.new("ImageLabel", { BackgroundTransparency = 1, Image = Catalog.thumb(b, 150), Size = UDim2.fromScale(1, 1), Parent = th })
				UI.label(row, { text = b.Name, textSize = 12, weight = "Medium", position = UDim2.fromOffset(44, 2), size = UDim2.new(1, -110, 0, 16) })
				UI.label(row, { text = ("번들 · 입은 파츠 %d개 포함"):format(b.covers or 0), textSize = 11, color = "text3", position = UDim2.fromOffset(44, 19), size = UDim2.new(1, -110, 0, 14) })
				UI.label(row, {
					text = Catalog.priceText(b),
					textSize = 12,
					color = "text",
					position = UDim2.new(1, 0, 0, 0),
					anchor = Vector2.new(1, 0),
					size = UDim2.new(0, 64, 1, 0),
					align = Enum.TextXAlignment.Right,
				})
			end
			for i, item in rows do
				local row = UI.frame(list, { Size = UDim2.new(1, -6, 0, 36), LayoutOrder = i })
				local th = UI.box(row, "thumb", { Size = UDim2.fromOffset(36, 36) }, 6)
				UI.new("ImageLabel", { BackgroundTransparency = 1, Image = Catalog.thumb(item, 150), Size = UDim2.fromScale(1, 1), Parent = th })
				UI.label(row, { text = item.Name, textSize = 12, weight = "Medium", position = UDim2.fromOffset(44, 2), size = UDim2.new(1, -110, 0, 16) })
				UI.label(row, { text = Rig.TYPE_LABEL[item.AssetType] or tostring(item.AssetType), textSize = 11, color = "text3", position = UDim2.fromOffset(44, 19), size = UDim2.new(1, -110, 0, 14) })
				UI.label(row, {
					text = if item.Unknown then "?" elseif item.InBundle then "번들로" else Catalog.priceText(item),
					textSize = 12,
					color = if item.OffSale or item.Unknown then "text3" else "text",
					position = UDim2.new(1, 0, 0, 0),
					anchor = Vector2.new(1, 0),
					size = UDim2.new(0, 64, 1, 0),
					align = Enum.TextXAlignment.Right,
				})
			end
			-- Studio can't open a browser or the clipboard from a plugin: put the links in a script
			UI.button(pop.panel, {
				text = "구매 링크 목록 열기 (스크립트)",
				icon = "link",
				kind = "secondary",
				size = UDim2.new(1, 0, 0, 30),
				textSize = 12,
				order = 5,
				onClick = function()
					pop.close()
					-- written into a script (not UI), so translate here; one section per kind
					local function price(item)
						return Lang.t(Catalog.priceText(item))
					end
					local lines = {
						Lang.t("--[[ 착용 아이템 구매 링크. 링크가 있는 줄을 골라 복사해서 브라우저에 붙여넣기. 탭을 닫으면 지워집니다. ]]"),
						"--[==[",
						("R$ %d"):format(total),
					}
					local function section(title: string, entries)
						if #entries == 0 then
							return
						end
						table.insert(lines, "")
						table.insert(lines, Lang.t(title))
						for _, e in entries do
							table.insert(lines, e)
						end
					end
					local bundles, buy, offSale, bundleOnly, unknownItems = {}, {}, {}, {}, {}
					for _, b in bundleRows do
						table.insert(bundles, ("https://www.roblox.com/bundles/%d   %s  (%s)"):format(b.Id, Util.commentSafe(b.Name), price(b)))
					end
					for _, item in rows do
						local url = ("https://www.roblox.com/catalog/%d   %s"):format(item.Id, Util.commentSafe(item.Name))
						if item.Unknown then
							table.insert(unknownItems, url)
						elseif not item.OffSale then
							table.insert(buy, ("%s  (%s)"):format(url, price(item)))
						elseif not item.InBundle then
							-- body parts etc. are "bundle only"; the rest is just off sale
							table.insert(if Catalog.priceText(item) == "번들 전용" then bundleOnly else offSale, url)
						end
					end
					section("-- 번들", bundles)
					section("-- 판매 중", buy)
					section("-- 번들 전용 (판매 중인 번들 없음)", bundleOnly)
					section("-- 판매 중지", offSale)
					section("-- 가격 확인 실패 (잠시 후 다시)", unknownItems)
					table.insert(lines, "]==]")
					ctx.openTempScript("AvatarStudio_BuyLinks", table.concat(lines, "\n") .. "\n")
				end,
			})
			UI.label(pop.panel, { text = "이미 가진 아이템인지는 확인할 수 없어서 전부 포함됨", textSize = 10, color = "text3", wrap = true, autoY = true, order = 6 })
		end)
	end
	priceButton = act(tools, 3, "robux", "착용 아이템 가격 · 구매 링크", showPrice)
	ctx.showOutfitPrice = showPrice

	-- Studio's own Move / Rotate / Scale on the selected accessory
	local gizmo = group(5)
	local gizmoButtons = {}
	for i, m in {
		{ "move", "arrows-small-directional", "이동 (Studio 이동 도구)" },
		{ "rotate", "arrow-rotate-right", "회전 (Studio 회전 도구)" },
		{ "scale", "square-dual-arrows-to-corner", "크기 (Studio 크기 도구)" },
	} do
		gizmoButtons[m[1]] = act(gizmo, i, m[2], m[3], function()
			if ctx.accTool then
				ctx.accTool.setMode(m[1])
			end
		end)
	end

	local history = group(6)
	-- not while a look is still being applied: that step isn't recorded yet,
	-- so undo would hit the one before it and the apply would land on top
	act(history, 1, "arrow-spin-counter-clockwise", "되돌리기 (Ctrl+Z)", function()
		if not Rig.busy then
			pcall(ChangeHistoryService.Undo, ChangeHistoryService)
		end
	end)
	act(history, 2, "arrow-spin-clockwise", "다시 실행 (Ctrl+Y)", function()
		if not Rig.busy then
			pcall(ChangeHistoryService.Redo, ChangeHistoryService)
		end
	end)

	local collapse
	collapse = act(bar, 20, "chevron-small-left", "접기 / 펼치기", function()
		Store.setPref("quickBarCollapsed", not Store.pref("quickBarCollapsed"))
		QuickBar._applyCollapsed()
	end)
	local close = act(bar, 21, "x", "패널 닫기 (툴바의 패널 버튼으로 다시 열기)", function()
		ctx.setQuickBar(false)
	end)

	function QuickBar._applyCollapsed()
		local c = Store.pref("quickBarCollapsed")
		full.Visible = not c
		close.inst.Visible = not c
		collapse.setIcon(if c then "chevron-small-right" else "chevron-small-left")
	end

	local function update()
		local m = Rig.target
		if m then
			local extra = #Rig.allTargets() - 1
			targetLabel.Text = ("<b>%s</b>  <font transparency=\"0.35\">%s%s</font>"):format(m.Name:gsub("[<>&]", ""), Rig.rigType(), if extra > 0 then ("  +%d"):format(extra) else "")
		else
			targetLabel.Text = "<font transparency=\"0.3\">리그 없음</font>"
		end
	end
	local function updateState()
		pause.inst.Visible = Anim.state.playing
		pause.setIcon(if Anim.state.paused then "play-small" else "pause-small")
		animButton.setSelected(ctx.widgets.anim.isOpen())
		layerButton.setSelected(ctx.layerCard.isOpen())
		accButton.setSelected(ctx.accCard.isOpen())
		gizmo.Visible = ctx.accCard.isOpen()
		local mode = ctx.accTool and ctx.accTool.mode
		for id, b in gizmoButtons do
			b.setSelected(mode == id)
		end
	end
	-- prefetch prices (and bundles for off-sale parts) of what the rig wears, a
	-- moment after it changes, so the price panel opens without waiting.
	-- Everything is cached for the session, so only new items cost a request.
	local warmToken = 0
	local function warmPrices()
		warmToken += 1
		local my = warmToken
		task.delay(1.5, function()
			if my ~= warmToken or not Rig.target or Rig.busy then
				return
			end
			local ids = {}
			for _, w in Rig.wearing(Rig.currentDescription(), Rig.target) do
				table.insert(ids, w.id)
			end
			if #ids == 0 then
				return
			end
			local details = Catalog.assetDetails(ids)
			if my ~= warmToken then
				return
			end
			local off = {}
			for _, id in ids do
				local d = details[id]
				if d and d.OffSale then
					table.insert(off, id)
				end
			end
			if #off > 0 then
				Catalog.bundlesForAssets(off)
			end
		end)
	end
	table.insert(connections, Rig.changed:Connect(update))
	table.insert(connections, Rig.changed:Connect(warmPrices))
	table.insert(connections, Anim.changed:Connect(updateState))
	table.insert(connections, ctx.widgets.anim.onOpenChanged(updateState))
	ctx.layerCard.onOpen(updateState)
	ctx.layerCard.onClose(updateState)
	ctx.accCard.onOpen(updateState)
	ctx.accCard.onClose(updateState)
	if ctx.accTool then
		table.insert(connections, ctx.accTool.changed:Connect(updateState))
	end
	Theme.hook(bar, updateState)
	update()
	QuickBar._applyCollapsed()
	bar.Visible = Store.pref("quickBar")

	return {
		bar = bar,
		setVisible = function(v)
			bar.Visible = v
		end,
		destroy = function()
			for _, c in connections do
				c:Disconnect()
			end
			bar:Destroy()
		end,
	}
end

return QuickBar
