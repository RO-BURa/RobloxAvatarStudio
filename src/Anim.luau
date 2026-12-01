-- Edit-mode animation playback (emotes, animation packs) on a rig.
-- Studio doesn't run animators in edit mode, so tracks are advanced with
-- Animator:StepAnimations each frame and joints are reset when stopped.
local RunService = game:GetService("RunService")
local AssetService = game:GetService("AssetService")
local Players = game:GetService("Players")

local Util = require(script.Parent.Util)
local Catalog = require(script.Parent.Catalog)

local Anim = {}
Anim.changed = Util.Signal() -- (state) {playing, name, loop, speed}

Anim.PACK_SLOTS = {
	{ "idle", "대기" },
	{ "walk", "걷기" },
	{ "run", "달리기" },
	{ "jump", "점프" },
	{ "fall", "낙하" },
	{ "climb", "오르기" },
	{ "swim", "수영" },
}

-- key identifies what is playing (e.g. "emote:123") so lists can highlight it
local state = { playing = false, paused = false, name = nil, key = nil, loop = true, speed = 1 }
Anim.state = state

local current = nil -- {track, animator, model, conn}
local animCache = {}

function Anim.isEmote(item): boolean
	return item ~= nil and item.ItemType ~= "Bundle" and item.AssetType == "EmoteAnimation"
end

-- one animation out of a pack (idle, walk, ...), sold / listed on its own
local PACK_ASSET_TYPES = {
	IdleAnimation = true,
	WalkAnimation = true,
	RunAnimation = true,
	JumpAnimation = true,
	FallAnimation = true,
	ClimbAnimation = true,
	SwimAnimation = true,
}
function Anim.isPackAnim(item): boolean
	return item ~= nil and item.ItemType ~= "Bundle" and PACK_ASSET_TYPES[item.AssetType] == true
end

function Anim.isPack(item): boolean
	return item ~= nil and item.ItemType == "Bundle" and item.BundleType == "Animations"
end

local function firstAnimation(inst: Instance): Animation?
	if inst:IsA("Animation") then
		return inst
	end
	return inst:FindFirstChildWhichIsA("Animation", true)
end

-- Emote asset -> Animation (cached)
function Anim.emoteAnimation(assetId: number): (Animation?, string?)
	if animCache[assetId] then
		return animCache[assetId]
	end
	local ok, objs = pcall(function()
		return game:GetObjects("rbxassetid://" .. assetId)
	end)
	if not ok or not objs or not objs[1] then
		return nil, "애니메이션을 불러오지 못함: " .. tostring(objs)
	end
	local anim = firstAnimation(objs[1])
	if not anim then
		return nil, "애니메이션이 들어있지 않은 에셋"
	end
	animCache[assetId] = anim
	return anim
end

-- slot -> description property of a pack animation
local SLOT_TYPE = {
	idle = "IdleAnimation",
	walk = "WalkAnimation",
	run = "RunAnimation",
	jump = "JumpAnimation",
	fall = "FallAnimation",
	climb = "ClimbAnimation",
	swim = "SwimAnimation",
}

-- Pack animation assets -> {slot = Animation}, without loading the assets:
-- a rig built from a description that wears them carries the resolved
-- animations in its Animate script (one call, ~0.4 s, never blocks Studio).
-- assets: { {id, assetType} } (assetType like "IdleAnimation")
local function animationsFor(assets): { [string]: Animation }
	local desc = Instance.new("HumanoidDescription")
	local wanted = {}
	for _, a in assets do
		if PACK_ASSET_TYPES[a.assetType] then
			pcall(function()
				(desc :: any)[a.assetType] = a.id
			end)
			wanted[a.assetType] = true
		end
	end
	local out = {}
	if not next(wanted) then
		return out
	end
	local ok, model = Util.pcallRetry(Players.CreateHumanoidModelFromDescriptionAsync, Players, desc, Enum.HumanoidRigType.R15)
	if not ok or not model then
		return out
	end
	local animate = model:FindFirstChild("Animate")
	for slot, assetType in SLOT_TYPE do
		local holder = animate and wanted[assetType] and animate:FindFirstChild(slot)
		local anim = holder and firstAnimation(holder)
		if anim then
			out[slot] = anim:Clone()
		end
	end
	model:Destroy()
	return out
end

