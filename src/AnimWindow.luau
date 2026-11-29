-- Animation window: browse emotes / animation packs and play them on the
-- target rig in edit mode (loop, speed, favorites). Opened from the quick bar.
local UI = require(script.Parent.UI)
local Theme = require(script.Parent.Theme)
local Catalog = require(script.Parent.Catalog)
local Anim = require(script.Parent.Anim)

local CELL = 84

local AnimWindow = {}

function AnimWindow.mount(gui: GuiObject, ctx)
	local Rig, Store = ctx.Rig, ctx.Store
	local connections = {}
	local liveCards = {} -- paint functions of visible cards
	local started = false
	local root = UI.box(gui, "bg", { Name = "AnimRoot", ClipsDescendants = true })

	-- header ---------------------------------------------------------------
	local header = UI.frame(root, { Size = UDim2.new(1, 0, 0, 44) })
	UI.padding(header, 12, 8, 6, 6)
	UI.label(header, { text = "애니메이션", weight = "Bold", textSize = 16, size = UDim2.new(0, 110, 1, 0) })
	local targetLabel = UI.label(header, { text = "", textSize = 12, color = "text2", rich = true, align = Enum.TextXAlignment.Right, size = UDim2.new(1, -184, 1, 0), position = UDim2.fromOffset(110, 0) })
	local status -- forward (footer)
	local moreButton
	moreButton = UI.iconButton(header, {
		icon = "three-dots-horizontal",
		position = UDim2.new(1, 0, 0.5, 0),
		anchor = Vector2.new(1, 0.5),
		tooltip = "더 보기",
		onClick = function()
			local pop = UI.popover(root, moreButton.inst, { width = 250 })
			local function entry(order, icon, text, fn)
				UI.button(pop.panel, { text = text, icon = icon, kind = "ghost", align = Enum.HorizontalAlignment.Left, size = UDim2.new(1, 0, 0, 32), order = order, textSize = 13, onClick = function()
					pop.close()
					fn()
				end })
			end
			entry(1, "pin", "포즈 고정 (지금 자세를 리그에 저장)", function()
				if not Rig.target then
					return
				end
				local ok, err = Anim.bakePose(Rig.target)
				status.set(if ok then "포즈를 고정했음 (Ctrl+Z로 되돌리기)" else tostring(err), if ok then "ok" else "warn", 5)
			end)
			entry(2, "arrow-spin-counter-clockwise", "남은 포즈 초기화", function()
				if Rig.target then
					Anim.resetRig(Rig.target)
					status.set("기본 자세로 되돌렸음", "ok", 3)
				end
			end)
		end,
	})
	local winButton = UI.iconButton(header, {
		icon = "picture-in-picture",
		position = UDim2.new(1, -34, 0.5, 0),
		anchor = Vector2.new(1, 0.5),
		tooltip = "뷰포트에 띄우기 / 도킹",
		onClick = function()
			local w = ctx.widgets.anim
			w.setMode(if w.getMode() == "dock" then "overlay" else "dock")
		end,
	})

	-- player ---------------------------------------------------------------
	local player = UI.box(root, "surface", { Size = UDim2.new(1, -24, 0, 104), Position = UDim2.fromOffset(12, 48) }, 10)
	UI.padding(player, 12, 10, 8, 8)
	local nowIcon = UI.icon(player, { name = "person-jumping", size = 18, color = "text2", position = UDim2.fromOffset(0, 2) })
	local nowLabel = UI.label(player, { text = "", weight = "SemiBold", textSize = 14, size = UDim2.new(1, -80, 0, 22), position = UDim2.fromOffset(26, 0) })
	local pauseButton = UI.iconButton(player, {
		icon = "pause-small",
		kind = "secondary",
		size = 30,
		position = UDim2.new(1, -36, 0, -2),
		anchor = Vector2.new(1, 0),
		tooltip = "일시정지 / 계속",
		onClick = Anim.togglePause,
	})
	local stopButton = UI.iconButton(player, {
		icon = "x",
		kind = "secondary",
		size = 30,
		position = UDim2.new(1, 0, 0, -2),
		anchor = Vector2.new(1, 0),
		tooltip = "정지하고 기본 자세로",
		onClick = Anim.stop,
	})
	local controls = UI.frame(player, { Size = UDim2.new(1, 0, 0, 28), Position = UDim2.new(0, 0, 1, -28) })
	UI.list(controls, 6, true, Enum.VerticalAlignment.Center)
	local loopButton = UI.button(controls, {
		text = "반복",
		icon = "two-arrows-loop-clockwise",
		kind = "chip",
		autoX = true,
		size = UDim2.new(0, 0, 1, 0),
		textSize = 12,
		order = 1,
		onClick = function()
			Anim.setLoop(not Anim.state.loop)
		end,
	})
	-- speed: one button, opens a small popover with a slider + typed value
	local speedButton
	speedButton = UI.button(controls, {
		text = "1x",
		iconRight = "chevron-small-down",
		kind = "chip",
		autoX = true,
		size = UDim2.new(0, 0, 1, 0),
		textSize = 12,
		order = 2,
		tooltip = "재생 속도",
		onClick = function()
			local pop = UI.popover(root, speedButton.inst, { width = 240 })
			UI.slider(pop.panel, root, {
				label = "재생 속도",
				min = 0.1,
				max = 3,
				step = 0.05,
				value = Anim.state.speed,
				order = 1,
				format = function(v)
					return string.format("%.2fx", v)
				end,
				onChange = Anim.setSpeed,
				onCommit = Anim.setSpeed,
			})
			local presets = UI.frame(pop.panel, { Size = UDim2.new(1, 0, 0, 26), LayoutOrder = 2 })
			UI.list(presets, 4, true)
			for i, sp in { 0.25, 0.5, 1, 1.5, 2 } do
				UI.button(presets, { text = tostring(sp) .. "x", kind = "chip", autoX = true, size = UDim2.new(0, 0, 1, 0), textSize = 11, order = i, onClick = function()
					Anim.setSpeed(sp)
					pop.close()
				end })
			end
		end,
	})

	-- timeline: progress + drag to scrub
	local timeRow = UI.frame(player, { Size = UDim2.new(1, 0, 0, 20), Position = UDim2.fromOffset(0, 32) })
	local timeLabel = UI.label(timeRow, { text = "0.0 / 0.0s", textSize = 11, color = "text2", align = Enum.TextXAlignment.Right, size = UDim2.new(0, 80, 1, 0), position = UDim2.new(1, -80, 0, 0) })
	local barHit = UI.new("TextButton", { Text = "", BackgroundTransparency = 1, AutoButtonColor = false, Size = UDim2.new(1, -90, 1, 0), Parent = timeRow })
	local barTrack = UI.box(barHit, "border", { Size = UDim2.new(1, -8, 0, 4), Position = UDim2.new(0, 4, 0.5, -2) }, 2)
	local barFill = UI.box(barTrack, "accent", { Size = UDim2.fromScale(0, 1) }, 2)
	local barKnob = UI.box(barTrack, "accent", { Size = UDim2.fromOffset(12, 12), AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0, 0.5) }, 6)
	local scrubbing = false
	local function renderTime()
		local t, len = Anim.timeInfo()
		local a = if len > 0 then math.clamp(t / len, 0, 1) else 0
		barFill.Size = UDim2.fromScale(a, 1)
		barKnob.Position = UDim2.fromScale(a, 0.5)
		barKnob.Visible = len > 0
		timeLabel.Text = string.format("%.1f / %.1fs", t, len)
	end
	local function seekToX(x)
		local _, len = Anim.timeInfo()
		local a = math.clamp((x - barTrack.AbsolutePosition.X) / math.max(barTrack.AbsoluteSize.X, 1), 0, 1)
		Anim.seek(a * len)
		renderTime()
	end
	barHit.InputBegan:Connect(function(input)
		if input.UserInputType ~= Enum.UserInputType.MouseButton1 or not Anim.state.playing then
			return
		end
		local wasPaused = Anim.state.paused
		Anim.pause()
		scrubbing = true
		seekToX(input.Position.X)
		UI.capture(root, function(pos)
			seekToX(pos.X)
		end, function()
			scrubbing = false
			if not wasPaused then
				Anim.resume()
			end
		end, barHit)
	end)
	table.insert(connections, game:GetService("RunService").Heartbeat:Connect(function()
		if Anim.state.playing and not scrubbing then
			renderTime()
		end
	end))

	local function renderPlayer()
		local s = Anim.state
		nowLabel.Text = if s.playing then (s.name or "재생 중") .. (if s.paused then "  (일시정지)" else "") else "재생 중인 애니메이션 없음"
		nowIcon.TextColor3 = Theme.c(if s.playing and not s.paused then "accent" elseif s.playing then "warn" else "text3")
		stopButton.setEnabled(s.playing)
		pauseButton.setEnabled(s.playing)
		pauseButton.setIcon(if s.paused then "play-small" else "pause-small")
		loopButton.setSelected(s.loop)
		speedButton.setText((string.format("%.2f", s.speed):gsub("0+$", ""):gsub("%.$", "")) .. "x")
		renderTime()
	end
	table.insert(connections, Anim.changed:Connect(function()
		renderPlayer()
		for paint in liveCards do
			paint()
		end
	end))
	renderPlayer()

	-- tabs + body ----------------------------------------------------------
	local TAB_Y = 48 + 104 + 8
	local currentTab = "emotes"
	local body = UI.frame(root, { Size = UDim2.new(1, 0, 1, -(TAB_Y + 34 + 26)), Position = UDim2.fromOffset(0, TAB_Y + 34), ClipsDescendants = true })
	local footer = UI.box(root, "titlebar", { Size = UDim2.new(1, 0, 0, 26), Position = UDim2.new(0, 0, 1, -26) })
	UI.padding(footer, 12, 12, 0, 0)
	status = UI.status(footer, { Size = UDim2.fromScale(1, 1) })

	local render -- forward
	UI.tabs(root, {
		items = { { "emotes", "감정표현" }, { "packs", "애니메이션 팩" }, { "favorites", "즐겨찾기" } },
		value = currentTab,
		size = UDim2.new(1, -24, 0, 34),
		position = UDim2.fromOffset(12, TAB_Y),
		onChange = function(id)
			currentTab = id
			render()
		end,
	})

	local function needRig(): boolean
		if not Rig.target then
			status.set("뷰포트에서 리그를 선택하세요", "warn", 4)
			return false
		end
		if Rig.rigType() == "R6" then
			status.set("R6 리그는 감정표현/애니메이션 팩을 재생할 수 없음 — 위의 'R15로 변환'을 누르세요", "warn", 6)
			return false
		end
		return true
	end

	local function play(fn, name)
		if not needRig() then
			return
		end
		status.set("불러오는 중... " .. name)
		task.spawn(function()
			local ok, err = fn()
			if ok then
				status.set((if Anim.state.paused then "일시정지 · " else "재생 중 · ") .. name, "ok", 3)
			else
				status.set(tostring(err), "error", 8)
				if Rig.target and Rig.rigType() == "R6" then
					render()
				end
			end
		end)
	end

	local function makeGrid(parent, order)
		local grid = UI.frame(parent, { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = order })
		local layout = UI.new("UIGridLayout", { CellPadding = UDim2.fromOffset(8, 10), CellSize = UDim2.fromOffset(CELL, CELL + 34), SortOrder = Enum.SortOrder.LayoutOrder, Parent = grid })
		local function fit()
			local w = grid.AbsoluteSize.X
			if w <= 0 then
				return
			end
			local cols = math.max(2, math.floor((w + 8) / (CELL + 8)))
			local cw = math.floor((w - (cols - 1) * 8) / cols)
			layout.CellSize = UDim2.fromOffset(cw, cw + 34)
		end
		table.insert(connections, grid:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit))
		task.defer(fit)
		return grid
	end

	local function card(parent, item, order, onClick, favorite: boolean, key: string?)
		local hovered = false
		local cell = UI.frame(parent, { LayoutOrder = order })
		local thumb = UI.new("TextButton", { Text = "", AutoButtonColor = false, BorderSizePixel = 0, Size = UDim2.fromScale(1, 1), Parent = cell })
		UI.new("UIAspectRatioConstraint", { AspectRatio = 1, DominantAxis = Enum.DominantAxis.Width, Parent = thumb })
		UI.corner(thumb, 8)
		local ring = UI.new("UIStroke", { ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Thickness = 2, Transparency = 1, Parent = thumb })
		local badge = UI.box(thumb, "accent", { Size = UDim2.fromOffset(22, 22), Position = UDim2.fromOffset(4, 4), Visible = false, ZIndex = 3 }, 11)
		local badgeIcon = UI.icon(badge, { name = "play-small", size = 16, color = "onAccent", position = UDim2.fromOffset(3, 3) })
		badgeIcon.ZIndex = 4
		UI.new("ImageLabel", { BackgroundTransparency = 1, Image = Catalog.thumb(item, 150), Size = UDim2.new(1, -8, 1, -8), Position = UDim2.fromOffset(4, 4), Parent = thumb })
		local fav, favIcon
		if favorite then
			fav = UI.new("TextButton", { Text = "", AutoButtonColor = false, Size = UDim2.fromOffset(24, 24), AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -3, 0, 3), BorderSizePixel = 0, Parent = thumb })
			UI.corner(fav, 12)
			Theme.bind(fav, "BackgroundColor3", "bg")
			favIcon = UI.icon(fav, { name = "bookmark", size = 15, position = UDim2.fromOffset(4, 4) })
		end
		local name = UI.new("TextLabel", {
			BackgroundTransparency = 1,
			Text = item.Name,
			FontFace = UI.font("Medium"),
			TextSize = 12,
			TextWrapped = true,
			TextTruncate = Enum.TextTruncate.AtEnd,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
			Size = UDim2.new(1, 0, 0, 30),
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.new(0, 0, 1, 0),
			Parent = cell,
		})
		local function paint()
			local playing = key ~= nil and Anim.isPlayingKey(key)
			ring.Color = Theme.c(if Anim.state.paused then "warn" else "accent")
			ring.Transparency = if playing then 0 else 1
			badge.Visible = playing
			badge.BackgroundColor3 = Theme.c(if Anim.state.paused then "warn" else "accent")
			UI.setIcon(badgeIcon, if Anim.state.paused then "pause-small" else "play-small")
			thumb.BackgroundColor3 = Theme.c(if hovered then "surfaceHover" else "thumb")
			name.TextColor3 = Theme.c("text")
			if fav then
				local on = Store.isEmoteFavorite(item.Id, item.ItemType)
				UI.setIcon(favIcon, "bookmark", on)
				favIcon.TextColor3 = Theme.c(if on then "accent" else "text")
				fav.Visible = on or hovered
			end
		end
		Theme.hook(thumb, paint)
		liveCards[paint] = true
		cell.Destroying:Connect(function()
			liveCards[paint] = nil
		end)
		thumb.MouseEnter:Connect(function()
			hovered = true
			paint()
		end)
		thumb.MouseLeave:Connect(function()
			hovered = false
			paint()
		end)
		thumb.Activated:Connect(onClick)
		if fav then
			fav.Activated:Connect(function()
				Store.toggleEmoteFavorite(item)
				paint()
				if currentTab == "favorites" then
					render()
				end
			end)
		end
		UI.tooltip(thumb, item.Name)
		return cell
	end

	local token = 0
	local view = nil
	local selectedPack = nil

	local function emoteGrid(scroll, items, startOrder)
		local grid = makeGrid(scroll, startOrder)
		for i, item in items do
			card(grid, item, i, function()
				play(function()
					return Anim.playEmote(Rig.target, item)
				end, item.Name)
			end, true, Anim.emoteKey(item))
		end
		return grid
	end

	function render()
		token += 1
		local my = token
		if view then
			view:Destroy()
		end
		view = UI.scroll(body)
		UI.padding(view, 12, 12, 10, 16)
		UI.list(view, 10)
		local scroll = view

		if Rig.target and Rig.rigType() == "R6" then
			local warnBox = UI.box(scroll, "surface", { Size = UDim2.new(1, 0, 0, 44), LayoutOrder = -1 }, 8)
			UI.padding(warnBox, 12, 8, 0, 0)
			UI.label(warnBox, { text = "R6 리그 — 감정표현과 애니메이션 팩은 R15 전용", textSize = 12, color = "warn", wrap = true, size = UDim2.new(1, -110, 1, 0) })
			UI.button(warnBox, {
				text = "R15로 변환",
				kind = "primary",
				autoX = true,
				size = UDim2.new(0, 0, 0, 30),
				position = UDim2.new(1, 0, 0.5, 0),
				anchor = Vector2.new(1, 0.5),
				textSize = 12,
				onClick = function()
					task.spawn(function()
						local ok, err = Rig.convert("R15")
						status.set(if ok then "R15로 변환했음" else tostring(err), if ok then "ok" else "error", 4)
						render()
					end)
				end,
			})
		end

		if currentTab == "favorites" then
			local favs = Store.data.emoteFavorites
			if #favs == 0 then
				UI.label(scroll, { text = "즐겨찾기한 감정표현이 없음 — 썸네일 위 북마크를 누르세요", textSize = 13, color = "text3", wrap = true, autoY = true })
				return
			end
			emoteGrid(scroll, favs, 1)
			return
		end

		local searchBox = UI.input(scroll, { placeholder = if currentTab == "emotes" then "감정표현 검색 (Enter)" else "애니메이션 팩 검색 (Enter)", icon = "magnifying-glass", order = 0, size = UDim2.new(1, 0, 0, 32) })

		local packHolder = UI.frame(scroll, { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 1 })
		UI.list(packHolder, 0)
		local packToken = 0
		local function showPack()
			packToken += 1
			local myP = packToken
			UI.clear(packHolder)
			if not (currentTab == "packs" and selectedPack) then
				return
			end
			local packBox = UI.box(packHolder, "surface", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 1 }, 8)
			UI.padding(packBox, 10)
			UI.list(packBox, 8)
			UI.label(packBox, { text = selectedPack.Name, weight = "Bold", textSize = 14, order = 0 })
			local slots = UI.frame(packBox, { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 1 })
			UI.list(slots, 6, true).Wraps = true
			UI.label(slots, { text = "불러오는 중...", textSize = 12, color = "text3", autoX = true, size = UDim2.new(0, 0, 0, 28) })
			UI.button(packBox, {
				text = "리그에 이 팩 입히기",
				icon = "shirt",
				kind = "secondary",
				size = UDim2.new(1, 0, 0, 30),
				order = 2,
				textSize = 13,
				onClick = function()
					if needRig() then
						task.spawn(function()
							local ok, res = Rig.toggleItem(selectedPack)
							status.set(if ok then (if res then "팩을 입혔음" else "팩을 벗겼음") else tostring(res), if ok then "ok" else "error", 3)
						end)
					end
				end,
			})
			local pack = selectedPack
			task.spawn(function()
				local ok, anims = pcall(Anim.packAnimations, pack.Id)
				if my ~= token or myP ~= packToken then
					return
				end
				UI.clear(slots)
				if not ok then
					UI.label(slots, { text = "팩을 불러오지 못함", textSize = 12, color = "error", autoX = true, size = UDim2.new(0, 0, 0, 28) })
					return
				end
				for i, slot in Anim.PACK_SLOTS do
					local a = anims[slot[1]]
					if a then
						UI.button(slots, {
							text = slot[2],
							icon = "play-small",
							kind = "chip",
							autoX = true,
							size = UDim2.new(0, 0, 0, 28),
							textSize = 12,
							order = i,
							onClick = function()
								local key = "pack:" .. pack.Id .. ":" .. slot[1]
								if Anim.isPlayingKey(key) then
									Anim.togglePause()
									return
								end
								play(function()
									return Anim.play(Rig.target, a, pack.Name .. " · " .. slot[2], key)
								end, slot[2])
							end,
						})
					end
				end
			end)
		end
		showPack()

		local countLabel = UI.label(scroll, { text = "불러오는 중...", textSize = 12, color = "text2", order = 2 })
		local grid = makeGrid(scroll, 3)
		local count = 0
		local function add(items)
			for _, item in items do
				count += 1
				if currentTab == "emotes" then
					card(grid, item, count, function()
						play(function()
							return Anim.playEmote(Rig.target, item)
						end, item.Name)
					end, true, Anim.emoteKey(item))
				else
					card(grid, item, count, function()
						selectedPack = item
						showPack()
						scroll.CanvasPosition = Vector2.zero -- the pack box is at the top
					end, false)
				end
			end
			countLabel.Text = ("%d개"):format(count)
		end

		local keyword = ""
		local pager
		local loading = false
		local searchToken = 0
		local function search()
			searchToken += 1
			local myS = searchToken
			task.spawn(function()
				local p = Catalog.search({
					category = if currentTab == "emotes" then "emotes" else "anims",
					keyword = keyword,
					sort = if keyword == "" then "MostFavorited" else "Relevance",
				})
				if myS ~= searchToken or my ~= token then
					return
				end
				pager = p
				if p then
					add(p.items)
				else
					countLabel.Text = "검색 실패"
				end
			end)
		end
		searchBox.FocusLost:Connect(function(enter)
			if enter then
				keyword = searchBox.Text
				UI.clear(grid)
				count = 0
				search()
			end
		end)
		table.insert(connections, scroll:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
			if loading or not pager or pager.finished or my ~= token then
				return
			end
			if scroll.CanvasPosition.Y + scroll.AbsoluteWindowSize.Y < scroll.AbsoluteCanvasSize.Y - 250 then
				return
			end
			loading = true
			task.spawn(function()
				local items = pager.nextPage()
				if items and my == token then
					add(items)
				end
				loading = false
			end)
		end))
		search()
	end

	local lastType = nil
	local function updateTarget()
		local m = Rig.target
		local t = if m then Rig.rigType() else nil
		if started and t ~= lastType then
			render()
		end
		lastType = t
		targetLabel.Text = if m then ("<b>%s</b> · %s"):format(m.Name:gsub("[<>&]", ""), Rig.rigType()) else "리그를 선택하세요"
	end
	table.insert(connections, Rig.changed:Connect(updateTarget))
	table.insert(connections, ctx.widgets.anim.onModeChanged(function(mode)
		winButton.setIcon(if mode == "dock" then "picture-in-picture" else "sidebar")
	end))
	winButton.setIcon(if ctx.widgets.anim.getMode() == "dock" then "picture-in-picture" else "sidebar")
	updateTarget()
	local function start()
		if not started then
			started = true
			render()
		end
	end
	if ctx.widgets.anim.isOpen() then
		start()
	end
	table.insert(connections, ctx.widgets.anim.onOpenChanged(function(open)
		if open then
			start()
		end
	end))

	return {
		root = root,
		destroy = function()
			for _, c in connections do
				c:Disconnect()
			end
			Anim.stop()
			root:Destroy()
		end,
	}
end

return AnimWindow
