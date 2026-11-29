-- Studio's own Move / Rotate / Scale tools on a worn accessory.
-- We select the accessory's Handle and switch the ribbon tool; when the user
-- finishes dragging, the change is read back and stored as the accessory's
-- refinement (AccessoryDescription Position / Rotation / Scale), so it survives
-- re-applies, saving and sharing.
local Selection = game:GetService("Selection")
local ChangeHistoryService = game:GetService("ChangeHistoryService")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Util = require(script.Parent.Util)
local Catalog = require(script.Parent.Catalog)

local AccTool = {}

local TOOLS = { move = Enum.RibbonTool.Move, rotate = Enum.RibbonTool.Rotate, scale = Enum.RibbonTool.Scale }

function AccTool.new(ctx)
	local Rig, plugin = ctx.Rig, ctx.plugin
	local tool = { mode = nil, changed = Util.Signal(), status = Util.Signal() }
	local conns = {}
	local watched = nil
	local committing = false

	local function disconnect()
		for _, c in conns do
			c:Disconnect()
		end
		table.clear(conns)
		-- reattach the handle if we let it loose and nothing rebuilt it
		if watched and watched.joint and watched.joint.Parent then
			pcall(function()
				watched.joint.Enabled = true
				watched.joint:SetAttribute("AS_JointOff", nil)
			end)
		end
		watched = nil
	end

	-- desc entry for the selected asset id
	local function entryFor(desc, id)
		local sameType = {}
		local entry
		for _, a in desc:GetAccessories(true) do
			if a.AssetId == id and not a.IsLayered then
				entry = a
			end
		end
		if entry then
			for _, a in desc:GetAccessories(true) do
				if a.AccessoryType == entry.AccessoryType and not a.IsLayered then
					table.insert(sameType, a.AssetId)
				end
			end
		end
		return entry, sameType
	end

	-- Accessory instance on the rig for that entry
	local function findAccessory(model: Model, entry, sameType)
		local humanoid = model:FindFirstChildOfClass("Humanoid")
		if not humanoid then
			return nil
		end
		local candidates = {}
		for _, a in humanoid:GetAccessories() do
			local h = a:FindFirstChild("Handle")
			if a.AccessoryType == entry.AccessoryType and h and not h:FindFirstChildOfClass("WrapLayer") then
				table.insert(candidates, a)
			end
		end
		if #candidates <= 1 then
			return candidates[1]
		end
		local details = Catalog.assetDetails({ entry.AssetId })[entry.AssetId]
		if details then
			for _, a in candidates do
				if a.Name == details.Name then
					return a
				end
			end
		end
		return candidates[table.find(sameType, entry.AssetId) or 1]
	end

	local function bodyAttachment(model: Model, handle: BasePart): (Attachment?, BasePart?)
		local ha = handle:FindFirstChildWhichIsA("Attachment")
		if not ha then
			return nil
		end
		for _, p in model:GetChildren() do
			if p:IsA("BasePart") then
				local ba = p:FindFirstChild(ha.Name)
				if ba and ba:IsA("Attachment") then
					return ba, p
				end
			end
		end
		return nil
	end

	local arm -- forward

	local function commit()
		local w = watched
		if not w or committing or not w.handle.Parent then
			return
		end
		local rel = w.ba.WorldCFrame:ToObjectSpace(w.handle.CFrame)
		local moved = (rel.Position - w.startRel.Position).Magnitude > 1e-3
		local _, angle = (rel.Rotation * w.startRel.Rotation:Inverse()):ToAxisAngle()
		local turned = math.abs(angle) > 1e-3
		local resized = (w.handle.Size - w.startSize).Magnitude > 1e-3
		if not moved and not turned and not resized then
			return
		end
		committing = true
		if w.custom then
			-- custom accessory: absolute offset from the body attachment, stored on the accessory
			local acc = w.custom
			local baseAtt: CFrame = acc:GetAttribute("AS_BaseAtt") or w.att.CFrame
			local oldScale: Vector3 = acc:GetAttribute("AS_Scale") or Vector3.one
			local newScale = oldScale * (w.handle.Size / w.startSize)
			local scaledBase = CFrame.new(baseAtt.Position * newScale) * baseAtt.Rotation
			local offset = w.ba.WorldCFrame:Inverse() * w.handle.CFrame * scaledBase
			local rx, ry, rz = offset:ToEulerAnglesXYZ()
			if w.joint then
				w.joint.Enabled = true
			end
			if acc:GetAttribute("AS_BaseAtt") == nil then
				acc:SetAttribute("AS_BaseAtt", w.att.CFrame)
				acc:SetAttribute("AS_BaseSize", w.startSize / oldScale)
			end
			Rig.setCustomOffset(acc, offset.Position, Vector3.new(math.deg(rx), math.deg(ry), math.deg(rz)), newScale)
			committing = false
			tool.status:Fire("적용했음 (커스텀)", "ok")
			task.defer(arm)
			return
		end
		local dPos = (rel.Position - w.startRel.Position) / w.partScale
		local dRot = rel.Rotation * w.startRel.Rotation:Inverse()
		local ratio = w.handle.Size / w.startSize
		local bounds = Rig.refineBounds(w.assetType)
		local clamped = false
		local function clampV(v: Vector3, lo: Vector3, hi: Vector3)
			local c = Vector3.new(math.clamp(v.X, lo.X, hi.X), math.clamp(v.Y, lo.Y, hi.Y), math.clamp(v.Z, lo.Z, hi.Z))
			if c ~= v then
				clamped = true
			end
			return c
		end
		task.spawn(function()
			local ok, err = Rig.edit("Adjust accessory (" .. tool.mode .. ")", function(d)
				local list = d:GetAccessories(true)
				for _, e in list do
					if e.AssetId == w.id and not e.IsLayered then
						local pos = (e.Position or Vector3.zero) + dPos
						local r0 = e.Rotation or Vector3.zero
						local rx, ry, rz = (dRot * CFrame.fromEulerAnglesXYZ(math.rad(r0.X), math.rad(r0.Y), math.rad(r0.Z))):ToEulerAnglesXYZ()
						local rot = Vector3.new(math.deg(rx), math.deg(ry), math.deg(rz))
						local scl = (e.Scale or Vector3.one) * ratio
						if bounds then
							pos = clampV(pos, bounds.lo.pos, bounds.hi.pos)
							rot = clampV(rot, bounds.lo.rot, bounds.hi.rot)
							scl = clampV(scl, bounds.lo.scale, bounds.hi.scale)
						end
						e.Position, e.Rotation, e.Scale = pos, rot, scl
					end
				end
				d:SetAccessories(list, true)
			end)
			committing = false
			tool.status:Fire(if not ok then "실패: " .. tostring(err) elseif clamped then "허용 범위까지만 적용됨" else "적용했음", if ok and not clamped then "ok" else "warn")
			-- the rig rebuilt its accessories: re-select the new handle
			task.defer(arm)
		end)
	end

	function arm()
		disconnect()
		if not tool.mode or not Rig.target or (not ctx.accSelectedId and not ctx.accSelectedCustom) then
			return
		end
		local model = Rig.target :: Model
		local entry, acc
		local custom = ctx.accSelectedCustom
		if custom and custom.Parent == model then
			acc = custom
		else
			local desc = Rig.description()
			if not desc or not ctx.accSelectedId then
				return
			end
			local sameType
			entry, sameType = entryFor(desc, ctx.accSelectedId)
			if not entry then
				return
			end
			acc = findAccessory(model, entry, sameType)
		end
		local handle = acc and acc:FindFirstChild("Handle")
		if not handle or not handle:IsA("BasePart") then
			tool.status:Fire("리그에서 이 액세서리를 찾지 못함", "warn")
			return
		end
		local ba, part = bodyAttachment(model, handle)
		if not ba or not part then
			return
		end
		-- The handle is held to the body by a RigidConstraint; while it's enabled
		-- the whole rig moves as one, so loosen it for the drag.
		local joint = handle:FindFirstChildWhichIsA("RigidConstraint") or handle:FindFirstChildWhichIsA("WeldConstraint")
		if joint then
			joint.Enabled = false
			-- marked so it can be re-enabled if Studio saves / closes / starts a
			-- play test while the tool is active (see init.server and App)
			joint:SetAttribute("AS_JointOff", true)
		end
		local original = part:FindFirstChild("OriginalSize")
		local partScale = if original and original:IsA("Vector3Value") then part.Size / original.Value else Vector3.one
		watched = {
			handle = handle,
			ba = ba,
			att = handle:FindFirstChildWhichIsA("Attachment"),
			custom = if entry then nil else acc,
			id = entry and entry.AssetId,
			assetType = if entry then (Rig.ACCESSORY_REVERSE[entry.AccessoryType.Name] or "Hat") else "Hat",
			startRel = ba.WorldCFrame:ToObjectSpace(handle.CFrame),
			startSize = handle.Size,
			partScale = partScale,
			joint = joint,
		}
		Selection:Set({ handle })
		pcall(plugin.SelectRibbonTool, plugin, TOOLS[tool.mode], UDim2.new())

		-- commit when the drag ends: Studio finishes a recording for the drag;
		-- fall back to "no change for a moment and mouse released".
		local lastChange = 0
		local dirty = false
		local function touched()
			dirty = true
			lastChange = os.clock()
		end
		table.insert(conns, handle:GetPropertyChangedSignal("CFrame"):Connect(touched))
		table.insert(conns, handle:GetPropertyChangedSignal("Size"):Connect(touched))
		local okSig, sig = pcall(function()
			return (ChangeHistoryService :: any).OnRecordingFinished
		end)
		if okSig and sig then
			table.insert(conns, sig:Connect(function()
				if dirty then
					dirty = false
					task.defer(commit)
				end
			end))
		end
		table.insert(conns, RunService.Heartbeat:Connect(function()
			if dirty and os.clock() - lastChange > 0.6 and not UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then
				dirty = false
				commit()
			end
		end))
		-- leave tool mode if the user selects something else
		table.insert(conns, Selection.SelectionChanged:Connect(function()
			local sel = Selection:Get()
			if watched and (#sel ~= 1 or sel[1] ~= watched.handle) and not committing then
				task.defer(function()
					local s = Selection:Get()
					if watched and (#s ~= 1 or s[1] ~= watched.handle) and not committing then
						tool.setMode(nil)
					end
				end)
			end
		end))
	end

	function tool.setMode(mode: string?)
		if mode == tool.mode then
			mode = nil
		end
		tool.mode = mode
		if mode then
			arm()
		else
			disconnect()
			pcall(plugin.SelectRibbonTool, plugin, Enum.RibbonTool.Select, UDim2.new())
		end
		tool.changed:Fire(mode)
	end

	function tool.refresh()
		if tool.mode and not committing then
			arm()
		end
	end

	return tool
end

return AccTool