-- Animation pack bundle -> {slot = Animation}
local packCache = {}
function Anim.packAnimations(bundleId: number)
	if packCache[bundleId] then
		return packCache[bundleId]
	end
	local details = Util.retry(AssetService.GetBundleDetailsAsync, AssetService, bundleId)
	local ids = {}
	for _, item in details.Items do
		if item.Type == "Asset" then
			table.insert(ids, item.Id)
		end
	end
	local info = Catalog.assetDetails(ids)
	local assets = {}
	for _, id in ids do
		local d = info[id]
		if d and d.AssetType then
			table.insert(assets, { id = id, assetType = d.AssetType })
		end
	end
	local out = animationsFor(assets)
	if next(out) then
		packCache[bundleId] = out -- don't remember an empty pack from a failed (rate-limited) load
	end
	return out
end

-- One pack animation sold on its own (an IdleAnimation asset, ...) -> Animation
function Anim.packAssetAnimation(item): (Animation?, string?)
	if animCache[item.Id] then
		return animCache[item.Id]
	end
	local anims = animationsFor({ { id = item.Id, assetType = item.AssetType } })
	local _, anim = next(anims)
	if not anim then
		return nil, "애니메이션을 불러오지 못함"
	end
	animCache[item.Id] = anim
	return anim
end

local function resetPose(model: Model)
	-- newer avatar rigs use AnimationConstraint joints instead of Motor6D
	for _, d in Util.ownDescendants(model) do
		if d:IsA("Motor6D") or d.ClassName == "AnimationConstraint" then
			pcall(function()
				(d :: any).Transform = CFrame.identity
			end)
		end
	end
end

local function emit()
	Anim.changed:Fire(state)
end

local function stopAllTracks(animator: Animator)
	for _, t in animator:GetPlayingAnimationTracks() do
		pcall(function()
			t:Stop(0)
		end)
	end
end

-- Edit mode only re-solves joint positions when the animator steps, so the
-- order matters: stop tracks -> reset Transform -> StepAnimations(0).
local function settle(animator: Animator?)
	if animator then
		pcall(function()
			animator:StepAnimations(0)
		end)
	end
end

local playToken = 0

function Anim.stop()
	playToken += 1
	if current then
		local c = current
		current = nil
		c.conn:Disconnect()
		stopAllTracks(c.animator)
		if c.model.Parent then
			resetPose(c.model)
		end
		settle(c.animator)
	end
	state.playing = false
	state.paused = false
	state.name = nil
	state.key = nil
	emit()
end

-- Pause keeps the track and the current pose; resume continues from there.
function Anim.pause()
	if current and not state.paused then
		state.paused = true
		emit()
	end
end

function Anim.resume()
	if current and state.paused then
		state.paused = false
		emit()
	end
end

function Anim.togglePause()
	if state.paused then
		Anim.resume()
	else
		Anim.pause()
	end
end

local function movedJoints(model: Model): number
	local n = 0
	for _, d in Util.ownDescendants(model) do
		if (d:IsA("Motor6D") or d.ClassName == "AnimationConstraint") and (d :: any).Transform ~= CFrame.identity then
			n += 1
		end
	end
	return n
end

function Anim.setLoop(v: boolean)
	state.loop = v
	if current then
		current.track.Looped = v
	end
	emit()
end

function Anim.setSpeed(v: number)
	state.speed = v
	if current then
		current.track:AdjustSpeed(v)
	end
	emit()
end

