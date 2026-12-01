-- Target rig tracking + HumanoidDescription editing.
local Players = game:GetService("Players")
local Selection = game:GetService("Selection")
local ChangeHistoryService = game:GetService("ChangeHistoryService")
local AssetService = game:GetService("AssetService")

local Util = require(script.Parent.Util)
local Catalog = require(script.Parent.Catalog)

local Rig = {}
Rig.changed = Util.Signal() -- target switched or its look changed
Rig.busyChanged = Util.Signal()
Rig.target = nil :: Model?
Rig.busy = false

-------------------------------------------------------------------------------
-- Asset type tables
-------------------------------------------------------------------------------
-- AvatarAssetType name -> AccessoryType name
local ACCESSORY = {
	Hat = "Hat",
	HairAccessory = "Hair",
	FaceAccessory = "Face",
	NeckAccessory = "Neck",
	ShoulderAccessory = "Shoulder",
	FrontAccessory = "Front",
	BackAccessory = "Back",
	WaistAccessory = "Waist",
	TShirtAccessory = "TShirt",
	ShirtAccessory = "Shirt",
	PantsAccessory = "Pants",
	JacketAccessory = "Jacket",
	SweaterAccessory = "Sweater",
	ShortsAccessory = "Shorts",
	LeftShoeAccessory = "LeftShoe",
	RightShoeAccessory = "RightShoe",
	DressSkirtAccessory = "DressSkirt",
	EyebrowAccessory = "Eyebrow",
	EyelashAccessory = "Eyelash",
}
local ACCESSORY_REVERSE = {}
for assetType, accType in ACCESSORY do
	ACCESSORY_REVERSE[accType] = assetType
end

local LAYERED = {
	TShirtAccessory = true,
	ShirtAccessory = true,
	PantsAccessory = true,
	JacketAccessory = true,
	SweaterAccessory = true,
	ShortsAccessory = true,
	LeftShoeAccessory = true,
	RightShoeAccessory = true,
	DressSkirtAccessory = true,
	EyebrowAccessory = true,
	EyelashAccessory = true,
}

-- AvatarAssetType name -> HumanoidDescription property
local PROPS = {
	Shirt = "Shirt",
	Pants = "Pants",
	TShirt = "GraphicTShirt",
	Face = "Face",
	Head = "Head",
	DynamicHead = "Head",
	Torso = "Torso",
	LeftArm = "LeftArm",
	RightArm = "RightArm",
	LeftLeg = "LeftLeg",
	RightLeg = "RightLeg",
	ClimbAnimation = "ClimbAnimation",
	FallAnimation = "FallAnimation",
	IdleAnimation = "IdleAnimation",
	JumpAnimation = "JumpAnimation",
	RunAnimation = "RunAnimation",
	SwimAnimation = "SwimAnimation",
	WalkAnimation = "WalkAnimation",
	MoodAnimation = "MoodAnimation",
}
local PROP_TO_TYPE = {
	Shirt = "Shirt",
	Pants = "Pants",
	GraphicTShirt = "TShirt",
	Face = "Face",
	Head = "Head",
	Torso = "Torso",
	LeftArm = "LeftArm",
	RightArm = "RightArm",
	LeftLeg = "LeftLeg",
	RightLeg = "RightLeg",
	ClimbAnimation = "ClimbAnimation",
	FallAnimation = "FallAnimation",
	IdleAnimation = "IdleAnimation",
	JumpAnimation = "JumpAnimation",
	RunAnimation = "RunAnimation",
	SwimAnimation = "SwimAnimation",
	WalkAnimation = "WalkAnimation",
	MoodAnimation = "MoodAnimation",
}

Rig.TYPE_LABEL = {
	Hat = "모자",
	HairAccessory = "헤어",
	FaceAccessory = "얼굴 악세",
	NeckAccessory = "목",
	ShoulderAccessory = "어깨",
	FrontAccessory = "앞",
	BackAccessory = "등",
	WaistAccessory = "허리",
	TShirtAccessory = "티셔츠 3D",
	ShirtAccessory = "셔츠 3D",
	PantsAccessory = "바지 3D",
	JacketAccessory = "재킷",
	SweaterAccessory = "스웨터",
	ShortsAccessory = "반바지",
	LeftShoeAccessory = "왼신발",
	RightShoeAccessory = "오른신발",
	DressSkirtAccessory = "드레스·치마",
	EyebrowAccessory = "눈썹",
	EyelashAccessory = "속눈썹",
	Shirt = "셔츠",
	Pants = "바지",
	TShirt = "티셔츠",
	Face = "얼굴",
	Head = "머리",
	DynamicHead = "머리",
	Torso = "몸통",
	LeftArm = "왼팔",
	RightArm = "오른팔",
	LeftLeg = "왼다리",
	RightLeg = "오른다리",
	ClimbAnimation = "애니(오르기)",
	FallAnimation = "애니(낙하)",
	IdleAnimation = "애니(대기)",
	JumpAnimation = "애니(점프)",
	RunAnimation = "애니(달리기)",
	SwimAnimation = "애니(수영)",
	WalkAnimation = "애니(걷기)",
	MoodAnimation = "애니(표정)",
}

Rig.BODY_PARTS = {
	{ "HeadColor", "머리" },
	{ "TorsoColor", "몸통" },
	{ "LeftArmColor", "왼팔" },
	{ "RightArmColor", "오른팔" },
	{ "LeftLegColor", "왼다리" },
	{ "RightLegColor", "오른다리" },
}

-- prop, label, free min, free max, Roblox min, Roblox max
Rig.SCALES = {
	{ "HeightScale", "키", 0.5, 2, 0.9, 1.05 },
	{ "WidthScale", "너비", 0.5, 2, 0.7, 1 },
	{ "DepthScale", "깊이", 0.5, 2, 0.7, 1 },
	{ "HeadScale", "머리 크기", 0.5, 2, 0.95, 1 },
	{ "BodyTypeScale", "체형 (클래식 ↔ Rthro)", 0, 1, 0, 1 },
	{ "ProportionScale", "비율 (넓게 ↔ 슬림)", 0, 1, 0, 1 },
}

Rig.SCALE_PRESETS = {
	{ "기본", { HeightScale = 1, WidthScale = 1, DepthScale = 1, HeadScale = 1, BodyTypeScale = 0.3, ProportionScale = 1 } },
	{ "클래식", { HeightScale = 1, WidthScale = 1, DepthScale = 1, HeadScale = 1, BodyTypeScale = 0, ProportionScale = 0 } },
	{ "슬림", { HeightScale = 1.05, WidthScale = 0.75, DepthScale = 0.75, HeadScale = 0.95, BodyTypeScale = 0.3, ProportionScale = 1 } },
	{ "Rthro", { HeightScale = 1.05, WidthScale = 1, DepthScale = 1, HeadScale = 1, BodyTypeScale = 1, ProportionScale = 0.5 } },
}

-------------------------------------------------------------------------------
-- Outfits stored in the place (shared with the team, travels with the file)
-------------------------------------------------------------------------------
-- Where place outfits live. The path is stored as an attribute on ServerStorage,
-- so it is saved with the place and shared with everyone editing it.
local PATH_ATTRIBUTE = "AvatarStudio_OutfitPath"
Rig.DEFAULT_PLACE_PATH = "ServerStorage/AvatarStudio_Outfits"

function Rig.placePath(): string
	local p = game:GetService("ServerStorage"):GetAttribute(PATH_ATTRIBUTE)
	return if type(p) == "string" and p ~= "" then p else Rig.DEFAULT_PLACE_PATH
end

function Rig.setPlacePath(path: string)
	path = path:gsub("^%s+", ""):gsub("%s+$", ""):gsub("%.", "/")
	local recording = ChangeHistoryService:TryBeginRecording("Set avatar folder path")
	game:GetService("ServerStorage"):SetAttribute(PATH_ATTRIBUTE, if path == Rig.DEFAULT_PLACE_PATH then nil else path)
	if recording then
		ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
	end
end

-- Resolve "Service/Folder/Sub" (creating folders when asked).
function Rig.placeFolder(create: boolean?): Instance?
	local parts = string.split(Rig.placePath(), "/")
	local ok, node = pcall(game.GetService, game, parts[1])
	if not ok or not node then
		node = game:FindFirstChild(parts[1])
	end
	if not node then
		return nil
	end
	for i = 2, #parts do
		if parts[i] ~= "" then
			local nextNode = node:FindFirstChild(parts[i])
			if not nextNode then
				if not create then
					return nil
				end
				nextNode = Instance.new("Folder")
				nextNode.Name = parts[i]
				nextNode.Parent = node
			end
			node = nextNode
		end
	end
	return node
