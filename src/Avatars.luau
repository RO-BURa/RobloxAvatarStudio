-- "My avatars" page: import avatars (user / outfit / bundle / code·file),
-- avatars saved on this PC, avatars saved in the place (shared with the team).
--
-- Share format: "AVS1:" + base64(JSON {v, n = name, d = serialized description,
-- x = extras (base64 rbxm: custom accessories, tools, whole body), r = rig type}).
-- It survives text files and Roblox XML model files, so the same code works for
-- copy/paste, *.avatar text files and *.avatar.rbxmx files saved from Studio.
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local Selection = game:GetService("Selection")
local StudioService = game:GetService("StudioService")
local UserService = game:GetService("UserService")
local ChangeHistoryService = game:GetService("ChangeHistoryService")

local UI = require(script.Parent.UI)
local Theme = require(script.Parent.Theme)
local Util = require(script.Parent.Util)
local Relay = require(script.Parent.LocalRobloxRelay)
local Lang = require(script.Parent.Lang)
local Preview = require(script.Parent.Preview)
local TreeView = require(script.Parent.TreeView)

local HEADER_H = 44
local DATA_NAME = "AvatarStudioData"
local MAX_RECENT_USERS = 20

local Avatars = {}

function Avatars.toCode(name: string, serialized, extras: string?, rigType: string?): string
	local json = HttpService:JSONEncode({ v = 1, n = name, d = serialized, x = extras, r = rigType })
	return "AVS1:" .. Util.base64Encode(json)
end