-- Play an Animation on model. Returns ok, err.
-- forceLoop: always loop (single pack animations: a jump played once is over in half a second)
function Anim.play(model: Model, animation: Animation, name: string?, key: string?, forceLoop: boolean?): (boolean, string?)
	Anim.stop()
	-- a newer play request cancels this one (prevents two tracks blending)
	local myToken = playToken
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return false, "Humanoid가 없음"
	end
	local animator = humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		animator = Instance.new("Animator")
		animator.Parent = humanoid
	end
	local ok, track = pcall(animator.LoadAnimation, animator, animation)
	if not ok then
		return false, "로드 실패: " .. tostring(track)
	end
	local t0 = os.clock()
	while track.Length == 0 and os.clock() - t0 < 5 do
		task.wait(0.05)
	end
	if myToken ~= playToken then
		pcall(function()
			track:Destroy()
		end)
		return false, "다른 애니메이션으로 바뀜"
	end
	if track.Length == 0 then
		return false, "애니메이션 데이터를 받지 못함 (소유권 제한일 수 있음)"
	end
	stopAllTracks(animator)
	resetPose(model)
	track.Looped = forceLoop == true or state.loop
	track:Play(0, 1, state.speed)
	-- make sure the rig actually moves (R15 animations do nothing on R6 rigs)
	for _ = 1, 3 do
		animator:StepAnimations(1 / 30)
	end
	if movedJoints(model) == 0 then
		pcall(function()
			track:Stop(0)
		end)
		settle(animator)
		local isR6 = humanoid.RigType == Enum.HumanoidRigType.R6
		return false, if isR6 then "R6 리그는 이 애니메이션을 재생할 수 없음 (R15 전용) — R15로 변환하세요" else "리그가 움직이지 않음 (관절 이름이 표준 R15와 다름)"
	end
	local c = { track = track, animator = animator, model = model }
	c.conn = RunService.Heartbeat:Connect(function(dt)
		if current ~= c then
			return
		end
		-- IsDescendantOf: a rig nested in a deleted rig still has a Parent
		if not model:IsDescendantOf(game) then
			Anim.stop()
			return
		end
		if state.paused then
			return
		end
		if not pcall(animator.StepAnimations, animator, dt) then
			Anim.stop()
			return
		end
		if not track.IsPlaying then
			Anim.stop()
		end
	end)
	current = c
	state.playing = true
	state.paused = false
	state.key = key
	state.name = name or animation.Name
	emit()
	return true
end

-- current time / length of the playing track
function Anim.timeInfo(): (number, number)
	if current then
		return current.track.TimePosition, current.track.Length
	end
	return 0, 0
end

function Anim.seek(t: number)
	if current then
		local tr = current.track
		tr.TimePosition = math.clamp(t, 0, math.max(tr.Length - 0.001, 0))
		settle(current.animator)
		emit()
	end
end

-- Pose freeze: bake the current animated pose into the rig's joints
-- (AnimationConstraint: Attachment0 *= Transform, Motor6D: C0 *= Transform),
-- so it stays in the place file and in play mode. Undoable.
function Anim.bakePose(model: Model): (boolean, string?)
	local joints = {}
	for _, d in Util.ownDescendants(model) do
		if (d:IsA("Motor6D") or d.ClassName == "AnimationConstraint") and (d :: any).Transform ~= CFrame.identity then
			table.insert(joints, { d, (d :: any).Transform })
		end
	end
	if #joints == 0 then
		return false, "고정할 포즈가 없음 (애니메이션을 재생하거나 일시정지한 상태에서 사용)"
	end
	local animator = nil
	if current and current.model == model then
		animator = current.animator
		current.conn:Disconnect()
		stopAllTracks(animator)
		current = nil
		state.playing, state.paused, state.name, state.key = false, false, nil, nil
	end
	local ChangeHistoryService = game:GetService("ChangeHistoryService")
	local recording = ChangeHistoryService:TryBeginRecording("Freeze pose")
	for _, j in joints do
		local joint, T = j[1], j[2]
		if joint:IsA("Motor6D") then
			joint.C0 = joint.C0 * T
		elseif joint.Attachment0 then
			joint.Attachment0.CFrame = joint.Attachment0.CFrame * T
		end
		joint.Transform = CFrame.identity
	end
	if recording then
		ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
	end
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	settle(animator or (humanoid and humanoid:FindFirstChildOfClass("Animator")))
	emit()
	return true
end

-- Reset any leftover pose (e.g. on a rig that kept one from before).
function Anim.resetRig(model: Model)
	if current and current.model == model then
		Anim.stop()
		return
	end
	resetPose(model)
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	settle(humanoid and humanoid:FindFirstChildOfClass("Animator"))
end

function Anim.emoteKey(item): string
	return "emote:" .. tostring(item.Id)
end

function Anim.isPlayingKey(key: string): boolean
	return state.playing and state.key == key
end

-- Clicking what's already playing toggles pause instead of restarting.
function Anim.playEmote(model: Model, item): (boolean, string?)
	local key = Anim.emoteKey(item)
	if Anim.isPlayingKey(key) then
		Anim.togglePause()
		return true
	end
	local anim, err
	if Anim.isPackAnim(item) then
		anim, err = Anim.packAssetAnimation(item)
	else
		anim, err = Anim.emoteAnimation(item.Id)
	end
	if not anim then
		return false, err
	end
	-- single pack animations (idle, jump, ...) loop so there's something to see
	local ok, playErr = Anim.play(model, anim, item.Name, key, Anim.isPackAnim(item))
	if not ok then
		warn("[Avatar Studio] 재생 실패:", item.Name, playErr)
	end
	return ok, playErr
end

return Anim