end

function Rig.placeOutfits(): { HumanoidDescription }
	local folder = Rig.placeFolder(false)
	local out = {}
	if folder then
		for _, d in folder:GetChildren() do
			if d:IsA("HumanoidDescription") then
				table.insert(out, d)
			end
		end
	end
	return out
end

function Rig.saveToPlace(name: string, desc: HumanoidDescription): HumanoidDescription?
	local recording = ChangeHistoryService:TryBeginRecording("Save avatar to place")
	local folder = Rig.placeFolder(true)
	local copy
	if folder then
		copy = desc:Clone()
		copy.Name = name
		copy.Parent = folder
	end
	if recording then
		ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
	end
	return copy
end

function Rig.removeFromPlace(desc: HumanoidDescription)
	local recording = ChangeHistoryService:TryBeginRecording("Remove place avatar")
	desc.Parent = nil
	if recording then
		ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
	end
end

Rig.DEFAULT_SKIN = Color3.fromRGB(163, 162, 165) -- Medium stone grey dummy

-------------------------------------------------------------------------------
-- Wear limits (from AvatarEditorService avatar rules; Studio itself doesn't enforce them)
-------------------------------------------------------------------------------
Rig.bypassLimits = false
local limits = { Hat = 3 }
local limitsLoaded = false

function Rig.loadLimits()
	if limitsLoaded then
		return
	end
	limitsLoaded = true
	task.spawn(function()
		local AvatarEditorService = game:GetService("AvatarEditorService")
		local ok, rules = pcall(function()
			return AvatarEditorService:GetAvatarRulesAsync()
		end)
		if not ok then
			ok, rules = pcall(function()
				return AvatarEditorService:GetAvatarRules()
			end)
		end
		if ok and rules and rules.WearableAssetTypes then
			for _, t in rules.WearableAssetTypes do
				local key = tostring(t.Name or ""):gsub("[%s%-]", "")
				if t.MaxNumber then
					limits[key] = t.MaxNumber
				end
			end
		end
		if ok and rules and rules.AccessoryRefinementLowerBounds then
			Rig.refineLower = rules.AccessoryRefinementLowerBounds
			Rig.refineUpper = rules.AccessoryRefinementUpperBounds
		end
	end)
end

-- Accessory refinement (position / rotation / scale) bounds for an asset type.
-- Returns nil when Roblox doesn't allow adjusting that type (unless bypassing).
local FREE_BOUNDS = {
	lo = { pos = Vector3.new(-2, -2, -2), rot = Vector3.new(-180, -180, -180), scale = Vector3.new(0.2, 0.2, 0.2) },
	hi = { pos = Vector3.new(2, 2, 2), rot = Vector3.new(180, 180, 180), scale = Vector3.new(3, 3, 3) },
}
Rig.refineFree = false -- accessory adjust: ignore Roblox's ±0.25 / ±30° / 0.8–1.2 limits
function Rig.refineBounds(assetType: string)
	if Rig.bypassLimits or Rig.refineFree then
		return FREE_BOUNDS
	end
	local lo = Rig.refineLower and Rig.refineLower[assetType]
	local hi = Rig.refineUpper and Rig.refineUpper[assetType]
	if not lo or not hi then
		return nil
	end
	return {
		lo = {
			pos = Vector3.new(lo.Position.XPosition, lo.Position.YPosition, lo.Position.ZPosition),
			rot = Vector3.new(lo.Rotation.XRotation, lo.Rotation.YRotation, lo.Rotation.ZRotation),
			scale = Vector3.new(lo.Scale.XScale, lo.Scale.YScale, lo.Scale.ZScale),
		},
		hi = {
			pos = Vector3.new(hi.Position.XPosition, hi.Position.YPosition, hi.Position.ZPosition),
			rot = Vector3.new(hi.Rotation.XRotation, hi.Rotation.YRotation, hi.Rotation.ZRotation),
			scale = Vector3.new(hi.Scale.XScale, hi.Scale.YScale, hi.Scale.ZScale),
		},
	}
end

Rig.ACCESSORY_REVERSE = ACCESSORY_REVERSE
Rig.LAYERED = LAYERED

function Rig.limitFor(assetType: string): number
	return math.max(1, limits[assetType] or 1)
end

function Rig.isSupported(item): boolean
	if item.ItemType == "Bundle" then
		return true
	end
	return item.AssetType ~= nil and (ACCESSORY[item.AssetType] ~= nil or PROPS[item.AssetType] ~= nil or item.AssetType == "Gear")
end

-------------------------------------------------------------------------------
-- Target tracking
-------------------------------------------------------------------------------
local function rigFrom(inst: Instance?): Model?
	while inst and inst ~= game do
		if inst:IsA("Model") and inst:FindFirstChildOfClass("Humanoid") then
			return inst
		end
		inst = inst.Parent
	end
	return nil
end

-- Changes made outside the plugin (a Team Create collaborator, a script, the
-- Properties panel, another plugin) must refresh the UI too. Our own edits fire
-- Rig.changed themselves, so events right after one of those are ignored.
local watchConns = {}
local lastOwnFire = 0
local externalQueued = false
Rig.changed:Connect(function()
	lastOwnFire = os.clock()
end)
local function externalChange()
	if Rig.busy or externalQueued or os.clock() - lastOwnFire < 0.5 then
		return
	end
	externalQueued = true
	task.delay(0.25, function()
		externalQueued = false
		if not Rig.busy and os.clock() - lastOwnFire >= 0.5 then
			Rig.changed:Fire()
		end
	end)
end
local rewatch
local function isLook(c: Instance): boolean
	return c:IsA("Accessory") or c:IsA("Tool") or c:IsA("Clothing") or c:IsA("ShirtGraphic") or c:IsA("BodyColors") or c:IsA("Humanoid")
end
function rewatch()
	for _, c in watchConns do
		c:Disconnect()
	end
	table.clear(watchConns)
	for _, m in Rig.allTargets() do
		table.insert(watchConns, m.ChildAdded:Connect(function(c)
			if isLook(c) then
				externalChange()
			end
		end))
		table.insert(watchConns, m.ChildRemoved:Connect(function(c)
			if isLook(c) then
				externalChange()
			end
		end))
		local h = m:FindFirstChildOfClass("Humanoid")
		if h then
			table.insert(watchConns, h:GetPropertyChangedSignal("RigType"):Connect(externalChange))
			table.insert(watchConns, h.ChildAdded:Connect(function(c)
				if c:IsA("HumanoidDescription") then
					task.defer(rewatch)
					externalChange()
				end
			end))
			table.insert(watchConns, h.ChildRemoved:Connect(function(c)
				if c:IsA("HumanoidDescription") then
					externalChange()
				end
			end))
			local d = h:FindFirstChildOfClass("HumanoidDescription")
			if d then
				table.insert(watchConns, d.Changed:Connect(externalChange))
				table.insert(watchConns, d.ChildAdded:Connect(externalChange))
				table.insert(watchConns, d.ChildRemoved:Connect(externalChange))
				for _, a in d:GetChildren() do
					table.insert(watchConns, a.Changed:Connect(externalChange))
				end
			end
		end
	end
end

local ancestryConn
function Rig.setTarget(model: Model?)
	if ancestryConn then
		ancestryConn:Disconnect()
		ancestryConn = nil
	end
	Rig.target = model
	if model then
		ancestryConn = model.AncestryChanged:Connect(function(_, parent)
			if parent == nil and Rig.target == model then
				Rig.setTarget(nil)
			end
		end)
	end
	rewatch()
	Rig.changed:Fire()
end

function Rig.humanoid(): Humanoid?
	return Rig.target and Rig.target:FindFirstChildOfClass("Humanoid")
end

function Rig.rigType(): string
	local h = Rig.humanoid()
	return if h and h.RigType == Enum.HumanoidRigType.R6 then "R6" else "R15"
end

function Rig.hasDescription(): boolean
	local h = Rig.humanoid()
	return h ~= nil and h:FindFirstChildOfClass("HumanoidDescription") ~= nil
end

-- A fresh copy of the target's current description (or nil).
function Rig.description(): HumanoidDescription?
	local h = Rig.humanoid()
	if not h then
		return nil
	end
	local d = h:FindFirstChildOfClass("HumanoidDescription")
	if d then
		return d:Clone()
	end
	local ok, applied = pcall(h.GetAppliedDescription, h)
	return if ok then applied else nil
end

-- Every rig in the selection. The main target (editor, emotes, cards) is the first
-- one; the others join catalog wear / take-off (Rig.editAll).
Rig.targets = {} :: { Model }
local MAX_TARGETS = 30

function Rig.allTargets(): { Model }
	local out = {}
	if Rig.target and Rig.target:IsDescendantOf(game) then
		table.insert(out, Rig.target)
	end
	for _, m in Rig.targets do
		if m ~= Rig.target and m:IsDescendantOf(game) and m:FindFirstChildOfClass("Humanoid") then
			table.insert(out, m)
		end
	end
	return out
end

local function syncSelection()
	local found, seen = {}, {}
	local function add(m: Model)
		if not seen[m] and #found < MAX_TARGETS then
			seen[m] = true
			table.insert(found, m)
		end
	end
	for _, inst in Selection:Get() do
		-- the nearest rig going up: a part / accessory inside a rig, or a rig
		-- nested in another rig, picks the innermost one
		local m = rigFrom(inst)
		if m then
			add(m)
		elseif (inst:IsA("Folder") or inst:IsA("Model")) and inst.Parent then
			-- a folder / group of rigs (direct children only, so selecting a big
			-- map model doesn't sweep up every NPC inside it)
			for _, c in inst:GetChildren() do
				if c:IsA("Model") and c:FindFirstChildOfClass("Humanoid") then
					add(c)
				end
			end
		end
	end
	if #found == 0 then
		return -- keep the last target when the selection moves elsewhere
	end
	local same = #found == #Rig.targets
	if same then
		for i, m in found do
			if Rig.targets[i] ~= m then
				same = false
				break
			end
		end
	end
	local keep = Rig.target ~= nil and seen[Rig.target] == true
	Rig.targets = found
	if not keep then
		Rig.setTarget(found[1])
	elseif not same then
		rewatch()
		Rig.changed:Fire()
	end
end

local connections = {}
function Rig.init()
	table.insert(connections, Selection.SelectionChanged:Connect(syncSelection))
	table.insert(
		connections,
		ChangeHistoryService.OnUndo:Connect(function()
			Rig.changed:Fire()
		end)
	)
	table.insert(
		connections,
		ChangeHistoryService.OnRedo:Connect(function()
			Rig.changed:Fire()
		end)
	)
	syncSelection()
end

function Rig.destroy()
	for _, c in connections do
		c:Disconnect()
	end
	table.clear(connections)
	Rig.destroyBuildWorld()
end

-------------------------------------------------------------------------------
-- Applying (one undo step per apply, applies are coalesced while busy)
-------------------------------------------------------------------------------
local pending = nil
local forceReset = false
local applyCore -- defined below Rig.apply
local putExtras -- defined with the custom accessories below
local CUSTOM_ATTR = "AS_Custom"
Rig.CUSTOM_ATTR = CUSTOM_ATTR
local working: HumanoidDescription? = nil -- latest intended look while applies are in flight

-- Current look including edits that are still being applied.
function Rig.currentDescription(): HumanoidDescription?
	if Rig.busy and working then
		return working:Clone()
	end
	return Rig.description()
end

local function setBusy(v: boolean)
	Rig.busy = v
	Rig.busyChanged:Fire(v)
end

-- extras: custom accessories / tools to put on in the same undo step
-- (replacing the rig's current ones), e.g. when applying a saved avatar.
function Rig.apply(desc: HumanoidDescription, label: string?, extras: { Instance }?): (boolean, string?)
	local model = Rig.target
	local h = Rig.humanoid()
	if not model or not h then
		return false, "대상 리그가 없음 (Humanoid 있는 모델을 선택)"
	end
	working = desc:Clone()
	if Rig.busy then
		pending = { desc = desc, label = label, model = model, extras = extras }
		Rig.changed:Fire()
		return true
	end
	setBusy(true)
	local recording = ChangeHistoryService:TryBeginRecording(label or "Avatar Studio")
	-- pcall: an error here must not leave the recording open or busy stuck forever
	local okCore, ok, err = pcall(applyCore, model, h, desc, forceReset)
	if not okCore then
		ok, err = false, ok
	end
	if ok and extras then
		pcall(putExtras, model, extras, true)
	end
	forceReset = false
	if recording then
		ChangeHistoryService:FinishRecording(
			recording,
			if ok then Enum.FinishRecordingOperation.Commit else Enum.FinishRecordingOperation.Cancel
		)
	end
	local p = pending
	pending = nil
	if p and p.model == Rig.target then
		-- apply the newest queued look right away (stay busy so edits keep stacking)
		Rig.busy = false
		task.spawn(Rig.apply, p.desc, p.label, p.extras)
		return ok, if ok then nil else tostring(err)
	end
	working = nil
	setBusy(false)
	Rig.changed:Fire()
	return ok, if ok then nil else tostring(err)
end

-- Applies desc to one rig keeping its position. No undo recording, no busy state.
function applyCore(model: Model, h: Humanoid, desc: HumanoidDescription, reset: boolean): (boolean, any)
	local bottom = Util.bodyBottom(model)
	local pivot = model:GetPivot()
	-- rigs nested inside this one stay where they are while it re-grounds
	local nested = {}
	for _, m in Util.nestedRigs(model) do
		nested[m] = m:GetPivot()
	end
	-- Plain ApplyDescription only touches what the description owns, so custom /
	-- pre-existing accessories, tools and other parts stay. If catalog items
	-- linger afterwards (can happen after a place reload), fall back to a reset
	-- apply and re-attach the custom accessories ourselves.
	local customs = Rig.customAccessories(model)
	local backups = {}
	for _, a in customs do
		local okC, c = pcall(a.Clone, a)
		if okC and c then
			c:SetAttribute(CUSTOM_ATTR, true)
			backups[a] = c
		end
	end
	local oldDesc = h:FindFirstChildOfClass("HumanoidDescription")
	local oldCount = if oldDesc then #oldDesc:GetAccessories(true) else 0
	local before = #h:GetAccessories()
	local ok, err = true, nil
	if not reset then
		ok, err = pcall(function()
			h:ApplyDescriptionAsync(desc)
		end)
	end
	local expected = before - oldCount + #desc:GetAccessories(true)
	if reset or not ok or #h:GetAccessories() > expected then
		ok, err = pcall(function()
			h:ApplyDescriptionResetAsync(desc)
		end)
		if ok then
			for original, copy in backups do
				if original.Parent ~= model then
					pcall(h.AddAccessory, h, copy)
				end
			end
		end
	end
	if ok and model.Parent then
		Util.unlock(model)
		model:PivotTo(pivot)
		if bottom then
			Util.setBottom(model, bottom)
		end
		for m, cf in nested do
			if m:IsDescendantOf(model) then
				m:PivotTo(cf)
			end
		end
	end
	return ok, err
end

-- Description of any rig (copy), like Rig.description() for the main target.
function Rig.descriptionOf(model: Model): HumanoidDescription?
	local h = model:FindFirstChildOfClass("Humanoid")
	if not h then
		return nil
	end
	if model == Rig.target then
		return Rig.currentDescription()
	end
	local d = h:FindFirstChildOfClass("HumanoidDescription")
	if d then
		return d:Clone()
	end
	local ok, applied = pcall(h.GetAppliedDescription, h)
	return if ok then applied else nil
end

-- Same mutation on every selected rig, as one undo step. Falls back to Rig.edit
-- when only one rig is selected. Returns (ok, err, appliedCount).
function Rig.editAll(label: string, mutate: (HumanoidDescription, Model) -> ()): (boolean, string?, number)
	local list = Rig.allTargets()
	if #list <= 1 then
		local ok, err = Rig.edit(label, function(d)
			mutate(d, Rig.target :: Model)
		end)
		return ok, err, if ok then 1 else 0
	end
	local t0 = os.clock()
	while Rig.busy and os.clock() - t0 < 15 do
		task.wait(0.05)
	end
	setBusy(true)
	local recording = ChangeHistoryService:TryBeginRecording(label)
	local applied, lastErr = 0, nil
	for _, model in list do
		local h = model:FindFirstChildOfClass("Humanoid")
		local desc = Rig.descriptionOf(model)
		if h and desc then
			local okM, errM = pcall(mutate, desc, model)
			if okM then
				local okCore, ok, err = pcall(applyCore, model, h, desc, false)
				if not okCore then
					ok, err = false, ok
				end
				if ok then
					applied += 1
				else
					lastErr = tostring(err)
				end
			else
				lastErr = tostring(errM)
			end
		end
	end
	if recording then
		ChangeHistoryService:FinishRecording(
			recording,
			if applied > 0 then Enum.FinishRecordingOperation.Commit else Enum.FinishRecordingOperation.Cancel
		)
	end
	working = nil
	setBusy(false)
	Rig.changed:Fire()
	return applied > 0, lastErr, applied
end

-- Clean rebuild from the description (custom accessories are re-attached).
function Rig.applyReset(desc: HumanoidDescription, label: string?)
	forceReset = true
	return Rig.apply(desc, label)
end

-- Clone description, run mutate(desc), apply.
function Rig.edit(label: string, mutate: (HumanoidDescription) -> ()): (boolean, string?)
	local desc = Rig.currentDescription()
	if not desc then
		return false, "대상 리그가 없음"
	end
	local ok, err = pcall(mutate, desc)
	if not ok then
		return false, tostring(err)
	end
	return Rig.apply(desc, label)
end

-------------------------------------------------------------------------------
-- Equip logic
-------------------------------------------------------------------------------
local function accessoryIndex(list, id: number)
	for i, a in list do
		if a.AssetId == id then
			return i
		end
	end
	return nil
end

function Rig.isAssetEquipped(desc: HumanoidDescription, id: number, assetType: string?): boolean
	local prop = assetType and PROPS[assetType]
	if prop then
		return tonumber(desc[prop]) == id
	end
	return accessoryIndex(desc:GetAccessories(true), id) ~= nil
end

-- Set of every asset id the description wears.
function Rig.equippedSet(desc: HumanoidDescription?): { [number]: boolean }
	local set = {}
	if not desc then
		return set
	end
	for prop in PROP_TO_TYPE do
		local v = tonumber(desc[prop])
		if v and v ~= 0 then
			set[v] = true
		end
	end
	for _, a in desc:GetAccessories(true) do
		set[a.AssetId] = true
	end
	return set
end

-- equip = true/false/nil(toggle). Returns new equipped state.
function Rig.setAsset(desc: HumanoidDescription, id: number, assetType: string, equip: boolean?): boolean
	local prop = PROPS[assetType]
	if prop then
		local isOn = tonumber(desc[prop]) == id
		local want = if equip == nil then not isOn else equip
		if want then
			desc[prop] = id
		elseif isOn then
			desc[prop] = 0
		end
		return want
	end

	local accType = ACCESSORY[assetType]
	if not accType then
		error(("지원 안 되는 아이템 타입: %s"):format(tostring(assetType)))
	end
	local list = desc:GetAccessories(true)
	local index = accessoryIndex(list, id)
	local want = if equip == nil then index == nil else equip
	if want and not index then
		-- Roblox wear limits (e.g. 3 hats, 1 hair): drop the oldest of that type
		if not Rig.bypassLimits then
			local max = Rig.limitFor(assetType)
			local same = {}
			for i, a in list do
				if a.AccessoryType.Name == accType then
					table.insert(same, i)
				end
			end
			for k = #same - max + 1, 1, -1 do
				if k >= 1 then
					table.remove(list, same[k])
				end
			end
		end
		local layered = LAYERED[assetType] == true
		local order
		if layered then
			order = 0
			for _, a in list do
				if a.IsLayered and a.Order then
					order = math.max(order, a.Order + 1)
				end
			end
		end
		table.insert(list, {
			AssetId = id,
			AccessoryType = Enum.AccessoryType[accType],
			IsLayered = layered,
			Order = order,
			Puffiness = if layered then 1 else nil,
		})
		desc:SetAccessories(list, true)
	elseif not want and index then
		table.remove(list, index)
		desc:SetAccessories(list, true)
	end
	return want
end

local bundleCache = {}

-- {name, assets = {{id, assetType}}}
function Rig.bundleInfo(bundleId: number)
	if bundleCache[bundleId] then
		return bundleCache[bundleId]
	end
	local details = Util.retry(AssetService.GetBundleDetailsAsync, AssetService, bundleId)
	local ids = {}
	for _, item in details.Items do
		if item.Type == "Asset" then
			table.insert(ids, item.Id)
		end
	end
	local detailMap, failed = Catalog.assetDetails(ids)
	local info = { name = details.Name, assets = {} }
	for _, id in ids do
		local d = detailMap[id]
		if d and d.AssetType and (PROPS[d.AssetType] or ACCESSORY[d.AssetType]) then
			table.insert(info.assets, { id = id, assetType = d.AssetType })
		end
	end
	if not failed then
		bundleCache[bundleId] = info -- don't cache a half-empty result from a rate-limited lookup
	end
	return info
end

-- Hidden world for assembling preview models (see Rig.previewModel).
local buildGui: ScreenGui? = nil
function Rig.buildWorld(): WorldModel
	if not buildGui or not buildGui.Parent then
		local sg = Instance.new("ScreenGui")
		sg.Name = "AvatarStudio_Build"
		sg.Enabled = false
		local vp = Instance.new("ViewportFrame")
		vp.Parent = sg
		local wm = Instance.new("WorldModel")
		wm.Parent = vp
		sg.Parent = game:GetService("CoreGui")
		buildGui = sg
	end
	return (buildGui :: ScreenGui):FindFirstChildOfClass("ViewportFrame"):FindFirstChildOfClass("WorldModel") :: WorldModel
end

function Rig.destroyBuildWorld()
	if buildGui then
		buildGui:Destroy()
		buildGui = nil
	end
end

-- Put a tool in the rig's right hand without Humanoid:EquipTool (which does
-- nothing outside Workspace, e.g. in the preview's hidden world): every part of
-- the tool is moved so the handle sits in the grip, and a RightGrip weld is
-- added like a real equip.
local function holdTool(model: Model, tool: Tool)
	local handle = tool:FindFirstChild("Handle")
	local hand = model:FindFirstChild("RightHand") or model:FindFirstChild("Right Arm")
	if not (handle and handle:IsA("BasePart") and hand and hand:IsA("BasePart")) then
		return
	end
	if model:FindFirstChild("RightGrip", true) then
		return -- already equipped
	end
	local gripAtt = hand:FindFirstChild("RightGripAttachment")
	local c0 = if gripAtt and gripAtt:IsA("Attachment") then gripAtt.CFrame else CFrame.new(0, -1, 0, 1, 0, -0, 0, 0, 1, 0, -1, 0)
	local target = hand.CFrame * c0 * tool.Grip:Inverse()
	local delta = target * handle.CFrame:Inverse()
	for _, p in tool:GetDescendants() do
		if p:IsA("BasePart") then
			p.CFrame = delta * p.CFrame
		end
	end
	local weld = Instance.new("Weld")
	weld.Name = "RightGrip"
	weld.Part0 = hand
	weld.Part1 = handle
	weld.C0 = c0
	weld.C1 = tool.Grip
	weld.Parent = hand
end

-- Model of baseDesc wearing item (for previews). Not parented.
function Rig.previewModel(baseDesc: HumanoidDescription, item, rigType: string?, extras: { Instance }?): Model
	-- whole-model save (non-standard rig): show the real body
	local body = Rig.bodyOf(extras)
	if body then
		return Rig.bodyCopy(body)
	end
	local desc = baseDesc:Clone()
	if item and item.AssetType == "Gear" then
		local tool = Rig.loadGear(item.Id)
		if tool then
			extras = table.clone(extras or {})
			table.insert(extras :: { Instance }, tool)
		end
		item = nil
	end
	if item then
		local bypass = Rig.bypassLimits
		Rig.bypassLimits = false
		pcall(function()
			if item.ItemType == "Bundle" then
				Rig.setBundle(desc, item.Id, true)
			else
				Rig.setAsset(desc, item.Id, item.AssetType, true)
			end
		end)
		Rig.bypassLimits = bypass
	end
	local model = Players:CreateHumanoidModelFromDescriptionAsync(desc, if rigType == "R6" then Enum.HumanoidRigType.R6 else Enum.HumanoidRigType.R15)
	-- Accessories (layered clothing especially) only get attached once the rig
	-- is in a world, so assemble it for a frame in a WorldModel under CoreGui:
	-- outside undo history and Explorer. (It used to be the workspace camera
	-- inside a cancelled recording; that recording blocked real edits made in
	-- the same moment from being recorded, and Explorer flickered.)
	model:PivotTo(CFrame.new(0, -10000, 0))
	local hrp = model:FindFirstChild("HumanoidRootPart") :: BasePart?
	if hrp then
		hrp.Anchored = true
	end
	local okBuild, assembledOrErr = pcall(function()
		model.Parent = Rig.buildWorld()
		if extras and #extras > 0 then
			local humanoid = model:FindFirstChildOfClass("Humanoid")
			for _, inst in extras do
				local copy = inst:Clone()
				if copy:IsA("Accessory") and humanoid then
					pcall(humanoid.AddAccessory, humanoid, copy)
				elseif copy:IsA("Tool") and humanoid then
					copy.Parent = model
					pcall(humanoid.EquipTool, humanoid, copy)
					holdTool(model, copy)
				end
			end
		end
		task.wait()
		return model:Clone()
	end)
	model:Destroy()
	if not okBuild then
		error(assembledOrErr, 0)
	end
	return assembledOrErr
end

-- Insert the raw catalog asset (accessory, clothing, ...) in front of the camera.
function Rig.insertAsset(id: number): (Instance?, string?)
	local ok, objs = pcall(function()
		return game:GetObjects("rbxassetid://" .. id)
	end)
	if not ok or not objs or #objs == 0 then
		local ok2, model = pcall(function()
			return game:GetService("InsertService"):LoadAsset(id)
		end)
		if not ok2 then
			return nil, tostring(if ok then model else objs)
		end
		objs = { model }
	end
	local recording = ChangeHistoryService:TryBeginRecording("Insert catalog item")
	local spot = Util.spotInFront()
	local inserted = {}
	for _, o in objs do
		for _, d in o:GetDescendants() do
			if d:IsA("LuaSourceContainer") then
				d:Destroy()
			end
		end
		o.Parent = workspace
		if o:IsA("Accessory") then
			local handle = o:FindFirstChild("Handle")
			if handle and handle:IsA("BasePart") then
				handle.Anchored = true
				handle.CFrame = spot + Vector3.new(0, handle.Size.Y / 2 + 0.5, 0)
			end
		elseif o:IsA("Model") then
			pcall(function()
				o:PivotTo(spot + Vector3.new(0, 2, 0))
			end)
		end
		table.insert(inserted, o)
	end
	if recording then
		ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
	end
	Selection:Set(inserted)
	return inserted[1]
end

function Rig.cachedBundleInfo(bundleId: number)
	return bundleCache[bundleId]
end

function Rig.isBundleEquipped(desc: HumanoidDescription, info): boolean
	if #info.assets == 0 then
		return false
	end
	for _, a in info.assets do
		if not Rig.isAssetEquipped(desc, a.id, a.assetType) then
			return false
		end
	end
	return true
end

function Rig.setBundle(desc: HumanoidDescription, bundleId: number, equip: boolean?): boolean
	local info = Rig.bundleInfo(bundleId)
	if #info.assets == 0 then
		error("이 번들엔 착용할 수 있는 에셋이 없음")
	end
	local want = if equip == nil then not Rig.isBundleEquipped(desc, info) else equip
	for _, a in info.assets do
		Rig.setAsset(desc, a.id, a.assetType, want)
	end
	return want
end

-- Toggle a catalog item on the target. Returns (ok, equippedNow | err)
function Rig.toggleItem(item): (boolean, any)
	local nowOn
	local ok, err = Rig.edit((if item.ItemType == "Bundle" then "Toggle bundle " else "Toggle item ") .. item.Id, function(desc)
		if item.ItemType == "Bundle" then
			nowOn = Rig.setBundle(desc, item.Id)
		else
			nowOn = Rig.setAsset(desc, item.Id, item.AssetType)
		end
	end)
	if not ok then
		return false, err
	end
	return true, nowOn
end

-------------------------------------------------------------------------------
-- Gear: catalog tools. Not part of a HumanoidDescription, so it's a Tool put in
-- the rig (marked with its asset id) and held like any tool. One at a time.
-------------------------------------------------------------------------------
local function record(label: string, fn: () -> ())
	local recording = ChangeHistoryService:TryBeginRecording(label)
	local ok, err = pcall(fn)
	if recording then
		ChangeHistoryService:FinishRecording(recording, if ok then Enum.FinishRecordingOperation.Commit else Enum.FinishRecordingOperation.Cancel)
	end
	return ok, err
end

local GEAR_ATTR = "AS_Gear"
Rig.GEAR_ATTR = GEAR_ATTR
local gearCache = {}

-- A fresh copy of the gear's Tool. Gear is made by Roblox only, so its scripts
-- are kept (they only run in play tests).
function Rig.loadGear(id: number): (Tool?, string?)
	if not gearCache[id] then
		local ok, objs = pcall(function()
			return game:GetObjects("rbxassetid://" .. id)
		end)
		if not ok or type(objs) ~= "table" then
			local ok2, model = pcall(function()
				return game:GetService("InsertService"):LoadAsset(id)
			end)
			if not ok2 then
				return nil, tostring(objs)
			end
			objs = model:GetChildren()
		end
		for _, o in objs do
			if o:IsA("Tool") then
				gearCache[id] = o
				break
			end
		end
		if not gearCache[id] then
			return nil, "기어에서 Tool을 찾지 못함"
		end
	end
	local tool = gearCache[id]:Clone()
	tool:SetAttribute(GEAR_ATTR, id)
	tool:SetAttribute(CUSTOM_ATTR, true)
	for _, d in tool:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = false
			d.Locked = false
		end
	end
	return tool
end

-- { [gearId] = Tool } on a rig
function Rig.gearOf(model: Model?): { [number]: Tool }
	local out = {}
	for _, t in Rig.tools(model) do
		local id = t:GetAttribute(GEAR_ATTR)
		if type(id) == "number" then
			out[id] = t
		end
	end
	return out
end

-- Wear / take off gear on every selected rig, one undo step.
-- want = nil toggles (based on the main target). Returns (ok, nowOn | err, rigCount)
function Rig.setGearAll(id: number, want: boolean?): (boolean, any, number)
	local list = Rig.allTargets()
	if #list == 0 then
		return false, "대상 리그가 없음", 0
	end
	if want == nil then
		want = Rig.gearOf(list[1])[id] == nil
	end
	local template, err
	if want then
		template, err = Rig.loadGear(id)
		if not template then
			return false, err, 0
		end
	end
	local n = 0
	local ok, recErr = record(if want then "Wear gear" else "Remove gear", function()
		for _, model in list do
			local humanoid = model:FindFirstChildOfClass("Humanoid")
			local worn = Rig.gearOf(model)
			if want then
				-- a rig holds one tool: swap out other gear
				for gid, t in worn do
					if gid ~= id then
						t.Parent = nil
					end
				end
				if not worn[id] and humanoid then
					local copy = (template :: Tool):Clone()
					copy.Parent = model
					pcall(humanoid.EquipTool, humanoid, copy)
				end
				n += 1
			elseif worn[id] then
				worn[id].Parent = nil
				n += 1
			end
		end
	end)
	if template then
		template:Destroy()
	end
	Rig.changed:Fire()
	if not ok then
		return false, tostring(recErr), 0
	end
	return true, want, n
end

-- Everything currently worn: {id, assetType}. With model, its gear too.
function Rig.wearing(desc: HumanoidDescription?, model: Model?): { { id: number, assetType: string } }
	local out = {}
	for id in Rig.gearOf(model) do
		table.insert(out, { id = id, assetType = "Gear" })
	end
	if not desc then
		return out
	end
	for _, a in desc:GetAccessories(true) do
		table.insert(out, { id = a.AssetId, assetType = ACCESSORY_REVERSE[a.AccessoryType.Name] or "Hat" })
	end
	for prop, assetType in PROP_TO_TYPE do
		local v = tonumber(desc[prop])
		if v and v ~= 0 then
			table.insert(out, { id = v, assetType = assetType })
		end
	end
	return out
end

-------------------------------------------------------------------------------
-- Rigs
-------------------------------------------------------------------------------
function Rig.defaultDescription(): HumanoidDescription
	local d = Instance.new("HumanoidDescription")
	for _, p in Rig.BODY_PARTS do
		d[p[1]] = Rig.DEFAULT_SKIN
	end
	return d
end

local function rigEnum(rigType: string)
	return if rigType == "R6" then Enum.HumanoidRigType.R6 else Enum.HumanoidRigType.R15
end

local function build(desc: HumanoidDescription, rigType: string, name: string?): Model
	local model = Players:CreateHumanoidModelFromDescriptionAsync(desc, rigEnum(rigType))
	model.Name = name or "Rig"
	Util.unlock(model)
	local hrp = model:FindFirstChild("HumanoidRootPart") :: BasePart?
	if hrp then
		model.PrimaryPart = hrp
		hrp.Anchored = true
	end
	return model
end

function Rig.newRig(rigType: string, desc: HumanoidDescription?, name: string?): (Model?, string?)
	local ok, model = pcall(build, desc or Rig.defaultDescription(), rigType, name)
	if not ok then
		return nil, tostring(model)
	end
	local recording = ChangeHistoryService:TryBeginRecording("New rig")
	model.Parent = workspace
	Util.placeInFront(model)
	if recording then
		ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
	end
	Selection:Set({ model })
	Rig.setTarget(model)
	return model
end

function Rig.convert(rigType: string): (boolean, string?)
	local old = Rig.target
	local desc = Rig.description()
	if not old or not desc then
		return false, "대상 리그가 없음"
	end
	local ok, model = pcall(build, desc, rigType, old.Name)
	if not ok then
		return false, tostring(model)
	end
	local bottom = Util.bodyBottom(old)
	local oldHrp = old:FindFirstChild("HumanoidRootPart") :: BasePart?
	if oldHrp and model.PrimaryPart then
		model.PrimaryPart.Anchored = oldHrp.Anchored
	end
	-- custom accessories / tools are rebuilt on the new body
	local extras = Rig.captureExtras(old, true)
	local recording = ChangeHistoryService:TryBeginRecording("Convert rig")
	model.Parent = old.Parent
	model:PivotTo(old:GetPivot())
	if bottom then
		Util.setBottom(model, bottom)
	end
	-- keep everything that isn't the old body: scripts, values, folders, rigs
	-- nested inside, attributes and tags (the new rig already has its own Animate
	-- / Health etc., so same-named children are left behind)
	for _, c in old:GetChildren() do
		local isBody = c:IsA("BasePart")
			or c:IsA("Humanoid")
			or c:IsA("Accessory")
			or c:IsA("Tool")
			or c:IsA("Clothing")
			or c:IsA("ShirtGraphic")
			or c:IsA("BodyColors")
			or c:IsA("CharacterMesh")
		local nestedRig = c:IsA("Model") and c:FindFirstChildOfClass("Humanoid") ~= nil
		if nestedRig or (not isBody and not model:FindFirstChild(c.Name)) then
			pcall(function()
				c.Parent = model
			end)
		end
	end
	for k, v in old:GetAttributes() do
		pcall(model.SetAttribute, model, k, v)
	end
	for _, tag in old:GetTags() do
		model:AddTag(tag)
	end
	Rig.applyExtras(model, extras, false)
	old.Parent = nil
	if recording then
		ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
	end
	Selection:Set({ model })
	Rig.setTarget(model)
	return true
end

-------------------------------------------------------------------------------
-- Import sources
-------------------------------------------------------------------------------
local nameCache = {}

function Rig.resolveUser(token: string): (number?, string?)
	local forceName = string.sub(token, 1, 1) == "@"
	local clean = if forceName then string.sub(token, 2) else token
	local n = tonumber(clean)
	if n and not forceName then
		return n
	end
	local key = string.lower(clean)
	if nameCache[key] then
		return nameCache[key]
	end
	local ok, id = Util.pcallRetry(Players.GetUserIdFromNameAsync, Players, clean)
	if ok and id then
		nameCache[key] = id
		return id
	end
	return nil, "유저를 찾을 수 없음: " .. clean
end

-- kind: "User" | "Outfit" | "Bundle". Returns desc, displayName | nil, err
function Rig.fetchDescription(kind: string, token: string): (HumanoidDescription?, string?)
	if kind == "User" then
		local id, err = Rig.resolveUser(token)
		if not id then
			return nil, err
		end
		local ok, desc = Util.pcallRetry(Players.GetHumanoidDescriptionFromUserIdAsync, Players, id)
		if not ok then
			return nil, "아바타 정보 실패: " .. tostring(desc)
		end
		local okName, name = pcall(Players.GetNameFromUserIdAsync, Players, id)
		return desc, if okName then name else tostring(id)
	end
	local id = tonumber(token)
	if not id then
		return nil, "숫자 ID가 필요함: " .. token
	end
	if kind == "Outfit" then
		local ok, desc = Util.pcallRetry(Players.GetHumanoidDescriptionFromOutfitIdAsync, Players, id)
		if not ok then
			return nil, "아웃핏 실패: " .. tostring(desc)
		end
		return desc, "Outfit_" .. id
	end
	local ok, details = pcall(AssetService.GetBundleDetailsAsync, AssetService, id)
	if not ok then
		return nil, "번들 실패: " .. tostring(details)
	end
	for _, item in details.Items do
		if item.Type == "UserOutfit" then
			local ok2, desc = Util.pcallRetry(Players.GetHumanoidDescriptionFromOutfitIdAsync, Players, item.Id)
			if ok2 then
				return desc, details.Name
			end
		end
	end
	return nil, "번들에 UserOutfit이 없음"
end

-------------------------------------------------------------------------------
-- Serialization (saved outfits)
-------------------------------------------------------------------------------
local SCALAR = {
	"Head",
	"Torso",
	"LeftArm",
	"RightArm",
	"LeftLeg",
	"RightLeg",
	"Face",
	"Shirt",
	"Pants",
	"GraphicTShirt",
	"ClimbAnimation",
	"FallAnimation",
	"IdleAnimation",
	"JumpAnimation",
	"RunAnimation",
	"SwimAnimation",
	"WalkAnimation",
	"MoodAnimation",
	"HeightScale",
	"WidthScale",
	"DepthScale",
	"HeadScale",
	"BodyTypeScale",
	"ProportionScale",
}

function Rig.serialize(desc: HumanoidDescription)
	local t = { p = {}, c = {}, a = {} }
	for _, prop in SCALAR do
		t.p[prop] = desc[prop]
	end
	for _, part in Rig.BODY_PARTS do
		t.c[part[1]] = desc[part[1]]:ToHex()
	end
	for _, a in desc:GetAccessories(true) do
		local e = { id = a.AssetId, t = a.AccessoryType.Name, l = a.IsLayered, o = a.Order, pf = a.Puffiness }
		-- accessory adjust card refinements (only when changed, keeps codes short)
		local function vec(v: Vector3?, default: Vector3)
			if typeof(v) == "Vector3" and v ~= default then
				return { v.X, v.Y, v.Z }
			end
			return nil
		end
		e.ps = vec(a.Position, Vector3.zero)
		e.r = vec(a.Rotation, Vector3.zero)
		e.s = vec(a.Scale, Vector3.one)
		table.insert(t.a, e)
	end
	return t
end

function Rig.deserialize(t): HumanoidDescription
	local desc = Instance.new("HumanoidDescription")
	if type(t) ~= "table" then
		t = {}
	end
	-- only the known fields (a code must not be able to set Name, Parent, ...)
	local p = if type(t.p) == "table" then t.p else {}
	for _, prop in SCALAR do
		local v = p[prop]
		if type(v) == "number" or type(v) == "string" then
			pcall(function()
				desc[prop] = v
			end)
		end
	end
	local c = if type(t.c) == "table" then t.c else {}
	for _, part in Rig.BODY_PARTS do
		local hex = c[part[1]]
		if type(hex) == "string" then
			pcall(function()
				desc[part[1]] = Color3.fromHex(hex)
			end)
		end
	end
	local function toVec(v): Vector3?
		if type(v) == "table" and type(v[1]) == "number" and type(v[2]) == "number" and type(v[3]) == "number" then
			return Vector3.new(v[1], v[2], v[3])
		end
		return nil
	end
	-- codes / files can come from anyone: skip malformed entries instead of failing
	local list = {}
	for _, a in (if type(t.a) == "table" then t.a else {}) do
		if type(a) == "table" and type(a.id) == "number" then
			local okT, accType = pcall(function()
				return Enum.AccessoryType[a.t]
			end)
			table.insert(list, {
				AssetId = a.id,
				AccessoryType = if okT and accType then accType else Enum.AccessoryType.Hat,
				IsLayered = a.l == true,
				Order = if type(a.o) == "number" then a.o else nil,
				Puffiness = if type(a.pf) == "number" then a.pf else nil,
				Position = toVec(a.ps),
				Rotation = toVec(a.r),
				Scale = toVec(a.s),
			})
		end
	end
	if not pcall(desc.SetAccessories, desc, list, true) then
		-- one bad entry rejects the whole list: add them one by one
		local good = {}
		for _, e in list do
			table.insert(good, e)
			if not pcall(desc.SetAccessories, desc, good, true) then
				table.remove(good)
			end
		end
		pcall(desc.SetAccessories, desc, good, true)
	end
	return desc
end

-------------------------------------------------------------------------------
-- Custom accessories & tools (things a HumanoidDescription can't describe)
-------------------------------------------------------------------------------
local SerializationService = game:GetService("SerializationService")

-- Accessories on the rig that the description doesn't own: ones we tagged,
-- ones with no accessory type, and any surplus over the description's count
-- for that type (pre-existing accessories on imported rigs).
function Rig.customAccessories(model: Model?): { Accessory }
	local out = {}
	local humanoid = model and model:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return out
	end
	local desc = humanoid:FindFirstChildOfClass("HumanoidDescription")
	local owned = {}
	if desc then
		for _, e in desc:GetAccessories(true) do
			owned[e.AccessoryType] = (owned[e.AccessoryType] or 0) + 1
		end
	end
	local byType = {}
	for _, a in humanoid:GetAccessories() do
		if a:GetAttribute(CUSTOM_ATTR) or a.AccessoryType == Enum.AccessoryType.Unknown then
			table.insert(out, a)
		else
			byType[a.AccessoryType] = byType[a.AccessoryType] or {}
			table.insert(byType[a.AccessoryType], a)
		end
	end
	for accType, list in byType do
		local surplus = #list - (owned[accType] or 0)
		if surplus > 0 then
			-- description-made handles carry an OriginalSize value; prefer the ones without it
			table.sort(list, function(a, b)
				local ha, hb = a:FindFirstChild("Handle"), b:FindFirstChild("Handle")
				local oa = if ha and ha:FindFirstChild("OriginalSize") then 1 else 0
				local ob = if hb and hb:FindFirstChild("OriginalSize") then 1 else 0
				return oa < ob
			end)
			for i = 1, surplus do
				table.insert(out, list[i])
			end
		end
	end
	return out
end

function Rig.tools(model: Model?): { Tool }
	local out = {}
	if model then
		for _, c in model:GetChildren() do
			if c:IsA("Tool") then
				table.insert(out, c)
			end
		end
	end
	return out
end

-- Attach a copy of an Accessory or Tool to the target rig.
function Rig.attachExtra(inst: Instance, model: Model?): (boolean, string?)
	model = model or Rig.target
	local humanoid = model and model:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return false, "대상 리그가 없음"
	end
	if not (inst:IsA("Accessory") or inst:IsA("Tool")) then
		return false, inst.Name .. " 은(는) Accessory나 Tool이 아님"
	end
	local ok, err = record("Attach " .. inst.Name, function()
		local copy = inst:Clone()
		copy:SetAttribute(CUSTOM_ATTR, true)
		for _, d in copy:GetDescendants() do
			if d:IsA("BasePart") then
				d.Anchored = false
				d.Locked = false
			end
		end
		if copy:IsA("Accessory") then
			humanoid:AddAccessory(copy)
		else
			copy.Parent = model
			pcall(humanoid.EquipTool, humanoid, copy)
		end
	end)
	Rig.changed:Fire()
	return ok, if ok then nil else tostring(err)
end

function Rig.removeExtra(inst: Instance)
	record("Remove " .. inst.Name, function()
		inst.Parent = nil
	end)
	Rig.changed:Fire()
end

-- Clones of the extras worth saving with an avatar.
function Rig.captureExtras(model: Model?, includeTools: boolean): { Instance }
	local out = {}
	for _, a in Rig.customAccessories(model) do
		local ok, c = pcall(a.Clone, a)
		if ok and c then
			c:SetAttribute(CUSTOM_ATTR, true)
			table.insert(out, c)
		end
	end
	if includeTools then
		for _, t in Rig.tools(model) do
			local ok, c = pcall(t.Clone, t)
			if ok and c then
				c:SetAttribute(CUSTOM_ATTR, true)
				table.insert(out, c)
			end
		end
	end
	return out
end

-- Instances <-> base64 (binary .rbxm via SerializationService)
function Rig.packExtras(instances: { Instance }): string?
	if #instances == 0 then
		return nil
	end
	local ok, buf = pcall(function()
		return SerializationService:SerializeInstancesAsync(instances)
	end)
	if not ok then
		return nil
	end
	return Util.base64Encode(buffer.tostring(buf))
end

-- Limits for saved / shared extras (whole models included). Meshes and
-- textures are asset ids, not data, so real rigs stay far below these.
Rig.MAX_EXTRAS_CHARS = 24 * 1024 * 1024
Rig.MAX_INSTANCES = 20000
Rig.MAX_DEPTH = 64 -- a rig is ~10 deep; Studio has crashed on chains of a few hundred

function Rig.withinLimits(list: { Instance }): boolean
	local n, deepest = 0, 0
	for _, inst in list do
		local descendants = inst:GetDescendants()
		n += 1 + #descendants
		-- depth with a memo (parents come before children in GetDescendants)
		local depth = { [inst] = 1 }
		for _, d in descendants do
			local dd = (depth[d.Parent :: Instance] or 0) + 1
			depth[d] = dd
			if dd > deepest then
				deepest = dd
			end
		end
	end
	if n > Rig.MAX_INSTANCES or deepest > Rig.MAX_DEPTH then
		for _, inst in list do
			inst:Destroy()
		end
		warn(("[Avatar Studio] refused saved data: %d instances, %d levels deep (limits %d, %d)"):format(n, deepest, Rig.MAX_INSTANCES, Rig.MAX_DEPTH))
		return false
	end
	return true
end

function Rig.unpackExtras(b64: string?): { Instance }
	if not b64 or b64 == "" or #b64 > Rig.MAX_EXTRAS_CHARS then
		return {}
	end
	local okB, bytes = pcall(Util.base64Decode, b64)
	if not okB or not bytes then
		return {}
	end
	if (Util.rbxmInstanceCount(bytes) or 0) > Rig.MAX_INSTANCES then
		warn("[Avatar Studio] refused saved data: too many instances")
		return {}
	end
	local okD, depth = pcall(Util.rbxmMaxDepth, bytes)
	if okD and (depth or 0) > Rig.MAX_DEPTH then
		warn(("[Avatar Studio] refused saved data: nested %d levels deep (limit %d)"):format(depth, Rig.MAX_DEPTH))
		return {}
	end
	local ok, list = pcall(function()
		return SerializationService:DeserializeInstancesAsync(buffer.fromstring(bytes))
	end)
	if not ok or type(list) ~= "table" or not Rig.withinLimits(list) then
		return {}
	end
	return list
end

-------------------------------------------------------------------------------
-- Whole-model saves. A HumanoidDescription only rebuilds a standard R6 / R15
-- body, so a rig that isn't one (monsters, custom bodies, extra parts) is saved
-- as a full copy too: a Model marked AS_Body travelling inside the extras, so
-- codes, files and place saves carry it with no format change.
-------------------------------------------------------------------------------
local BODY_ATTR = "AS_Body"
local STANDARD_PARTS = {
	R15 = {
		"HumanoidRootPart", "Head", "UpperTorso", "LowerTorso",
		"LeftUpperArm", "LeftLowerArm", "LeftHand", "RightUpperArm", "RightLowerArm", "RightHand",
		"LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "RightUpperLeg", "RightLowerLeg", "RightFoot",
	},
	R6 = { "HumanoidRootPart", "Head", "Torso", "Left Arm", "Right Arm", "Left Leg", "Right Leg" },
}

-- true when the description alone can rebuild this rig: every standard body
-- part is there and there are no other loose parts.
function Rig.isStandard(model: Model?): boolean
	local humanoid = model and model:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return false
	end
	local names = STANDARD_PARTS[if humanoid.RigType == Enum.HumanoidRigType.R6 then "R6" else "R15"]
	local set = {}
	for _, n in names do
		set[n] = true
		local p = (model :: Model):FindFirstChild(n)
		if not (p and p:IsA("BasePart")) then
			return false
		end
	end
	for _, c in (model :: Model):GetChildren() do
		if c:IsA("BasePart") and not set[c.Name] then
			return false
		end
	end
	return true
end

-- Type recorded with a save: "R6" | "R15" | "Custom" (whole-model save)
function Rig.saveTypeOf(model: Model?): string
	if not Rig.isStandard(model) then
		return "Custom"
	end
	local humanoid = (model :: Model):FindFirstChildOfClass("Humanoid") :: Humanoid
	return if humanoid.RigType == Enum.HumanoidRigType.R6 then "R6" else "R15"
end

-- Extras to save with a rig: custom accessories / tools, plus the full copy
-- when it isn't a standard body.
function Rig.captureForSave(model: Model, includeCustom: boolean): { Instance }
	local extras = if includeCustom then Rig.captureExtras(model, true) else {}
	if not Rig.isStandard(model) then
		local body = Rig.captureBody(model)
		if body then
			table.insert(extras, body)
		end
	end
	return extras
end

-- Full copy of a rig for saving, marked as the body.
function Rig.captureBody(model: Model): Model?
	local wasArchivable = model.Archivable
	model.Archivable = true
	local ok, copy = pcall(model.Clone, model)
	model.Archivable = wasArchivable
	if not ok or not copy then
		return nil
	end
	copy:SetAttribute(BODY_ATTR, true)
	return copy
end

function Rig.bodyOf(instances: { Instance }?): Model?
	for _, inst in instances or {} do
		if inst:IsA("Model") and inst:GetAttribute(BODY_ATTR) and inst:FindFirstChildOfClass("Humanoid") then
			return inst
		end
	end
	return nil
end

function Rig.bodyCopy(body: Model): Model
	local m = body:Clone()
	m:SetAttribute(BODY_ATTR, nil)
	Util.unlock(m)
	return m
end

-- Put a saved whole model in front of the camera and target it.
function Rig.spawnBody(body: Model, name: string?): Model
	local model = Rig.bodyCopy(body)
	model.Name = name or model.Name
	local recording = ChangeHistoryService:TryBeginRecording("New rig")
	model.Parent = workspace
	Util.placeInFront(model)
	if recording then
		ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
	end
	Selection:Set({ model })
	Rig.setTarget(model)
	return model
end

-- Scripts inside saved extras / bodies. Codes and files can come from anyone,
-- and a script on a rig runs as soon as a play test starts.
function Rig.countScripts(instances: { Instance }): number
	local n = 0
	for _, inst in instances do
		if inst:IsA("LuaSourceContainer") then
			n += 1
		end
		for _, d in inst:GetDescendants() do
			if d:IsA("LuaSourceContainer") then
				n += 1
			end
		end
	end
	return n
end

-- Always applied to codes / files from others: PackageLinks go (a package can
-- update itself to new content, scripts included, after we checked it).
function Rig.sanitizeImported(instances: { Instance }): { Instance }
	local out = {}
	for _, inst in instances do
		if not inst:IsA("PackageLink") then
			for _, d in inst:GetDescendants() do
				if d:IsA("PackageLink") then
					d:Destroy()
				end
			end
			table.insert(out, inst)
		end
	end
	return out
end

function Rig.stripScripts(instances: { Instance }): { Instance }
	local out = {}
	for _, inst in instances do
		if not inst:IsA("LuaSourceContainer") then
			for _, d in inst:GetDescendants() do
				if d:IsA("LuaSourceContainer") then
					d:Destroy()
				end
			end
			table.insert(out, inst)
		end
	end
	return out
end

-- Put saved extras onto a rig (no undo recording of its own).
-- replace: remove the rig's current customs/tools first.
function putExtras(model: Model, instances: { Instance }, replace: boolean)
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end
	do
		if replace then
			for _, a in Rig.customAccessories(model) do
				a.Parent = nil
			end
			for _, t in Rig.tools(model) do
				if t:GetAttribute(CUSTOM_ATTR) then
					t.Parent = nil
				end
			end
		end
		for _, inst in instances do
			local copy = inst:Clone()
			copy:SetAttribute(CUSTOM_ATTR, true)
			if copy:IsA("Accessory") then
				humanoid:AddAccessory(copy)
			elseif copy:IsA("Tool") then
				copy.Parent = model
				pcall(humanoid.EquipTool, humanoid, copy)
			end
		end
	end
end

function Rig.applyExtras(model: Model?, instances: { Instance }, replace: boolean)
	if not model or not model:FindFirstChildOfClass("Humanoid") or (#instances == 0 and not replace) then
		return
	end
	record("Apply custom items", function()
		putExtras(model :: Model, instances, replace)
	end)
	Rig.changed:Fire()
end

-------------------------------------------------------------------------------
-- Custom accessory offsets: stored on the accessory itself (attributes) and
-- applied by moving the handle's attachment, since there's no description entry.
-------------------------------------------------------------------------------
local function handleParts(acc: Accessory)
	local handle = acc:FindFirstChild("Handle")
	local att = handle and handle:FindFirstChildWhichIsA("Attachment")
	return handle, att
end

-- attributes can come from shared files: anything of the wrong type is ignored
local function vecAttr(inst: Instance, name: string, default: Vector3): Vector3
	local v = inst:GetAttribute(name)
	return if typeof(v) == "Vector3" then v else default
end

function Rig.customOffset(acc: Accessory): (Vector3, Vector3, Vector3)
	return vecAttr(acc, "AS_Pos", Vector3.zero), vecAttr(acc, "AS_Rot", Vector3.zero), vecAttr(acc, "AS_Scale", Vector3.one)
end

-- body-side attachment the handle is mounted on
function Rig.bodyAttachmentFor(acc: Accessory): Attachment?
	local _, att = handleParts(acc)
	local model = acc.Parent
	if not att or not model then
		return nil
	end
	for _, p in model:GetChildren() do
		if p:IsA("BasePart") then
			local body = p:FindFirstChild(att.Name)
			if body and body:IsA("Attachment") and body ~= att then
				return body
			end
		end
	end
	return nil
end

function Rig.setCustomOffset(acc: Accessory, pos: Vector3, rot: Vector3, scale: Vector3)
	local handle, att = handleParts(acc)
	if not handle or not att then
		return
	end
	record("Adjust custom accessory", function()
		-- remember the untouched attachment / size once
		if typeof(acc:GetAttribute("AS_BaseAtt")) ~= "CFrame" or typeof(acc:GetAttribute("AS_BaseSize")) ~= "Vector3" then
			acc:SetAttribute("AS_BaseAtt", att.CFrame)
			acc:SetAttribute("AS_BaseSize", handle.Size)
		end
		local baseAtt: CFrame = acc:GetAttribute("AS_BaseAtt")
		local baseSize: Vector3 = acc:GetAttribute("AS_BaseSize")
		local prevScale = vecAttr(acc, "AS_Scale", Vector3.one)
		-- scale the handle (mesh parts scale with Size; SpecialMesh needs its Scale too)
		local mesh = handle:FindFirstChildWhichIsA("SpecialMesh")
		if mesh then
			mesh.Scale = mesh.Scale / prevScale * scale
		end
		handle.Size = baseSize * scale
		-- handle = bodyAttachment * offset * attachment^-1, attachment scaled with the handle
		local scaledBase = CFrame.new(baseAtt.Position * scale) * baseAtt.Rotation
		local offset = CFrame.new(pos) * CFrame.fromEulerAnglesXYZ(math.rad(rot.X), math.rad(rot.Y), math.rad(rot.Z))
		att.CFrame = scaledBase * offset:Inverse()
		acc:SetAttribute("AS_Pos", pos)
		acc:SetAttribute("AS_Rot", rot)
		acc:SetAttribute("AS_Scale", scale)
		-- edit mode doesn't re-solve the joint by itself: place the handle now
		local body = Rig.bodyAttachmentFor(acc)
		if body then
			local joint = handle:FindFirstChildWhichIsA("RigidConstraint") or handle:FindFirstChildWhichIsA("WeldConstraint")
			local wasEnabled = joint and joint.Enabled
			if joint then
				joint.Enabled = false
			end
			handle.CFrame = body.WorldCFrame * att.CFrame:Inverse()
			if joint then
				joint.Enabled = wasEnabled
			end
		end
	end)
	Rig.changed:Fire()
end

return Rig
