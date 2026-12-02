-- Main window shell, modelled on the Toolbox: icon tab bar on top
-- (Marketplace / Avatar editor / My avatars), page header rows, side menu.
local UI = require(script.Parent.UI)
local Theme = require(script.Parent.Theme)

local TAB_H = 40

local Main = {}

Main.TABS = {
	{ "market", "shopping-basket", "마켓플레이스" },
	{ "edit", "person-standing-gear", "아바타 편집" },
	{ "avatars", "square-person", "내 아바타" },
}

function Main.mount(gui: GuiObject, ctx)
	local Store = ctx.Store
	local root = UI.box(gui, "bg", { Name = "MainRoot", ClipsDescendants = true })
	ctx.mainRoot = root

	-- tab bar ---------------------------------------------------------------
	local bar = UI.frame(root, { Size = UDim2.new(1, 0, 0, TAB_H) })
	UI.box(root, "divider", { Size = UDim2.new(1, 0, 0, 1), Position = UDim2.fromOffset(0, TAB_H) })
	UI.list(bar, 0, true)
	local pages, paints, listeners = {}, {}, {}
	local current = nil

	local n = #Main.TABS
	for i, tab in Main.TABS do
		local id = tab[1]
		local hovered = false
		local b = UI.new("TextButton", {
			Text = "",
			AutoButtonColor = false,
			BorderSizePixel = 0,
			Size = UDim2.new(1 / n, 0, 1, 0),
			LayoutOrder = i,
			Parent = bar,
		})
		local icon = UI.icon(b, { name = tab[2], size = 20, position = UDim2.new(0.5, -10, 0.5, -10) })
		local line = UI.box(b, "accent", { Size = UDim2.new(1, 0, 0, 2), Position = UDim2.new(0, 0, 1, -2) })
		local function paint()
			local on = current == id
			b.BackgroundColor3 = Theme.c(if on then "surface" elseif hovered then "surfaceHover" else "bg")
			b.BackgroundTransparency = if on or hovered then 0 else 1
			icon.TextColor3 = Theme.c(if on or hovered then "text" else "text3")
			UI.setIcon(icon, tab[2], on)
			line.Visible = on
		end
		Theme.hook(b, paint)
		paints[id] = paint
		b.MouseEnter:Connect(function()
			hovered = true
			paint()
		end)
		b.MouseLeave:Connect(function()
			hovered = false
			paint()
		end)
		b.Activated:Connect(function()
			ctx.selectTab(id)
		end)
		UI.tooltip(b, tab[3])

		pages[id] = UI.frame(root, {
			Name = id,
			Size = UDim2.new(1, 0, 1, -(TAB_H + 1)),
			Position = UDim2.fromOffset(0, TAB_H + 1),
			Visible = false,
		})
	end
	ctx.pages = pages

	function ctx.selectTab(id: string, silent: boolean?)
		if not pages[id] then
			return
		end
		current = id
		Store.setPref("mainTab", id)
		for pid, p in pages do
			p.Visible = pid == id
		end
		for _, paint in paints do
			paint()
		end
		for _, fn in listeners do
			task.spawn(fn, id)
		end
		if not silent then
			ctx.widgets.main.setOpen(true)
		end
	end
	function ctx.onTabChanged(fn)
		table.insert(listeners, fn)
	end
	function ctx.currentTab()
		return current
	end

	-- page header: [≡] Title ............ [quick bar] [window] ---------------
	function ctx.pageHeader(parent: GuiObject, title: string, opts)
		opts = opts or {}
		local row = UI.frame(parent, { Size = UDim2.new(1, 0, 0, 44), Name = "Header" })
		UI.padding(row, 8, 8, 6, 6)
		UI.iconButton(row, { icon = "three-bars-horizontal", position = UDim2.new(0, 0, 0.5, 0), anchor = Vector2.new(0, 0.5), tooltip = "메뉴", onClick = function()
			ctx.openMenu()
		end })
		local titleButton = UI.new("TextButton", {
			Text = title,
			AutoButtonColor = false,
			BackgroundTransparency = 1,
			FontFace = UI.font("Bold"),
			TextSize = 16,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.new(0, 0, 1, 0),
			Position = UDim2.fromOffset(38, 0),
			Parent = row,
		})
		Theme.bind(titleButton, "TextColor3", "text")
		if opts.onTitle then
			titleButton.Activated:Connect(opts.onTitle)
			UI.tooltip(titleButton, "홈으로")
		end
		local right = UI.frame(row, { Size = UDim2.new(0, 100, 1, 0), Position = UDim2.new(1, 0, 0, 0), AnchorPoint = Vector2.new(1, 0) })
		UI.list(right, 2, true, Enum.VerticalAlignment.Center, Enum.HorizontalAlignment.Right)
		local quick = UI.iconButton(right, { icon = "three-small-squares", order = 1, tooltip = "패널 열기/닫기", onClick = function()
			ctx.toggleQuickBar()
		end })
		local win = UI.iconButton(right, { icon = "picture-in-picture", order = 2, tooltip = "뷰포트에 띄우기 / 도킹", onClick = function()
			local w = ctx.widgets.main
			w.setMode(if w.getMode() == "dock" then "overlay" else "dock")
		end })
		local function refresh()
			quick.setSelected(Store.pref("quickBar"))
			win.setIcon(if ctx.widgets.main.getMode() == "dock" then "picture-in-picture" else "sidebar")
		end
		refresh()
		ctx.widgets.main.onModeChanged(refresh)
		Store.changed:Connect(refresh)
		return row, titleButton
	end

	-- Plugins can't write the clipboard: show a link selected, ready for Ctrl+C.
	function ctx.showLink(pageRoot: GuiObject, url: string)
		local modal = UI.modal(pageRoot, { title = "링크 복사", width = 380, height = 190, footer = true })
		UI.label(modal.body, { text = "Ctrl+C 로 복사하세요", textSize = 12, color = "text2", order = 1 })
		local box = UI.input(modal.body, { text = url, order = 2, size = UDim2.new(1, 0, 0, 32), textSize = 13 })
		box.ClearTextOnFocus = false
		local function selectAll()
			box:CaptureFocus()
			box.CursorPosition = #box.Text + 1
			box.SelectionStart = 1
		end
		box:GetPropertyChangedSignal("Text"):Connect(function()
			if box.Text ~= url then
				box.Text = url -- read-only but selectable
			end
		end)
		UI.button(modal.footer, { text = "다시 선택", kind = "secondary", size = UDim2.new(0, 110, 1, 0), onClick = selectAll })
		UI.button(modal.footer, { text = "닫기", kind = "primary", size = UDim2.new(0, 90, 1, 0), position = UDim2.new(1, 0, 0, 0), anchor = Vector2.new(1, 0), onClick = modal.close })
		task.defer(selectAll)
		return modal
	end

	-- Footer of every page: target rig name on the left, "+" (new rig) on the
	-- right, status messages in between. Returns the status object.
	function ctx.rigFooter(footer: GuiObject, pageRoot: GuiObject)
		local Rig = ctx.Rig
		UI.icon(footer, { name = "person-standing", size = 16, color = "text2", position = UDim2.new(0, 0, 0.5, -8) })
		local label = UI.label(footer, { text = "", textSize = 13, rich = true, position = UDim2.fromOffset(22, 0), size = UDim2.new(0.5, -22, 1, 0) })
		local status = UI.status(footer, {
			Position = UDim2.new(0.5, 0, 0, 0),
			Size = UDim2.new(0.5, -34, 1, 0),
			TextXAlignment = Enum.TextXAlignment.Right,
		})
		UI.iconButton(footer, {
			icon = "plus-small",
			size = 26,
			position = UDim2.new(1, 0, 0.5, 0),
			anchor = Vector2.new(1, 0.5),
			tooltip = "새 리그 만들기",
			onClick = function()
				ctx.newRig(pageRoot)
			end,
		})
		local function update()
			local model = Rig.target
			if model then
				local extra = #Rig.allTargets() - 1
				label.Text = ("<b>%s</b>  <font transparency=\"0.35\">%s%s</font>"):format(
					model.Name:gsub("[<>&]", ""),
					Rig.rigType(),
					if extra > 0 then ("  +%d"):format(extra) else ""
				)
			else
				label.Text = "<font transparency=\"0.3\">리그를 선택하세요</font>"
			end
		end
		Rig.changed:Connect(update)
		update()
		return status
	end

	-- side menu (slides in; closes only on the dark backdrop) -----------------
	function ctx.openMenu()
		local d = UI.drawer(root, 240)
		local panel = d.panel
		UI.padding(panel, 8, 8, 12, 12)
		UI.list(panel, 2)
		UI.label(panel, { text = "Avatar Studio", weight = "Bold", textSize = 16, order = 0, size = UDim2.new(1, 0, 0, 30) })
		local function item(order, icon, text, action)
			UI.button(panel, {
				text = text,
				icon = icon,
				kind = "ghost",
				align = Enum.HorizontalAlignment.Left,
				size = UDim2.new(1, 0, 0, 34),
				order = order,
				onClick = function()
					task.spawn(d.close)
					action()
				end,
			})
		end
		item(1, "house", "마켓플레이스 홈", function()
			ctx.selectTab("market")
			ctx.shop.goHome()
		end)
		item(2, "bookmark", "즐겨찾기", function()
			ctx.selectTab("market")
			ctx.shop.navigate({ kind = "list", source = "favorites" })
		end)
		item(3, "clock", "최근 입어본 아이템", function()
			ctx.selectTab("market")
			ctx.shop.navigate({ kind = "list", source = "recent" })
		end)
		item(4, "person-standing-gear", "아바타 편집", function()
			ctx.selectTab("edit")
		end)
		item(5, "square-person", "내 아바타", function()
			ctx.selectTab("avatars")
		end)
		UI.divider(panel, 6)
		item(7, "person-running", "애니메이션 창", function()
			ctx.widgets.anim.setOpen(true)
		end)
		item(8, "three-small-squares", "패널 열기/닫기", ctx.toggleQuickBar)
		item(9, "picture-in-picture", "창 위치 바꾸기 (도킹 / 뷰포트)", function()
			local w = ctx.widgets.main
			w.setMode(if w.getMode() == "dock" then "overlay" else "dock")
		end)
		UI.divider(panel, 10)
		item(11, "gear", "설정", function()
			ctx.selectTab("market")
			ctx.shop.navigate({ kind = "settings" })
		end)
	end

	return {
		root = root,
		start = function()
			local saved = Store.pref("mainTab")
			current = nil
			ctx.selectTab(if pages[saved] then saved else "market", true)
		end,
		destroy = function()
			root:Destroy()
		end,
	}
end

return Main