-- Codes and files come from anyone: anything bigger than this is refused before
-- decoding (a real whole-model code is well under it; meshes aren't inside).
Avatars.MAX_CODE_CHARS = 24 * 1024 * 1024
Avatars.MAX_FILE_BYTES = 24 * 1024 * 1024

function Avatars.fromCode(text: string): (any?, string?)
	if #(text or "") > Avatars.MAX_CODE_CHARS then
		return nil, ("코드가 너무 큼 (%d MB 넘음)"):format(Avatars.MAX_CODE_CHARS // 1048576)
	end
	local b64 = string.match(text or "", "AVS1:([%w%+/=]+)")
	if not b64 then
		return nil, "Avatar Studio 코드(AVS1:...)를 찾지 못함"
	end
	local okB, json = pcall(Util.base64Decode, b64)
	if not okB then
		json = nil
	end
	local ok, data = Util.jsonDecode(json or "")
	if not ok or type(data) ~= "table" or type(data.d) ~= "table" then
		return nil, "코드가 손상됨"
	end
	return {
		name = if type(data.n) == "string" and data.n ~= "" then string.sub(data.n, 1, 100) else "가져온 아바타",
		data = data.d,
		extras = if type(data.x) == "string" then data.x else nil,
		rigType = if data.r == "R6" or data.r == "R15" or data.r == "Custom" then data.r else nil,
	}
end

-- Find an AVS1 code inside a binary .rbxm (chunk list, LZ4 or raw).
local function scanRbxm(bytes: string): (string?, string?)
	if string.sub(bytes, 1, 8) ~= "<roblox!" then
		return nil
	end
	local p = 33 -- after the 32-byte file header
	while p + 16 <= #bytes do
		local name = string.sub(bytes, p, p + 3)
		local comp = string.unpack("<I4", bytes, p + 4)
		local uncomp = string.unpack("<I4", bytes, p + 8)
		local dataStart = p + 16
		local chunk
		if comp == 0 then
			chunk = string.sub(bytes, dataStart, dataStart + uncomp - 1)
			p = dataStart + uncomp
		else
			if string.sub(bytes, dataStart, dataStart + 3) == "\x28\xB5\x2F\xFD" then -- zstd frame magic
				return nil, "zstd"
			end
			local ok, out = pcall(Util.lz4Block, bytes, dataStart, comp, uncomp)
			chunk = if ok then out else ""
			p = dataStart + comp
		end
		local code = string.match(chunk, "AVS1:[%w%+/=]+")
		if code then
			return code
		end
		if name == "END\0" then
			break
		end
	end
	return nil
end

-- Find an AVS1 code inside a binary .rbxm. A truncated / foreign file must not throw.
function Avatars.codeFromRbxm(bytes: string): (string?, string?)
	local ok, code, err = pcall(scanRbxm, bytes)
	if ok then
		return code, err
	end
	return nil, "파일을 읽지 못함"
end

function Avatars.mount(gui: GuiObject, ctx)
	local Rig, Store, plugin = ctx.Rig, ctx.Store, ctx.plugin
	Store.data.recentUsers = Store.data.recentUsers or {}

	local root = UI.box(gui, "bg", { Name = "AvatarsRoot", ClipsDescendants = true })
	ctx.pageHeader(root, "내 아바타")
	UI.box(root, "divider", { Size = UDim2.new(1, 0, 0, 1), Position = UDim2.fromOffset(0, HEADER_H) })

	local scroll = UI.scroll(root, { Size = UDim2.new(1, 0, 1, -(HEADER_H + 1 + 28)), Position = UDim2.fromOffset(0, HEADER_H + 1) })
	UI.padding(scroll, 12, 12, 12, 20)
	UI.list(scroll, 18)

	local footer = UI.box(root, "titlebar", { Size = UDim2.new(1, 0, 0, 28), Position = UDim2.new(0, 0, 1, -28) })
	UI.padding(footer, 10, 6, 0, 0)
	local status = ctx.rigFooter(footer, root)

	local renderSaved -- forward

	-- Read a binary .rbxm with SerializationService and pull an avatar out of it:
	-- an Avatar Studio export (AvatarStudioData), any HumanoidDescription, or a rig.
	local function fromModelFile(bytes: string)
		if (Util.rbxmInstanceCount(bytes) or 0) > Rig.MAX_INSTANCES then
			return nil
		end
		local okD, depth = pcall(Util.rbxmMaxDepth, bytes)
		if okD and (depth or 0) > Rig.MAX_DEPTH then
			return nil
		end
		local ok, insts = pcall(function()
			return game:GetService("SerializationService"):DeserializeInstancesAsync(buffer.fromstring(bytes))
		end)
		if not ok or type(insts) ~= "table" or not Rig.withinLimits(insts) then
			return nil
		end
		for _, inst in insts do
			local sv = if inst.Name == DATA_NAME then inst else inst:FindFirstChild(DATA_NAME, true)
			if sv and sv:IsA("StringValue") then
				local got = Avatars.fromCode(sv.Value)
				if got then
					return { desc = Rig.deserialize(got.data), name = got.name, extras = got.extras, rigType = got.rigType }
				end
			end
			local desc = if inst:IsA("HumanoidDescription") then inst else inst:FindFirstChildWhichIsA("HumanoidDescription", true)
			if desc then
				-- a whole rig: keep its custom accessories and tools too
				local isRig = inst:IsA("Model") and inst:FindFirstChildOfClass("Humanoid") ~= nil
				local extras = if isRig then Rig.packExtras(Rig.captureForSave(inst :: Model, true)) else nil
				return { desc = desc:Clone(), name = inst.Name, extras = extras, rigType = if isRig then Rig.saveTypeOf(inst :: Model) else nil }
			end
		end
		return nil
	end

	local function saveTo(where: string, name: string, serialized, view, extras: string?, rigType: string?)
		if where == "place" then
			local d = Rig.saveToPlace(name, Rig.deserialize(serialized))
			if d and extras then
				local folder = Instance.new("Folder")
				folder.Name = "AS_Extras"
				for _, inst in Rig.unpackExtras(extras) do
					inst.Parent = folder
				end
				folder.Parent = d
			end
			if d and rigType then
				d:SetAttribute("AS_RigType", rigType)
			end
			if d and view then
				d:SetAttribute("AS_ViewYaw", view.yaw)
				d:SetAttribute("AS_ViewPitch", view.pitch)
				d:SetAttribute("AS_ViewZoom", view.zoom)
			end
			if d then
				status.set(("플레이스에 저장했음 (%s)"):format(Rig.placePath()), "ok", 3)
			else
				status.set("저장 위치를 찾지 못함: " .. Rig.placePath(), "error", 5)
			end
		else
			Store.addOutfit(name, serialized, view, extras, rigType)
			status.set("PC에 저장했음: " .. name, "ok", 3)
		end
		renderSaved()
	end

	---------------------------------------------------------------------------
	-- Share helpers (code modal, file export/import, selection import)
	---------------------------------------------------------------------------
	local function showCode(name: string, serialized, extras: string?, rigType: string?)
		local code = Avatars.toCode(name, serialized, extras, rigType)
		if #code > 50000 then
			ctx.openTempScript("AvatarStudio_ShareCode", Lang.t("--[[ Avatar Studio 공유 코드: Ctrl+A, Ctrl+C 로 복사하세요. 이 스크립트는 탭을 닫으면 지워집니다. ]]\n") .. code)
			status.set(("코드가 길어서(%d자) 스크립트로 열었음 — Ctrl+A, Ctrl+C"):format(#code), "info", 6)
			return
		end
		local modal = UI.modal(root, { title = "공유 코드", width = 380, height = 360, footer = true })
		UI.label(modal.body, {
			text = "전체 선택(Ctrl+A) 후 복사(Ctrl+C)해서 공유하세요. 텍스트 파일로 저장할 땐 확장자를 .avatar 로 하면 '파일로 불러오기'에서 바로 열림.",
			textSize = 12,
			color = "text2",
			wrap = true,
			autoY = true,
			order = 1,
		})
		local box = UI.input(modal.body, { text = code, order = 2, size = UDim2.new(1, 0, 0, 150), textSize = 12 })
		box.MultiLine = true
		box.TextWrapped = true
		box.TextTruncate = Enum.TextTruncate.None
		box.TextYAlignment = Enum.TextYAlignment.Top
		box.Size = UDim2.new(1, -16, 1, -12)
		box.Position = UDim2.fromOffset(8, 6)
		local function selectAll()
			box:CaptureFocus()
			box.CursorPosition = #box.Text + 1
			box.SelectionStart = 1
		end
		box:GetPropertyChangedSignal("Text"):Connect(function()
			if box.Text ~= code then
				box.Text = code -- read-only but still selectable
			end
		end)
		UI.button(modal.footer, { text = "전체 선택", icon = "two-stacked-squares", kind = "secondary", size = UDim2.new(0, 120, 1, 0), onClick = selectAll })
		UI.button(modal.footer, { text = "닫기", kind = "primary", size = UDim2.new(0, 90, 1, 0), position = UDim2.new(1, 0, 0, 0), anchor = Vector2.new(1, 0), onClick = modal.close })
		task.defer(selectAll)
	end

	local function exportFile(name: string, serialized, extras: string?, rigType: string?)
		local model = Instance.new("Model")
		model.Name = name
		local desc = Rig.deserialize(serialized)
		desc.Name = "HumanoidDescription"
		desc.Parent = model
		local sv = Instance.new("StringValue")
		sv.Name = DATA_NAME
		sv.Value = Avatars.toCode(name, serialized, extras, rigType)
		sv.Parent = model
		local recording = ChangeHistoryService:TryBeginRecording("Avatar export")
		model.Parent = game:GetService("ServerStorage")
		local previous = Selection:Get()
		Selection:Set({ model })
		local safe = name:gsub("[^%w%-_ ]", "_")
		local ok, res = pcall(plugin.PromptSaveSelection, plugin, safe .. ".avatar") -- Studio adds .rbxm
		Selection:Set(previous)
		model:Destroy()
		if recording then
			ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Cancel)
		end
		if ok and res ~= false then
			status.set("파일로 저장했음", "ok", 4)
		elseif not ok then
			status.set("저장 실패: " .. tostring(res), "error")
		end
	end

	---------------------------------------------------------------------------
	-- Import section
	---------------------------------------------------------------------------
	local importSec = UI.section(scroll, "아바타 가져오기", 1)
	local mode = Store.pref("importKind")
	if mode ~= "User" and mode ~= "Outfit" and mode ~= "Bundle" and mode ~= "Code" then
		mode = "User"
	end
	local chipRow = UI.frame(importSec, { Size = UDim2.new(1, 0, 0, 28), LayoutOrder = 1 })
	UI.list(chipRow, 6, true)
	local inputArea = UI.frame(importSec, { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 2 })
	UI.list(inputArea, 8)

	-- result card (hidden until something valid is found)
	-- name first (the avatar's own name), then where it came from, then actions:
	-- [create] / [PC] [place] / file structure
	local RESULT_H = 214
	local result = UI.box(importSec, "surface", { Size = UDim2.new(1, 0, 0, RESULT_H), LayoutOrder = 3, Visible = false }, 10)
	local resultPreview = Preview.new(result, { size = UDim2.new(0, 120, 1, -16), position = UDim2.fromOffset(8, 8), root = root, scrollParent = scroll })
	local info = UI.frame(result, { Size = UDim2.new(1, -148, 1, -16), Position = UDim2.fromOffset(140, 8) })
	UI.list(info, 6)
	local resultName = UI.input(info, { text = "", placeholder = "이름", order = 1, size = UDim2.new(1, 0, 0, 30) })
	local resultSub = UI.label(info, { text = "", textSize = 11, color = "text3", order = 2 })
	local resultLoading = UI.label(info, { text = "", textSize = 11, color = "text3", order = 3 })
	local current = nil -- {desc, serialized, extras, rigType, list}
	local function resultNameText()
		return if resultName.Text ~= "" then resultName.Text else "아바타"
	end
	UI.button(info, { text = "생성", icon = "person-standing", kind = "primary", size = UDim2.new(1, 0, 0, 30), order = 4, textSize = 13, onClick = function()
		if not current then
			return
		end
		local c = current
		task.spawn(function()
			local list = Rig.unpackExtras(c.extras)
			local body = Rig.bodyOf(list)
			if body then
				Rig.spawnBody(body, resultNameText())
				status.set("생성했음: " .. resultNameText(), "ok", 3)
				return
			end
			local model, err
			if c.rigType == "R6" or c.rigType == "R15" then
				model, err = Rig.newRig(c.rigType, c.desc:Clone(), resultNameText())
			else
				model = ctx.newRig(root, c.desc:Clone(), resultNameText())
			end
			if model then
				Rig.applyExtras(model, list, true)
				status.set("생성했음: " .. resultNameText(), "ok", 3)
			elseif err then
				status.set("새 리그 실패: " .. tostring(err), "error", 5)
			end
		end)
	end })
	local saveRow = UI.frame(info, { Size = UDim2.new(1, 0, 0, 30), LayoutOrder = 5 })
	UI.list(saveRow, 6, true)
	UI.button(saveRow, { text = "PC에 저장", icon = "floppy-disk", kind = "secondary", size = UDim2.new(0.5, -3, 1, 0), order = 1, textSize = 12, onClick = function()
		if current then
			saveTo("pc", resultNameText(), current.serialized, resultPreview.getView(), current.extras, current.rigType)
		end
	end })
	UI.button(saveRow, { text = "플레이스에 저장", icon = "folder", kind = "secondary", size = UDim2.new(0.5, -3, 1, 0), order = 2, textSize = 12, onClick = function()
		if current then
			saveTo("place", resultNameText(), current.serialized, resultPreview.getView(), current.extras, current.rigType)
		end
	end })
	local structButton = UI.button(info, { text = "파일 구조 보기", icon = "three-bars-horizontal", kind = "link", autoX = true, size = UDim2.new(0, 0, 0, 22), order = 6, textSize = 12, onClick = function()
		if current then
			-- the full set as loaded (scripts included, so they can be checked)
			TreeView.show(root, ctx, Rig.unpackExtras(current.rawExtras or current.extras), resultNameText())
		end
	end })

	local resultToken = 0
	local scriptToggle = nil
	-- opts.untrusted: a code / file from someone else (scripts are removed unless
	-- the user ticks the box); opts.rigType: type recorded in the code
	local function showResult(desc: HumanoidDescription?, name: string?, sub: string?, extras: string?, opts)
		opts = opts or {}
		resultToken += 1
		local my = resultToken
		if scriptToggle then
			scriptToggle.inst:Destroy()
			scriptToggle = nil
		end
		result.Size = UDim2.new(1, 0, 0, RESULT_H)
		if not desc then
			result.Visible = false
			current = nil
			resultPreview.setModel(nil)
			return
		end
		local list = Rig.unpackExtras(extras)
		if extras and extras ~= "" and #list == 0 then
			status.set("커스텀 아이템 데이터를 읽지 못함 (손상됐거나 너무 큼) — 옷·장신구만 불러옴", "warn", 6)
			extras = nil
		end
		local rigType = opts.rigType or (if Rig.bodyOf(list) then "Custom" else nil)
		current = { desc = desc, serialized = Rig.serialize(desc), extras = extras, rawExtras = extras, rigType = rigType }
		structButton.inst.Visible = #list > 0
		if opts.untrusted then
			list = Rig.sanitizeImported(list)
			extras = if #list > 0 then Rig.packExtras(list) else nil
			current.extras, current.rawExtras = extras, extras
		end
		local nScripts = if opts.untrusted then Rig.countScripts(list) else 0
		if nScripts > 0 then
			-- scripts on a rig run as soon as a play test starts: off unless trusted
			local stripped = Rig.packExtras(Rig.stripScripts(Rig.unpackExtras(extras)))
			current.extras = stripped
			result.Size = UDim2.new(1, 0, 0, RESULT_H + 32)
			scriptToggle = UI.checkbox(info, {
				label = ("스크립트 %d개 포함 (믿을 수 있는 것만)"):format(nScripts),
				value = false,
				order = 7,
				onChange = function(v)
					if current then
						current.extras = if v then extras else stripped
					end
				end,
			})
			UI.tooltip(scriptToggle.inst, "켜지 않으면 스크립트는 빼고 저장해요. 다른 사람이 준 코드·파일의 스크립트는 플레이 테스트할 때 실행돼요.")
		end
		result.Visible = true
		resultName.Text = name or "아바타"
		resultSub.Text = "불러온 곳: " .. (sub or "") .. (if rigType == "Custom" then " · 통째 저장" else "")
		resultLoading.Text = "미리보기 만드는 중..."
		task.spawn(function()
			local ok, model = pcall(Rig.previewModel, desc, nil, nil, list)
			if my ~= resultToken then
				if ok and model then
					model:Destroy()
				end
				return
			end
			resultLoading.Text = if ok then "드래그: 회전 · 휠: 확대" else "미리보기 실패"
			if ok then
				resultPreview.setModel(model)
			end
		end)
	end

	-- A user's creations (their own saved outfits, like the avatar editor's Creations tab).
	-- There's no engine API for another user's outfits and roblox.com is blocked for
	-- HttpService, so this goes through LocalRobloxRelay (local relay or roproxy); on any error the strip
	-- simply stays hidden.
	local creations = UI.frame(importSec, { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 4, Visible = false })
	UI.list(creations, 6)
	local creationsTitle = UI.label(creations, { text = "", weight = "Bold", textSize = 13, order = 1 })
	local strip = UI.scroll(creations, { Size = UDim2.new(1, 0, 0, 124), LayoutOrder = 2 })
	UI.padding(strip, 3, 3, 3, 3) -- the hover outline sits on the tile edge
	strip.ScrollingDirection = Enum.ScrollingDirection.X
	strip.AutomaticCanvasSize = Enum.AutomaticSize.X
	strip.CanvasSize = UDim2.new()
	local creationsToken = 0

	local PAGE = 25
	-- returns (outfits, nextPageToken?) or nil
	local function fetchCreations(userId: number, pageToken: string?)
		local url = ("https://avatar.roblox.com/v2/avatar/users/%d/outfits?outfitType=Avatar&page=1&itemsPerPage=%d&isEditable=true"):format(userId, PAGE)
		if pageToken and pageToken ~= "" then
			url ..= "&paginationToken=" .. HttpService:UrlEncode(pageToken)
		end
		local ok, body = Util.pcallRetry(Relay.get, url)
		if not ok then
			return nil
		end
		local okJ, data = Util.jsonDecode(body)
		if not okJ or type(data) ~= "table" or type(data.data) ~= "table" then
			return nil
		end
		local nextToken = data.paginationToken
		return data.data, if type(nextToken) == "string" and nextToken ~= "" then nextToken else nil
	end

	local function hideCreations()
		creationsToken += 1
		creations.Visible = false
		UI.clear(strip)
		if not strip:FindFirstChildOfClass("UIListLayout") then
			UI.list(strip, 8, true)
		end
	end
	local function showCreations(userId: number, username: string)
		hideCreations()
		local my = creationsToken
		local count, order = 0, 0

		local function tile(image, label, onClick)
			order += 1
			local t = UI.new("TextButton", { Text = "", AutoButtonColor = false, BackgroundTransparency = 1, Size = UDim2.fromOffset(84, 112), LayoutOrder = order, Parent = strip })
			local th = UI.box(t, "surface", { Size = UDim2.fromOffset(84, 84) }, 8)
			if image then
				UI.new("ImageLabel", { BackgroundTransparency = 1, Image = image, Size = UDim2.fromScale(1, 1), Parent = th })
			end
			local stroke = UI.new("UIStroke", { Thickness = 1.5, Transparency = 1, Color = Theme.accent(), ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = th })
			local l = UI.label(t, { text = label, textSize = 11, color = "text2", position = UDim2.fromOffset(0, 88), size = UDim2.new(1, 0, 0, 22), wrap = true })
			t.MouseEnter:Connect(function()
				stroke.Transparency = 0
			end)
			t.MouseLeave:Connect(function()
				stroke.Transparency = 1
			end)
			t.Activated:Connect(onClick)
			return t, th, l
		end

		local addPage -- forward
		local function addOutfits(list, nextToken)
			for _, o in list do
				local id = tonumber(o.id)
				if id then
					count += 1
					-- new outfit ids are ~16 digits: format with %d, tostring() gives 1e+15 notation
					local idText = ("%d"):format(id)
					local name = tostring(o.name or idText)
					tile("rbxthumb://type=Outfit&id=" .. idText .. "&w=150&h=150", name, function()
						status.set("불러오는 중...")
						task.spawn(function()
							local ok, desc = Util.pcallRetry(Players.GetHumanoidDescriptionFromOutfitId, Players, id)
							if ok then
								status.set("")
								showResult(desc, name, ("@%s · 크리에이션"):format(username))
							else
								status.set("아웃핏을 불러오지 못함", "error", 4)
							end
						end)
					end)
				end
			end
			creationsTitle.Text = if nextToken then ("크리에이션 %d+개"):format(count) else ("크리에이션 %d개"):format(count)
			if nextToken then
				-- "더 보기" tile at the end of the strip loads the next page
				local busy = false
				local t, th, l
				t, th, l = tile(nil, "더 보기", function()
					if busy then
						return
					end
					busy = true
					l.Text = "불러오는 중..."
					addPage(nextToken, t, function()
						-- keep the tile so it can be tried again
						busy = false
						l.Text = "다시 시도"
					end)
				end)
				UI.icon(th, { name = "chevron-large-right", size = 24, color = "text2", position = UDim2.new(0.5, -12, 0.5, -12) })
			end
		end

		function addPage(token, fromTile, onFail)
			task.spawn(function()
				local list, nextToken = fetchCreations(userId, token)
				if my ~= creationsToken then
					return
				end
				if fromTile then
					if not list then
						onFail()
						return
					end
					fromTile:Destroy()
				end
				if not list then
					return
				end
				if not fromTile then
					if #list == 0 then
						return
					end
					tile(("rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150"):format(userId), "현재 아바타", function()
						task.spawn(function()
							local ok, desc = Util.pcallRetry(Players.GetHumanoidDescriptionFromUserIdAsync, Players, userId)
							if ok then
								showResult(desc, username, ("@%s · 현재 아바타"):format(username))
							end
						end)
					end)
				end
				addOutfits(list, nextToken)
				creations.Visible = true
			end)
		end
		addPage(nil, nil)
	end

	-- friends + recent users for autocomplete
	local friendCache = nil
	local function friends()
		if friendCache then
			return friendCache
		end
		friendCache = {}
		local okId, me = pcall(StudioService.GetUserId, StudioService)
		if okId and me and me > 0 then
			local ok, pages = pcall(Players.GetFriendsAsync, Players, me)
			if ok then
				for _ = 1, 5 do
					for _, f in pages:GetCurrentPage() do
						table.insert(friendCache, { id = f.Id, name = f.Username, display = f.DisplayName, friend = true })
					end
					if pages.IsFinished then
						break
					end
					if not pcall(pages.AdvanceToNextPageAsync, pages) then
						break
					end
				end
			end
		end
		return friendCache
	end

	local function rememberUser(id, name, display)
		local list = Store.data.recentUsers
		for i = #list, 1, -1 do
			if list[i].id == id then
				table.remove(list, i)
			end
		end
		table.insert(list, 1, { id = id, name = name, display = display })
		while #list > MAX_RECENT_USERS do
			table.remove(list)
		end
		Store.save()
	end

	local chips = {}
	local buildInput -- forward
	for i, k in { { "User", "유저" }, { "Outfit", "아웃핏" }, { "Bundle", "번들" }, { "Code", "코드·파일" } } do
		chips[k[1]] = UI.button(chipRow, {
			text = k[2],
			kind = "chip",
			autoX = true,
			size = UDim2.new(0, 0, 1, 0),
			order = i,
			textSize = 13,
			onClick = function()
				mode = k[1]
				Store.setPref("importKind", mode)
				buildInput()
			end,
		})
	end

	function buildInput()
		for id, c in chips do
			c.setSelected(id == mode)
		end
		UI.clear(inputArea)
		showResult(nil)
		hideCreations()

		if mode == "Code" then
			local row = UI.frame(inputArea, { Size = UDim2.new(1, 0, 0, 32), LayoutOrder = 1 })
			local codeBox = UI.input(row, { placeholder = "AVS1: 공유 코드 붙여넣기", icon = "clipboard-pencil", size = UDim2.new(1, -86, 1, 0) })
			local function loadCode()
				local got, err = Avatars.fromCode(codeBox.Text)
				if not got then
					status.set(err, "error", 4)
					return
				end
				showResult(Rig.deserialize(got.data), got.name, "공유 코드", got.extras, { untrusted = true, rigType = got.rigType })
			end
			UI.button(row, { text = "불러오기", kind = "primary", size = UDim2.new(0, 80, 1, 0), position = UDim2.new(1, 0, 0, 0), anchor = Vector2.new(1, 0), textSize = 13, onClick = loadCode })
			codeBox.FocusLost:Connect(function(enter)
				if enter then
					loadCode()
				end
			end)
			UI.button(inputArea, {
				text = "긴 코드는 스크립트에 붙여넣기 (탭을 닫으면 자동으로 불러옴)",
				icon = "clipboard-pencil",
				kind = "link",
				autoX = true,
				size = UDim2.new(0, 0, 0, 22),
				textSize = 12,
				order = 3,
				onClick = function()
					ctx.openTempScript("AvatarStudio_PasteCode", Lang.t("--[[ 아래에 AVS1 공유 코드를 붙여넣고 이 탭을 닫으면 Avatar Studio가 불러옵니다. ]]\n"), function(text)
						local got, err = Avatars.fromCode(text)
						if got then
							showResult(Rig.deserialize(got.data), got.name, "공유 코드 (스크립트)", got.extras, { untrusted = true, rigType = got.rigType })
						elseif string.find(text, "AVS1:", 1, true) then
							status.set(tostring(err), "error", 5)
						end
					end)
				end,
			})
			local more = UI.frame(inputArea, { Size = UDim2.new(1, 0, 0, 30), LayoutOrder = 2 })
			UI.list(more, 6, true)
			UI.button(more, {
				text = "파일로 불러오기",
				icon = "arrow-down-to-line",
				kind = "secondary",
				size = UDim2.new(0.5, -3, 1, 0),
				order = 1,
				textSize = 13,
				onClick = function()
					task.spawn(function()
						local ok, file = pcall(StudioService.PromptImportFile, StudioService, { "avatar", "rbxmx", "txt", "rbxm" })
						if not ok or not file then
							return
						end
						if file.Size > Avatars.MAX_FILE_BYTES then
							status.set(("파일이 너무 큼 (%d MB 넘음)"):format(Avatars.MAX_FILE_BYTES // 1048576), "error", 6)
							return
						end
						local okRead, contents = pcall(file.GetBinaryContents, file)
						if not okRead then
							status.set("파일을 읽지 못함", "error")
							return
						end
						local text = contents
						if string.sub(contents, 1, 8) == "<roblox!" then
							-- binary model file: let Roblox deserialize it (any compression)
							local found = fromModelFile(contents)
							if found then
								showResult(found.desc, found.name, "파일: " .. file.Name, found.extras, { untrusted = true, rigType = found.rigType })
								return
							end
							local code = Avatars.codeFromRbxm(contents) -- fallback when the API isn't available
							if not code then
								status.set("이 파일에서 아바타(HumanoidDescription)를 찾지 못함", "warn", 6)
								return
							end
							text = code
						end
						local got, err = Avatars.fromCode(text)
						if not got then
							status.set(err, "warn", 6)
							return
						end
						showResult(Rig.deserialize(got.data), got.name, "파일: " .. file.Name, got.extras, { untrusted = true, rigType = got.rigType })
					end)
				end,
			})
			UI.button(more, {
				text = "선택에서 불러오기",
				icon = "cube",
				kind = "secondary",
				size = UDim2.new(0.5, -3, 1, 0),
				order = 2,
				textSize = 13,
				onClick = function()
					for _, inst in Selection:Get() do
						local sv = if inst.Name == DATA_NAME then inst else inst:FindFirstChild(DATA_NAME, true)
						if sv and sv:IsA("StringValue") then
							local got = Avatars.fromCode(sv.Value)
							if got then
								showResult(Rig.deserialize(got.data), got.name, "선택: " .. inst.Name, got.extras, { rigType = got.rigType })
								return
							end
						end
						local desc = if inst:IsA("HumanoidDescription") then inst else inst:FindFirstChildWhichIsA("HumanoidDescription", true)
						if desc then
							local rigModel = if inst:IsA("Model") and inst:FindFirstChildOfClass("Humanoid") then inst :: Model else nil
							showResult(
								desc:Clone(),
								inst.Name,
								"선택: " .. inst:GetFullName(),
								if rigModel then Rig.packExtras(Rig.captureForSave(rigModel, true)) else nil,
								{ rigType = if rigModel then Rig.saveTypeOf(rigModel) else nil }
							)
							return
						end
					end
					status.set("리그, HumanoidDescription, 내보낸 아바타 모델 중 하나를 선택하세요", "warn", 5)
				end,
			})
			return
		end

		local placeholder = ({
			User = "유저네임 (친구 · 최근 검색 자동완성)",
			Outfit = "아웃핏 ID",
			Bundle = "번들 ID 또는 카탈로그 URL",
		})[mode]
		local row = UI.frame(inputArea, { Size = UDim2.new(1, 0, 0, 32), LayoutOrder = 1 })
		local box = UI.input(row, { placeholder = placeholder, icon = "magnifying-glass", size = UDim2.new(1, if mode == "User" then -78 else 0, 1, 0) })
		if mode == "User" then
			UI.button(row, {
				text = "나",
				icon = "person",
				size = UDim2.new(0, 70, 1, 0),
				position = UDim2.new(1, 0, 0, 0),
				anchor = Vector2.new(1, 0),
				tooltip = "내 아바타",
				onClick = function()
					local ok, id = pcall(StudioService.GetUserId, StudioService)
					if ok and id and id > 0 then
						box.Text = tostring(id)
					end
				end,
			})
		end

		-- suggestions
		local suggest = UI.box(inputArea, "surface", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 2, Visible = false }, 8)
		UI.padding(suggest, 4)
		UI.list(suggest, 2)
		local function refreshSuggest()
			UI.clear(suggest)
			if mode ~= "User" or not box:IsFocused() then
				suggest.Visible = false
				return
			end
			local q = string.lower(box.Text)
			local seen, rows = {}, {}
			local function consider(u, tag)
				if seen[u.id] then
					return
				end
				local hay = string.lower(u.name .. " " .. (u.display or ""))
				if q == "" or string.find(hay, q, 1, true) then
					seen[u.id] = true
					table.insert(rows, { u = u, tag = tag })
				end
			end
			for _, u in Store.data.recentUsers do
				consider(u, "최근")
			end
			for _, u in friendCache or {} do
				consider(u, "친구")
			end
			for i = 1, math.min(6, #rows) do
				local u, tag = rows[i].u, rows[i].tag
				local b = UI.button(suggest, { text = "", kind = "ghost", size = UDim2.new(1, 0, 0, 34), order = i })
				local head = UI.new("ImageLabel", {
					BackgroundTransparency = 1,
					Image = ("rbxthumb://type=AvatarHeadShot&id=%d&w=48&h=48"):format(u.id),
					Size = UDim2.fromOffset(26, 26),
					Position = UDim2.new(0, 6, 0.5, -13),
					ZIndex = 2,
					Parent = b.inst,
				})
				UI.corner(head, 13)
				local l = UI.label(b.inst, {
					text = ("%s  <font transparency=\"0.4\">@%s</font>"):format((u.display or u.name):gsub("[<>&]", ""), (tostring(u.name):gsub("[<>&]", ""))),
					rich = true,
					textSize = 13,
					position = UDim2.fromOffset(40, 0),
					size = UDim2.new(1, -90, 1, 0),
				})
				l.ZIndex = 2
				local t = UI.label(b.inst, { text = tag, textSize = 11, color = "text3", align = Enum.TextXAlignment.Right, position = UDim2.new(1, -48, 0, 0), size = UDim2.new(0, 40, 1, 0) })
				t.ZIndex = 2
				b.inst.Activated:Connect(function()
					box.Text = u.name
					suggest.Visible = false
				end)
			end
			suggest.Visible = #rows > 0
		end
		if mode == "User" then
			task.spawn(function()
				friends()
				refreshSuggest()
			end)
			box.Focused:Connect(refreshSuggest)
			box.FocusLost:Connect(function()
				task.delay(0.2, function()
					if not box:IsFocused() then
						suggest.Visible = false
					end
				end)
			end)
		end

		local token = 0
		box:GetPropertyChangedSignal("Text"):Connect(function()
			refreshSuggest()
			token += 1
			local my = token
			task.delay(0.5, function()
				if my ~= token then
					return
				end
				local t = Util.parseTokens(box.Text)[1]
				if not t then
					showResult(nil)
					hideCreations()
					return
				end
				resultLoading.Text = ""
				if mode == "User" then
					local id = Rig.resolveUser(t)
					if my ~= token then
						return
					end
					if not id then
						showResult(nil)
						hideCreations()
						status.set("유저를 찾을 수 없음: " .. t, "warn", 3)
						return
					end
					local okI, infos = pcall(UserService.GetUserInfosByUserIdsAsync, UserService, { id })
					local okD, desc = Util.pcallRetry(Players.GetHumanoidDescriptionFromUserIdAsync, Players, id)
					if my ~= token then
						return
					end
					if not okD then
						showResult(nil)
						status.set("아바타 정보를 받지 못함", "error", 4)
						return
					end
					local u = okI and infos[1]
					local display = if u then u.DisplayName else tostring(id)
					if u then
						rememberUser(id, u.Username, u.DisplayName)
					end
					showResult(desc, display, if u then ("@%s · %d"):format(u.Username, id) else ("ID %d"):format(id))
					showCreations(id, if u then u.Username else tostring(id))
				else
					local desc, nameOrErr = Rig.fetchDescription(mode, t)
					if my ~= token then
						return
					end
					if not desc then
						showResult(nil)
						status.set(tostring(nameOrErr), "warn", 4)
						return
					end
					showResult(desc, nameOrErr, (if mode == "Outfit" then "아웃핏 " else "번들 ") .. t)
				end
			end)
		end)
	end
	buildInput()

	---------------------------------------------------------------------------
	-- Saved grids (PC + place), each ending with a "+" card
	---------------------------------------------------------------------------
	local pcGridRef, placeGridRef -- set below; used by the search filter
	local lastOutfitSig = "" -- saved-avatar ids at the last render
	local function grid(order: number)
		local sec = UI.section(scroll, nil, order)
		local head = UI.frame(sec, { Size = UDim2.new(1, 0, 0, 20), LayoutOrder = 0 })
		local title = UI.label(head, { text = "", weight = "Bold", textSize = 15, size = UDim2.new(1, -32, 1, 0) })
		local sub = UI.label(sec, { text = "", textSize = 11, color = "text3", order = 1 })
		local g = UI.frame(sec, { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 2 })
		local layout = UI.new("UIGridLayout", { CellSize = UDim2.new(0.5, -5, 0, 200), CellPadding = UDim2.fromOffset(10, 10), SortOrder = Enum.SortOrder.LayoutOrder, Parent = g })
		local function fit()
			local w = g.AbsoluteSize.X
			if w <= 0 then
				return
			end
			local cols = math.max(2, math.floor((w + 10) / 150))
			layout.CellSize = UDim2.fromOffset(math.floor((w - 10 * (cols - 1)) / cols), 200)
		end
		g:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
		task.defer(fit)
		return { title = title, sub = sub, grid = g, head = head }
	end
	-- name search over both saved grids (filters in place, no rebuild)
	local searchRow = UI.frame(scroll, { Size = UDim2.new(1, 0, 0, 32), LayoutOrder = 2 })
	local savedCards = {} -- { cell, name }
	local savedSearch, savedSearchHolder = UI.input(searchRow, {
		icon = "magnifying-glass",
		placeholder = "저장한 아바타 이름으로 검색",
		size = UDim2.new(1, 0, 1, 0),
		textSize = 13,
	})
	local _ = savedSearchHolder
	local function applySavedFilter()
		local q = string.lower(savedSearch.Text)
		for _, c in savedCards do
			if c.cell.Parent then
				c.cell.Visible = q == "" or string.find(string.lower(c.name), q, 1, true) ~= nil
			end
		end
		-- the "+" cards only make sense when not filtering
		for _, g in { pcGridRef, placeGridRef } do
			for _, child in g:GetChildren() do
				if child:IsA("GuiObject") and child.LayoutOrder == 100000 then
					child.Visible = q == ""
				end
			end
		end
	end
	savedSearch:GetPropertyChangedSignal("Text"):Connect(applySavedFilter)
	local pcGrid = grid(3)
	local placeGrid = grid(4)
	pcGridRef, placeGridRef = pcGrid.grid, placeGrid.grid

	-- "+": save the selected rig's current look
	local function promptSaveLook(where: string)
		local desc = Rig.currentDescription()
		if not Rig.target or not desc then
			status.set("저장할 리그를 뷰포트에서 선택하세요", "warn", 4)
			return
		end
		local modal = UI.modal(root, { title = if where == "place" then "플레이스에 저장" else "PC에 저장", width = 340, height = 470, footer = true })
		local pv = Preview.new(modal.body, { size = UDim2.new(1, 0, 0, 200), order = 1, root = root })
		local includeCustom, includeTools = true, true
		-- not a standard R6/R15 body: the description can't rebuild it, keep a full copy
		local whole = not Rig.isStandard(Rig.target)
		local function rebuildPreview()
			task.spawn(function()
				local extras = {}
				if whole then
					local body = Rig.captureBody(Rig.target :: Model)
					extras = if body then { body } else {}
				elseif includeCustom then
					extras = Rig.captureExtras(Rig.target, includeTools)
				elseif includeTools then
					for _, t in Rig.tools(Rig.target) do
						table.insert(extras, t:Clone())
					end
				end
				local ok, model = pcall(Rig.previewModel, desc, nil, nil, extras)
				if ok then
					pv.setModel(model, true)
				end
			end)
		end
		rebuildPreview()
		local nCustom, nTools = #Rig.customAccessories(Rig.target), #Rig.tools(Rig.target)
		if whole then
			nCustom, nTools = 0, 0 -- the full copy has them all
			UI.label(modal.body, {
				text = "표준 R6/R15 리그가 아니라서 모델을 통째로 저장해요 (몸, 파츠, 툴, 스크립트 포함)",
				textSize = 11,
				color = "partial",
				wrap = true,
				autoY = true,
				order = 5,
			})
		end
		if nCustom > 0 then
			UI.checkbox(modal.body, { label = ("커스텀 액세서리 포함 (%d)"):format(nCustom), value = true, order = 5, onChange = function(v)
				includeCustom = v
				rebuildPreview()
			end })
		end
		if nTools > 0 then
			UI.checkbox(modal.body, { label = ("툴 포함 (%d)"):format(nTools), value = true, order = 6, onChange = function(v)
				includeTools = v
				rebuildPreview()
			end })
		end
		local nameBox = UI.input(modal.body, { text = (Rig.target :: Model).Name, placeholder = "이름", order = 2, size = UDim2.new(1, 0, 0, 32) })
		UI.label(modal.body, { text = "드래그로 돌려서 저장하면 썸네일도 그 각도로 보임", textSize = 11, color = "text3", order = 4 })
		UI.label(modal.body, {
			text = if where == "place" then "저장 위치: " .. Rig.placePath() .. " (설정에서 변경)" else "이 PC의 플러그인 설정에 저장 (모든 플레이스에서 보임)",
			textSize = 11,
			color = "text3",
			wrap = true,
			autoY = true,
			order = 3,
		})
		UI.button(modal.footer, { text = "취소", kind = "ghost", size = UDim2.new(0, 90, 1, 0), onClick = modal.close })
		UI.button(modal.footer, {
			text = "저장",
			icon = "floppy-disk",
			kind = "primary",
			size = UDim2.new(0, 110, 1, 0),
			position = UDim2.new(1, 0, 0, 0),
			anchor = Vector2.new(1, 0),
			onClick = function()
				modal.close()
				local extras = {}
				if whole then
					-- full copy + the usual extras (so "apply to target rig" still gets them)
					extras = Rig.captureExtras(Rig.target, true)
					local body = Rig.captureBody(Rig.target :: Model)
					if body then
						table.insert(extras, body)
					end
				elseif includeCustom then
					extras = Rig.captureExtras(Rig.target, includeTools)
				elseif includeTools then
					for _, t in Rig.tools(Rig.target) do
						local c = t:Clone()
						c:SetAttribute(Rig.CUSTOM_ATTR, true)
						table.insert(extras, c)
					end
				end
				saveTo(where, if nameBox.Text ~= "" then nameBox.Text else "아바타", Rig.serialize(desc), pv.getView(), Rig.packExtras(extras), if whole then "Custom" else Rig.rigType())
			end,
		})
		task.defer(function()
			nameBox:CaptureFocus()
		end)
	end
	ctx.promptSaveLook = promptSaveLook

	local function plusCard(parent, order, where)
		local hovered = false
		local b = UI.new("TextButton", { Text = "", AutoButtonColor = false, BorderSizePixel = 0, LayoutOrder = order, Parent = parent })
		UI.corner(b, 10)
		local s = UI.new("UIStroke", { ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Thickness = 1.5, Parent = b })
		local stack = UI.frame(b)
		UI.list(stack, 6, false, Enum.VerticalAlignment.Center, Enum.HorizontalAlignment.Center)
		UI.icon(stack, { name = "plus-large", size = 26, color = "text2", order = 1 })
		UI.label(stack, { text = "현재 리그 저장", textSize = 12, color = "text2", autoX = true, size = UDim2.new(0, 0, 0, 16), order = 2 })
		local function paint()
			b.BackgroundColor3 = Theme.c(if hovered then "surfaceHover" else "bg")
			s.Color = Theme.c(if hovered then "text3" else "border")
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
			promptSaveLook(where)
		end)
		UI.tooltip(b, "선택한 리그의 현재 모습을 저장")
	end

	local renderToken = 0
	local function avatarCard(parent, order, name, sub, getDesc, menu, queue, view, getExtras)
		local cell = UI.box(parent, "surface", { LayoutOrder = order }, 10)
		local pv = Preview.new(cell, { size = UDim2.new(1, -12, 1, -58), position = UDim2.fromOffset(6, 6), root = root, scrollParent = scroll })
		UI.label(cell, { text = name, weight = "SemiBold", textSize = 13, size = UDim2.new(1, -46, 0, 18), position = UDim2.new(0, 10, 1, -46) })
		UI.label(cell, { text = sub, textSize = 11, color = "text3", size = UDim2.new(1, -46, 0, 14), position = UDim2.new(0, 10, 1, -26) })
		local more
		more = UI.iconButton(cell, {
			icon = "three-dots-horizontal",
			size = 30,
			position = UDim2.new(1, -6, 1, -8),
			anchor = Vector2.new(1, 1),
			tooltip = "적용 · 공유 · 저장",
			onClick = function()
				local pop = UI.popover(root, more.inst, { width = 240 })
				for i, e in menu do
					UI.button(pop.panel, {
						text = e[2],
						icon = e[1],
						kind = "ghost",
						textColor = e[4],
						iconColor = e[4],
						align = Enum.HorizontalAlignment.Left,
						size = UDim2.new(1, 0, 0, 32),
						order = i,
						textSize = 13,
						onClick = function()
							pop.close()
							e[3]()
						end,
					})
				end
			end,
		})
		table.insert(queue, { pv = pv, getDesc = getDesc, view = view, getExtras = getExtras })
		table.insert(savedCards, { cell = cell, name = name })
	end

	-- rigType: "R6" | "R15" | "Custom" (whole model) | nil (saved before rig types were recorded)
	local function commonMenu(name, getDesc, getExtras, rigType: string?)
		local function spawnRig(forceType: string?)
			task.spawn(function()
				local model
				local list = Rig.unpackExtras(getExtras())
				local body = Rig.bodyOf(list)
				if body and not forceType then
					-- whole-model save: the copy itself, nothing to re-attach
					Rig.spawnBody(body, name)
					return
				end
				if forceType then
					local err
					model, err = Rig.newRig(forceType, getDesc(), name)
					if not model then
						status.set("새 리그 실패: " .. tostring(err), "error", 5)
					end
				else
					model = ctx.newRig(root, getDesc(), name) -- unknown type: ask / settings default
				end
				if model then
					Rig.applyExtras(model, list, true)
				end
			end)
		end
		local menu = {
			{ "shirt", "대상 리그에 적용", function()
				if not Rig.target then
					status.set("적용할 리그를 선택하세요", "warn", 4)
					return
				end
				task.spawn(function()
					-- look + custom items in one undo step (no whole-model body: that's for "new rig")
					local list = {}
					for _, inst in Rig.unpackExtras(getExtras()) do
						if not Rig.bodyOf({ inst }) then
							table.insert(list, inst)
						end
					end
					local ok, err = Rig.apply(getDesc(), "Apply avatar", list)
					status.set(if ok then "적용했음: " .. name else "실패: " .. tostring(err), if ok then "ok" else "error", 3)
				end)
			end },
			{ "person-standing", "새 리그", function()
				spawnRig(rigType)
			end },
			{ "two-stacked-squares", "공유 코드 복사", function()
				showCode(name, Rig.serialize(getDesc()), getExtras(), rigType)
			end },
			{ "arrow-up-from-line", "파일로 저장 (.avatar.rbxm)", function()
				task.spawn(exportFile, name, Rig.serialize(getDesc()), getExtras(), rigType)
			end },
		}
		-- the other rig types, only when they differ from the saved one (a whole
		-- model isn't an R6/R15 body, so none there)
		local at = 3
		for _, t in { "R15", "R6" } do
			if rigType ~= t and rigType ~= "Custom" then
				table.insert(menu, at, { "person-standing", ("%s로 새 리그"):format(t), function()
					spawnRig(t)
				end })
				at += 1
			end
		end
		return menu
	end

	function renderSaved()
		renderToken += 1
		local my = renderToken
		local queue = {}

		-- PC
		table.clear(savedCards)
		UI.clear(pcGrid.grid)
		Store.reloadOutfits() -- picks up avatars saved from another Studio window
		lastOutfitSig = table.concat(Store.outfitIds(), ",")
		local outfits = Store.data.outfits
		pcGrid.title.Text = ("PC에 저장한 아바타 (%d)"):format(#outfits)
		pcGrid.sub.Text = ""
		pcGrid.sub.Visible = false
		for i, o in outfits do
			local function getExtras()
				return o.extras
			end
			local menu = commonMenu(o.name, function()
				return Rig.deserialize(o.data)
			end, getExtras, o.rigType)
			table.insert(menu, { "folder", "플레이스에도 저장", function()
				saveTo("place", o.name, o.data, o.view, o.extras, o.rigType)
			end })
			table.insert(menu, { "trash-can", "삭제", function()
				Store.removeOutfit(i)
				renderSaved()
			end, "error" })
			avatarCard(pcGrid.grid, i, o.name, os.date("%Y-%m-%d", o.created or 0) .. (if o.rigType == "Custom" then " · 통째 저장" elseif o.extras then " · 커스텀 포함" else ""), function()
				return Rig.deserialize(o.data)
			end, menu, queue, o.view, getExtras)
		end
		plusCard(pcGrid.grid, 100000, "pc")

		-- place
		UI.clear(placeGrid.grid)
		local placed = Rig.placeOutfits()
		placeGrid.title.Text = ("플레이스 아바타 (%d)"):format(#placed)
		placeGrid.sub.Text = ("플레이스의 %s에 아바타가 저장됩니다."):format(Rig.placePath())
		for i, d in placed do
			local function getDesc()
				local c = d:Clone()
				local f = c:FindFirstChild("AS_Extras")
				if f then
					f:Destroy()
				end
				return c
			end
			local function getExtras()
				local f = d:FindFirstChild("AS_Extras")
				return if f then Rig.packExtras(f:GetChildren()) else nil
			end
			local placeRigType = d:GetAttribute("AS_RigType")
			local menu = commonMenu(d.Name, getDesc, getExtras, if placeRigType == "R6" or placeRigType == "R15" or placeRigType == "Custom" then placeRigType else nil)
			table.insert(menu, { "floppy-disk", "PC에도 저장", function()
				saveTo("pc", d.Name, Rig.serialize(d), nil, getExtras(), placeRigType)
			end })
			table.insert(menu, { "trash-can", "플레이스에서 삭제", function()
				Rig.removeFromPlace(d)
				renderSaved()
			end, "error" })
			local yaw = d:GetAttribute("AS_ViewYaw")
			avatarCard(placeGrid.grid, i, d.Name, "플레이스" .. (if placeRigType == "Custom" then " · 통째 저장" elseif d:FindFirstChild("AS_Extras") then " · 커스텀 포함" else ""), getDesc, menu, queue, if yaw then { yaw = yaw, pitch = d:GetAttribute("AS_ViewPitch"), zoom = d:GetAttribute("AS_ViewZoom") } else nil, getExtras)
		end
		plusCard(placeGrid.grid, 100000, "place")
		applySavedFilter()

		-- build the small previews one at a time
		task.spawn(function()
			for _, q in queue do
				if my ~= renderToken then
					return
				end
				local ok, model = pcall(Rig.previewModel, q.getDesc(), nil, nil, if q.getExtras then Rig.unpackExtras(q.getExtras()) else nil)
				if my ~= renderToken then
					if ok and model then
						model:Destroy()
					end
					return
				end
				if ok then
					q.pv.setModel(model)
					q.pv.setView(q.view)
				end
			end
		end)
	end

	renderSaved()
	ctx.onTabChanged(function(id)
		if id == "avatars" then
			renderSaved()
		end
	end)

	-- Avatars saved from another Studio window: a refresh button, plus a cheap
	-- check of the id list every few seconds while this page is on screen
	-- (only re-renders when the list actually changed).
	UI.iconButton(pcGrid.head, {
		icon = "arrow-spin-clockwise",
		size = 26,
		position = UDim2.new(1, 0, 0.5, 0),
		anchor = Vector2.new(1, 0.5),
		tooltip = "새로고침 (다른 스튜디오 창에서 저장한 아바타)",
		onClick = function()
			renderSaved()
		end,
	})
	local function onScreen(): boolean
		local p: Instance? = root
		while p do
			if p:IsA("GuiObject") and not p.Visible then
				return false
			end
			if p:IsA("LayerCollector") then
				return (p :: any).Enabled ~= false
			end
			p = p.Parent
		end
		return false
	end
	task.spawn(function()
		while root.Parent do
			task.wait(3)
			if root.Parent and onScreen() and table.concat(Store.outfitIds(), ",") ~= lastOutfitSig then
				renderSaved()
			end
		end
	end)

	return {
		root = root,
		refresh = renderSaved,
		destroy = function()
			root:Destroy()
		end,
	}
end

return Avatars
