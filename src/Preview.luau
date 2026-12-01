-- 3D model preview: drag to orbit (left/right + up/down), mouse wheel to zoom.
local UI = require(script.Parent.UI)
local Theme = require(script.Parent.Theme)
local Util = require(script.Parent.Util)

-- soft round blob (tinted black) used as a contact shadow under the feet
local SHADOW_TEXTURE = "rbxasset://textures/SelfView/SelfView_icon_indicator_on.png"

local Preview = {}

-- opts: size, position, order, root (GuiObject for drag capture), scrollParent (ScrollingFrame to freeze while hovering)
function Preview.new(parent: Instance, opts)
	local vp = UI.new("ViewportFrame", {
		Size = opts.size or UDim2.new(1, 0, 0, 220),
		Position = opts.position or UDim2.new(),
		LayoutOrder = opts.order or 0,
		BorderSizePixel = 0,
		Ambient = Color3.fromRGB(150, 150, 150),
		LightColor = Color3.fromRGB(255, 255, 255),
		LightDirection = Vector3.new(-1, -1.5, -1),
		Parent = parent,
	})
	UI.corner(vp, 10)
	Theme.bind(vp, "BackgroundColor3", "thumb")
	if opts.background then
		-- scene image behind the 3D view; Crop keeps the image's aspect ratio
		local bg = UI.new("ImageLabel", {
			Image = opts.background,
			ScaleType = Enum.ScaleType.Crop,
			BackgroundTransparency = 1,
			Size = vp.Size,
			Position = vp.Position,
			LayoutOrder = vp.LayoutOrder,
			ZIndex = vp.ZIndex,
			Parent = parent,
		})
		UI.corner(bg, 10)
		vp.BackgroundTransparency = 1
		vp.ZIndex = bg.ZIndex + 1
		vp:GetPropertyChangedSignal("Visible"):Connect(function()
			bg.Visible = vp.Visible
		end)
	end
	local camera = UI.new("Camera", { FieldOfView = 30, Parent = vp })
	vp.CurrentCamera = camera

	-- input surface (button so presses never reach the 3D viewport behind)
	local input = UI.new("TextButton", {
		Text = "",
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 2,
		Parent = vp,
	})

	local yaw, pitch, zoom = 0, -6, 1
	local model: Model? = nil
	local center, size = Vector3.zero, Vector3.one

	local function frame()
		local fit = math.max(size.Y, size.X * 1.3) / (2 * math.tan(math.rad(camera.FieldOfView / 2))) * 1.12
		local dir = (CFrame.Angles(0, math.rad(yaw), 0) * CFrame.Angles(math.rad(pitch), 0, 0)).LookVector
		camera.CFrame = CFrame.lookAt(center - dir * fit * zoom, center)
	end

	input.InputBegan:Connect(function(io)
		if io.UserInputType ~= Enum.UserInputType.MouseButton1 or not model then
			return
		end
		local start = Vector2.new(io.Position.X, io.Position.Y)
		local y0, p0 = yaw, pitch
		UI.capture(opts.root or vp, function(pos)
			local d = pos - start
			yaw = y0 - d.X * 0.6
			pitch = math.clamp(p0 - d.Y * 0.4, -70, 70)
			frame()
		end, function() end, input)
	end)
	-- The wheel zooms only after the mouse has actually moved over the preview:
	-- scrolling the page past a preview under a resting cursor keeps scrolling
	-- the page instead of getting caught by it.
	-- (a few pixels of movement, so a hand resting on the mouse while scrolling
	-- doesn't count)
	local ARM_DISTANCE = 6
	local armed = false
	local firstPos: Vector2? = nil
	input.InputChanged:Connect(function(io)
		if io.UserInputType == Enum.UserInputType.MouseMovement then
			local pos = Vector2.new(io.Position.X, io.Position.Y)
			firstPos = firstPos or pos
			if not armed and (pos - (firstPos :: Vector2)).Magnitude >= ARM_DISTANCE then
				armed = true
				if opts.scrollParent then
					opts.scrollParent.ScrollingEnabled = false
				end
			end
		elseif io.UserInputType == Enum.UserInputType.MouseWheel and model and armed then
			zoom = math.clamp(zoom * (if io.Position.Z > 0 then 0.88 else 1.12), 0.35, 2.5)
			frame()
		end
	end)
	input.MouseLeave:Connect(function()
		armed = false
		firstPos = nil
		if opts.scrollParent then
			opts.scrollParent.ScrollingEnabled = true
		end
	end)

	local obj = { inst = vp, input = input }
	local shadow: BasePart? = nil
	-- models live in a WorldModel so they can be animated (obj.playAnimation)
	local world = Instance.new("WorldModel")
	world.Parent = vp
	local animConn: RBXScriptConnection? = nil
	local animTrack: AnimationTrack? = nil

	local function stopAnimation()
		if animConn then
			animConn:Disconnect()
			animConn = nil
		end
		local track = animTrack
		animTrack = nil
		if track then
			pcall(function()
				track:Stop(0)
				track:Destroy()
			end)
		end
	end

	-- Loop an animation on the previewed model (nil stops). Stepped by hand, so
	-- it plays in edit mode too; paused while the preview is hidden.
	function obj.playAnimation(anim: Animation?)
		stopAnimation()
		local humanoid = model and model:FindFirstChildOfClass("Humanoid")
		if not anim or not humanoid then
			return false
		end
		local animator = humanoid:FindFirstChildOfClass("Animator") or Instance.new("Animator")
		animator.Parent = humanoid
		local ok, track = pcall(animator.LoadAnimation, animator, anim)
		if not ok then
			return false
		end
		track.Looped = true
		track:Play(0)
		animTrack = track
		animConn = game:GetService("RunService").Heartbeat:Connect(function(dt)
			if not vp:IsDescendantOf(game) then
				stopAnimation()
				return
			end
			if vp.Visible then
				if not pcall(animator.StepAnimations, animator, dt) then
					stopAnimation()
				end
			end
		end)
		return true
	end

	-- Takes ownership of `m` (pass a clone). nil clears.
	function obj.setModel(m: Model?, keepView: boolean?)
		stopAnimation()
		if model then
			model:Destroy()
		end
		if shadow then
			shadow:Destroy()
			shadow = nil
		end
		model = m
		if not m then
			return
		end
		for _, d in m:GetDescendants() do
			if d:IsA("LuaSourceContainer") then
				d:Destroy()
			end
		end
		m:PivotTo(CFrame.Angles(0, math.pi, 0))
		local cf, s = m:GetBoundingBox()
		center, size = cf.Position, s
		m.Parent = world
		-- contact shadow: a flat invisible part with a soft dark decal on top
		local bottom = Util.bodyBottom(m) or (cf.Position.Y - s.Y / 2)
		local w = math.max(s.X, s.Z) * 0.85
		local part = Instance.new("Part")
		part.Name = "Shadow"
		part.Anchored = true
		part.CanCollide = false
		part.CastShadow = false
		part.Transparency = 1
		part.Size = Vector3.new(w, 0.05, w)
		-- under the body, not the bounding box (a held sword or wings shift that):
		-- X/Z from the HumanoidRootPart when there is one, height unchanged
		local hrp = m:FindFirstChild("HumanoidRootPart")
		local at = if hrp and hrp:IsA("BasePart") then hrp.Position else cf.Position
		part.CFrame = CFrame.new(at.X, bottom - 0.02, at.Z)
		local decal = Instance.new("Decal")
		decal.Face = Enum.NormalId.Top
		decal.Texture = SHADOW_TEXTURE
		decal.Color3 = Color3.new(0, 0, 0)
		decal.Transparency = 0.2
		decal.Parent = part
		part.Parent = vp
		shadow = part
		if not keepView then
			yaw, pitch, zoom = 0, -6, 1
		end
		frame()
	end

	function obj.reset()
		yaw, pitch, zoom = 0, -6, 1
		frame()
	end

	-- current orbit view (saved with avatars so thumbnails keep the angle)
	function obj.getView()
		return { yaw = yaw, pitch = pitch, zoom = zoom }
	end
	function obj.setView(v)
		if type(v) == "table" then
			yaw, pitch, zoom = tonumber(v.yaw) or 0, tonumber(v.pitch) or -6, tonumber(v.zoom) or 1
			frame()
		end
	end

	-- Mirror a live rig's pose onto the clone (part positions relative to the root).
	local followConn, pairs_ = nil, {}
	local function keyOf(part: Instance, top: Instance): string
		local path = {}
		local node = part
		while node and node ~= top do
			local n = 0
			if node.Parent then
				for _, sib in node.Parent:GetChildren() do
					if sib.Name == node.Name and sib.ClassName == node.ClassName then
						n += 1
						if sib == node then
							break
						end
					end
				end
			end
			table.insert(path, 1, node.ClassName .. ":" .. node.Name .. "#" .. n)
			node = node.Parent
		end
		return table.concat(path, "/")
	end
	function obj.follow(source: Model?, active: (() -> boolean)?)
		if followConn then
			followConn:Disconnect()
			followConn = nil
		end
		table.clear(pairs_)
		if not source or not model then
			return
		end
		local clones = {}
		for _, d in model:GetDescendants() do
			if d:IsA("BasePart") then
				clones[keyOf(d, model)] = d
			end
		end
		for _, d in source:GetDescendants() do
			if d:IsA("BasePart") then
				local twin = clones[keyOf(d, source)]
				if twin then
					table.insert(pairs_, { d, twin })
				end
			end
		end
		local srcRoot = source:FindFirstChild("HumanoidRootPart") :: BasePart?
		local cloneRoot = model:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not srcRoot or not cloneRoot then
			return
		end
		local function sync()
			local base = cloneRoot.CFrame
			local inv = srcRoot.CFrame:Inverse()
			for _, pr in pairs_ do
				pr[2].CFrame = base * (inv * pr[1].CFrame)
			end
		end
		obj.syncOnce = sync
		followConn = game:GetService("RunService").Heartbeat:Connect(function()
			if (not active or active()) and source.Parent then
				sync()
			end
		end)
	end
	function obj.syncOnce() end

	return obj
end

return Preview
