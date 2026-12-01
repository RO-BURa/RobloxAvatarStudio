-- Wires toolbar buttons, windows and shared services together.
local Players = game:GetService("Players")
local StudioService = game:GetService("StudioService")

local Rig = require(script.Parent.Rig)
local Shop = require(script.Parent.Shop)
local Editor = require(script.Parent.Editor)
local QuickBar = require(script.Parent.QuickBar)
local Main = require(script.Parent.Main)
local Avatars = require(script.Parent.Avatars)
local AnimWindow = require(script.Parent.AnimWindow)
local Cards = require(script.Parent.Cards)
local AccTool = require(script.Parent.AccTool)
local UI = require(script.Parent.UI)
local Icons = require(script.Parent.Icons)
local Theme = require(script.Parent.Theme)
local makeStore = require(script.Parent.Store)
local makeHost = require(script.Parent.Host)
local Lang = require(script.Parent.Lang)
local Api = require(script.Parent.Api)

return function(plugin, hostOpts)
	local Store = makeStore(plugin)
	Lang.set(Store.pref("language") or "auto")
	local Relay = require(script.Parent.LocalRobloxRelay)
	Relay.mode = Store.pref("webMode")
	Relay.manualPort = if Store.pref("relayPort") > 0 then Store.pref("relayPort") else nil
	if Store.pref("proxyTemplate") ~= "" and Relay.isValidTemplate(Store.pref("proxyTemplate")) then
		Relay.proxyTemplate = Store.pref("proxyTemplate")
	end
	if Relay.mode == "auto" or Relay.mode == "relay" then
		task.spawn(Relay.findPort) -- look for a local relay in the background
	end
	local host = makeHost(plugin, Store, hostOpts)
	Rig.init()
	Rig.bypassLimits = Store.pref("bypassLimits")
	Rig.refineFree = Store.pref("refineFree")
	Rig.loadLimits()

	local ctx = { plugin = plugin, Store = Store, Rig = Rig, host = host, widgets = {} }

	---------------------------------------------------------------------------
	-- New rig: ask R6 / R15 (unless a fixed type is set in settings)
	---------------------------------------------------------------------------
	function ctx.askRigType(root: GuiObject?): string?
		local mode = Store.pref("newRigMode")
		if mode == "R15" or mode == "R6" then
			return mode
		end
		root = root or host.overlayGui()
		local result = nil
		local done = Instance.new("BindableEvent")
		local remember = false
		local modal = UI.modal(root :: GuiObject, {
			title = "새 리그",
			width = 340,
			height = 230,
			onClose = function()
				done:Fire()
			end,
		})
		local cards = UI.frame(modal.body, { Size = UDim2.new(1, 0, 0, 96), LayoutOrder = 1 })
		UI.list(cards, 10, true)
		local function choice(order, rigType, sub)
			local b = UI.button(cards, {
				text = "",
				kind = "secondary",
				size = UDim2.new(0.5, -5, 1, 0),
				order = order,
				radius = 10,
				onClick = function()
					result = rigType
					if remember then
						Store.setPref("newRigMode", rigType)
					end
					modal.close()
				end,
			})
			local stack = UI.frame(b.inst, { ZIndex = 2 })
			UI.list(stack, 4, false, Enum.VerticalAlignment.Center, Enum.HorizontalAlignment.Center)
			UI.icon(stack, { name = "person-standing", size = 24, order = 1 })
			UI.label(stack, { text = rigType, weight = "Bold", textSize = 16, autoX = true, order = 2, size = UDim2.new(0, 0, 0, 20) })
			UI.label(stack, { text = sub, textSize = 11, color = "text2", autoX = true, order = 3, size = UDim2.new(0, 0, 0, 14) })
		end
		choice(1, "R15", "체형 · 레이어드 의상")
		choice(2, "R6", "클래식 6파츠")
		UI.checkbox(modal.body, {
			label = "이 선택 기억하기 (설정에서 변경)",
			value = false,
			order = 2,
			onChange = function(v)
				remember = v
			end,
		})
		done.Event:Wait()
		done:Destroy()
		return result
	end

	-- Creates a rig after asking for the type. Yields. Returns the model or nil.
	function ctx.newRig(root: GuiObject?, desc: HumanoidDescription?, name: string?): Model?
		local rigType = ctx.askRigType(root)
		if not rigType then
			return nil
		end
		Store.setPref("rigType", rigType)
		local model, err = Rig.newRig(rigType, desc, name)
		if not model and ctx.shopStatus then
			ctx.shopStatus.set("새 리그 실패: " .. tostring(err), "error")
		end
		return model
	end

	---------------------------------------------------------------------------
	-- Preview avatar (grey dummy or the user's own avatar, cached in settings)
	---------------------------------------------------------------------------
	function ctx.loadMyAvatar(): (boolean, string?)
		local okId, userId = pcall(StudioService.GetUserId, StudioService)
		if not okId or not userId or userId <= 0 then
			return false, "Studio 로그인 유저를 알 수 없음"
		end
		local ok, desc = pcall(Players.GetHumanoidDescriptionFromUserIdAsync, Players, userId)
		if not ok then
			return false, tostring(desc)
		end
		Store.data.myAvatar = { userId = userId, saved = os.time(), desc = Rig.serialize(desc) }
		Store.save()
		return true
	end

	function ctx.previewBase(): HumanoidDescription
		if Store.pref("previewAvatar") == "me" and Store.data.myAvatar then
			local ok, d = pcall(Rig.deserialize, Store.data.myAvatar.desc)
			if ok then
				return d
			end
		end
		return Rig.defaultDescription()
	end

	-- refresh the cached avatar in the background once a day
	if Store.pref("previewAvatar") == "me" then
		local a = Store.data.myAvatar
		if not a or os.time() - (a.saved or 0) > 86400 then
			task.spawn(ctx.loadMyAvatar)
		end
	end

	---------------------------------------------------------------------------
	-- Temporary script tab (long share codes don't fit in a TextBox).
	-- onClose(text) runs with the script's text when its editor tab closes;
	-- the script is deleted afterwards. It lives in CoreGui: the script editor can
	-- open it there, but CoreGui is never saved with the place, isn't shown in the
	-- Explorer and isn't shared in Team Create (a script outside the DataModel,
	-- e.g. inside the plugin itself, can't be opened in the editor at all).
	---------------------------------------------------------------------------
	local TEMP_FOLDER = "AvatarStudio_Temp"
	-- className: script class to show it as (Script / LocalScript / ModuleScript, or
	-- anything else Studio can create); falls back to ModuleScript. Never enabled.
	function ctx.openTempScript(name: string, source: string, onClose: ((string) -> ())?, className: string?)
		local ScriptEditorService = game:GetService("ScriptEditorService")
		local CoreGui = game:GetService("CoreGui")
		local folder = CoreGui:FindFirstChild(TEMP_FOLDER)
		if not folder then
			folder = Instance.new("Folder")
			folder.Name = TEMP_FOLDER
			folder.Parent = CoreGui
		end
		local old = folder:FindFirstChild(name)
		if old then
			old:Destroy()
		end
		local okNew, s = pcall(Instance.new, className or "ModuleScript")
		if not okNew or not s:IsA("LuaSourceContainer") then
			if okNew and s then
				s:Destroy()
			end
			s = Instance.new("ModuleScript")
		end
		pcall(function()
			(s :: any).Enabled = false
		end)
		s.Name = name
		s.Parent = folder
		local ok = pcall(function()
			ScriptEditorService:UpdateSourceAsync(s, function()
				return source
			end)
		end)
		if not ok then
			pcall(function()
				s.Source = source
			end)
		end
		local opened = pcall(plugin.OpenScript, plugin, s)
		if not opened then
			pcall(ScriptEditorService.OpenScriptDocumentAsync, ScriptEditorService, s)
		end
		-- the tab's document; GetScript() can't be called on a closed document, so
		-- the close event is matched against this object instead
		local myDoc = nil
		task.spawn(function()
			local t0 = os.clock()
			while not myDoc and s.Parent and os.clock() - t0 < 5 do
				myDoc = ScriptEditorService:FindScriptDocument(s)
				if not myDoc then
					task.wait(0.1)
				end
			end
		end)
		local conn
		conn = ScriptEditorService.TextDocumentDidClose:Connect(function(doc)
			if not myDoc then
				return
			end
			if doc == myDoc or ScriptEditorService:FindScriptDocument(s) == nil then
				conn:Disconnect()
				local okText, text = pcall(ScriptEditorService.GetEditorSource, ScriptEditorService, s)
				if not okText then
					text = s.Source
				end
				s:Destroy()
				if #folder:GetChildren() == 0 then
					folder:Destroy()
				end
				if onClose then
					task.spawn(onClose, text)
				end
			end
		end)
		-- removed some other way instead of closing the tab
		s.AncestryChanged:Connect(function()
			if not s:IsDescendantOf(game) and conn.Connected then
				conn:Disconnect()
			end
		end)
		return s
	end

	-- Older versions put temp scripts in ServerStorage, where a tab left open when
	-- Studio closed got saved into the place: remove those, and ours in CoreGui.
	local function cleanTempScripts()
		for _, service in { game:GetService("ServerStorage"), game:GetService("CoreGui") } do
			local folder = service:FindFirstChild(TEMP_FOLDER)
			if folder then
				pcall(folder.Destroy, folder)
			end
		end
	end
	pcall(cleanTempScripts)
	pcall(function()
		plugin.Unloading:Connect(function()
			cleanTempScripts()
			-- don't leave an accessory joint loosened by the arrow tool
			if ctx.accTool and ctx.accTool.mode then
				pcall(ctx.accTool.setMode, nil)
			end
		end)
	end)

	---------------------------------------------------------------------------
	-- Quick bar visibility
	---------------------------------------------------------------------------
	function ctx.setQuickBar(v: boolean)
		Store.setPref("quickBar", v)
		if ctx.quickBar then
			ctx.quickBar.setVisible(v)
		end
	end
	function ctx.toggleQuickBar()
		ctx.setQuickBar(not Store.pref("quickBar"))
	end

	---------------------------------------------------------------------------
	-- Windows: one main window (tabs) + the animation window
	---------------------------------------------------------------------------
	ctx.widgets.main = host.createWidget("AvatarStudio_Main", "Avatar Studio", Vector2.new(440, 760), Vector2.new(320, 460))
	ctx.widgets.anim = host.createWidget("AvatarStudio_Anim", "애니메이션", Vector2.new(360, 620), Vector2.new(300, 420))

	local main = Main.mount(ctx.widgets.main.gui, ctx)
	local shop = Shop.mount(ctx.pages.market, ctx)
	ctx.shop = shop
	local editor = Editor.mount(ctx.pages.edit, ctx)
	local avatars = Avatars.mount(ctx.pages.avatars, ctx)
	local animWindow = AnimWindow.mount(ctx.widgets.anim.gui, ctx)
	ctx.accTool = AccTool.new(ctx)
	ctx.layerCard = Cards.layerOrder(host, ctx)
	ctx.accCard = Cards.accessoryAdjust(host, ctx)
	function ctx.openLayerCard()
		ctx.layerCard.open()
	end
	function ctx.openAccessoryCard()
		ctx.accCard.open()
	end
	ctx.quickBar = QuickBar.mount(host, ctx)
	ctx.layerCard.restore()
	ctx.accCard.restore()
	main.start()

	---------------------------------------------------------------------------
	-- External API on _G (Settings > External API), for scripts, other plugins
	-- and AI tools. See src/Api.luau and docs/API.md.
	---------------------------------------------------------------------------
	local api = Api.create(ctx)
	ctx.api = api
	local exposedAs: string? = nil
	local function unexpose()
		if exposedAs and _G[exposedAs] == api then
			_G[exposedAs] = nil
		end
		exposedAs = nil
	end
	function ctx.exposeApi(): string?
		unexpose()
		local name = Store.pref("apiName")
		if Store.pref("apiEnabled") and type(name) == "string" and string.match(name, "^[%a_][%w_]*$") then
			_G[name] = api
			exposedAs = name
		end
		return exposedAs
	end
	ctx.exposeApi()
	pcall(function()
		plugin.Unloading:Connect(unexpose)
	end)

	---------------------------------------------------------------------------
	-- Toolbar
	---------------------------------------------------------------------------
	local toolbar = plugin:CreateToolbar("Avatar Studio")
	local mainButton = toolbar:CreateButton("AvatarStudio_Shop", Lang.t("마켓플레이스 · 아바타 편집 · 내 아바타"), Icons.Toolbar.Shop(Theme.isDark()), Lang.t("마켓플레이스"))
	local panelButton = toolbar:CreateButton("AvatarStudio_Panel", Lang.t("뷰포트 패널 열기/닫기 (현재 리그 · 빠른 버튼)"), Icons.Toolbar.Panel(Theme.isDark()), Lang.t("패널"))
	-- toolbar icons follow the Studio theme
	pcall(function()
		settings().Studio.ThemeChanged:Connect(function()
			local dark = Theme.isDark()
			pcall(function()
				mainButton.Icon = Icons.Toolbar.Shop(dark)
				panelButton.Icon = Icons.Toolbar.Panel(dark)
			end)
		end)
	end)
	for _, b in { mainButton, panelButton } do
		b.ClickableWhenViewportHidden = true
	end

	local conns = {}
	table.insert(conns, mainButton.Click:Connect(ctx.widgets.main.toggle))
	table.insert(conns, panelButton.Click:Connect(ctx.toggleQuickBar))
	table.insert(conns, Store.changed:Connect(function()
		panelButton:SetActive(Store.pref("quickBar"))
	end))
	panelButton:SetActive(Store.pref("quickBar"))
	table.insert(conns, ctx.widgets.main.onOpenChanged(function(open)
		mainButton:SetActive(open)
	end))
	mainButton:SetActive(ctx.widgets.main.isOpen())

	for _, a in {
		{ "AvatarStudio_ToggleShop", "Avatar Studio: 메인 창 열기/닫기", ctx.widgets.main.toggle },
		{ "AvatarStudio_ToggleAnim", "Avatar Studio: 애니메이션 창 열기/닫기", ctx.widgets.anim.toggle },
		{ "AvatarStudio_ToggleQuickBar", "Avatar Studio: 패널 열기/닫기", ctx.toggleQuickBar },
		{ "AvatarStudio_NewRig", "Avatar Studio: 새 리그", function()
			task.spawn(ctx.newRig)
		end },
	} do
		local ok, action = pcall(plugin.CreatePluginAction, plugin, a[1], Lang.t(a[2]), Lang.t(a[2]), "", true)
		if ok and action then
			table.insert(conns, action.Triggered:Connect(a[3]))
		end
	end

	local function destroy()
		for _, c in conns do
			c:Disconnect()
		end
		animWindow.destroy()
		shop.destroy()
		editor.destroy()
		avatars.destroy()
		main.destroy()
		ctx.quickBar.destroy()
		host.destroy()
		Rig.destroy()
		unexpose()
	end
	pcall(function()
		plugin.Unloading:Connect(destroy)
	end)

	return { ctx = ctx, shop = shop, editor = editor, avatars = avatars, anim = animWindow, destroy = destroy }
end
