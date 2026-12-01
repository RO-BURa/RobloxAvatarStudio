local Util = {}

-------------------------------------------------------------------------------
-- Signal (pure Lua so tables pass by reference)
-------------------------------------------------------------------------------
export type Connection = { Disconnect: (self: Connection) -> () }

function Util.Signal()
	local handlers = {}
	local signal = {}
	function signal:Connect(fn)
		local h = { fn = fn }
		table.insert(handlers, h)
		return {
			Disconnect = function()
				local i = table.find(handlers, h)
				if i then
					table.remove(handlers, i)
				end
			end,
		}
	end
	function signal:Fire(...)
		for _, h in table.clone(handlers) do
			task.spawn(h.fn, ...)
		end
	end
	return signal
end

-------------------------------------------------------------------------------
-- Input parsing
-------------------------------------------------------------------------------
function Util.parseTokens(text: string): { string }
	local tokens, seen = {}, {}
	for raw in string.gmatch(text, "[^,%s]+") do
		local token = raw
		if string.find(raw, "roblox%.com") then
			token = string.match(raw, "/(%d+)") or raw
		end
		local key = string.lower(token)
		if not seen[key] then
			seen[key] = true
			table.insert(tokens, token)
		end
	end
	return tokens
end

function Util.formatNumber(n: number): string
	if n >= 1e6 then
		return string.format("%.1fM", n / 1e6)
	elseif n >= 1e3 then
		return string.format("%.1fK", n / 1e3)
	end
	return tostring(n)
end

-------------------------------------------------------------------------------
-- Placement
-------------------------------------------------------------------------------

-- Lowest point of the body (ignores accessories and the root part).
-- Descendants that belong to this rig itself: skips anything inside another rig
-- nested in it (an NPC/pet model parented under the character, etc.).
function Util.ownDescendants(model: Model): { Instance }
	local out = {}
	local function walk(parent: Instance)
		for _, c in parent:GetChildren() do
			if c:IsA("Model") and c:FindFirstChildOfClass("Humanoid") then
				continue -- a rig of its own
			end
			table.insert(out, c)
			walk(c)
		end
	end
	walk(model)
	return out
end

-- Rigs parented somewhere inside this rig (top-most ones).
function Util.nestedRigs(model: Model): { Model }
	local out = {}
	local function walk(parent: Instance)
		for _, c in parent:GetChildren() do
			if c:IsA("Model") and c:FindFirstChildOfClass("Humanoid") then
				table.insert(out, c)
			else
				walk(c)
			end
		end
	end
	walk(model)
	return out
end

function Util.bodyBottom(model: Model): number?
	local bottom = math.huge
	for _, p in Util.ownDescendants(model) do
		if p:IsA("BasePart") and p.Name ~= "HumanoidRootPart" and not p:FindFirstAncestorOfClass("Accessory") then
			local cf, s = p.CFrame, p.Size
			local halfY = (math.abs(cf.RightVector.Y) * s.X + math.abs(cf.UpVector.Y) * s.Y + math.abs(cf.LookVector.Y) * s.Z) / 2
			bottom = math.min(bottom, cf.Position.Y - halfY)
		end
	end
	return if bottom == math.huge then nil else bottom
end

function Util.setBottom(model: Model, y: number)
	local bottom = Util.bodyBottom(model)
	if bottom then
		model:PivotTo(model:GetPivot() + Vector3.new(0, y - bottom, 0))
	end
end

local function humanoidModelOf(inst: Instance): Model?
	local model = inst:FindFirstAncestorOfClass("Model")
	while model and not model:FindFirstChildOfClass("Humanoid") do
		model = model:FindFirstAncestorOfClass("Model")
	end
	return model
end

-- A ground CFrame in front of the camera, facing the camera. Skips characters.
function Util.spotInFront(): CFrame
	local cam = workspace.CurrentCamera
	local camCF = cam.CFrame
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore = {}
	local hit
	for _ = 1, 16 do
		params.FilterDescendantsInstances = ignore
		hit = workspace:Raycast(camCF.Position, camCF.LookVector * 500, params)
		if not hit then
			break
		end
		local model = humanoidModelOf(hit.Instance)
		if not model and hit.Instance.Transparency < 1 then
			break
		end
		table.insert(ignore, model or hit.Instance)
		hit = nil
	end
	local pos = if hit then hit.Position else camCF.Position + camCF.LookVector * 15
	local toCam = Vector3.new(camCF.Position.X - pos.X, 0, camCF.Position.Z - pos.Z)
	if toCam.Magnitude < 1e-3 then
		toCam = Vector3.new(0, 0, 1)
	end
	-- snap to the nearest of the 4 compass directions, no odd angles
	local yaw = math.atan2(toCam.X, toCam.Z)
	yaw = math.floor(yaw / (math.pi / 2) + 0.5) * (math.pi / 2)
	return CFrame.new(pos) * CFrame.Angles(0, yaw, 0) * CFrame.Angles(0, math.pi, 0)
end

-- True if another character stands within `radius` studs (XZ) of pos.
local function occupied(pos: Vector3, radius: number, except: Model): boolean
	for _, inst in workspace:GetDescendants() do
		if inst:IsA("Humanoid") then
			local m = inst.Parent
			if m and m:IsA("Model") and m ~= except and not m:IsDescendantOf(except) then
				local p = m:GetPivot().Position
				if Vector2.new(p.X - pos.X, p.Z - pos.Z).Magnitude < radius then
					return true
				end
			end
		end
	end
	return false
end

-- Place in front of the camera; slide sideways (right, left, right…) until the spot is free.
function Util.placeInFront(model: Model)
	local base = Util.spotInFront()
	local cf = base
	for i = 0, 12 do
		local step = math.ceil(i / 2) * 4.5 * (if i % 2 == 1 then 1 else -1)
		cf = base * CFrame.new(step, 0, 0)
		if not occupied(cf.Position, 3.5, model) then
			break
		end
	end
	model:PivotTo(cf)
	Util.setBottom(model, cf.Position.Y)
end

-- Point the Studio camera at a model's front.
function Util.focusCamera(model: Model)
	local cam = workspace.CurrentCamera
	local cf, size = model:GetBoundingBox()
	local look = model:GetPivot().LookVector
	local dist = math.max(size.Y, size.X) * 1.6 + 4
	local eye = cf.Position + Vector3.new(look.X, 0, look.Z).Unit * dist + Vector3.new(0, size.Y * 0.15, 0)
	cam.CFrame = CFrame.lookAt(eye, cf.Position)
	cam.Focus = CFrame.new(cf.Position)
end

function Util.unlock(model: Model)
	for _, d in Util.ownDescendants(model) do
		if d:IsA("BasePart") then
			d.Locked = false
		end
	end
end

-------------------------------------------------------------------------------
-- Base64 (share codes survive XML / text files untouched)
-------------------------------------------------------------------------------
local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local B64_INDEX = {}
for i = 1, #B64 do
	B64_INDEX[string.byte(B64, i)] = i - 1
end

local B64_BYTE = {}
for i = 1, #B64 do
	B64_BYTE[i - 1] = string.byte(B64, i)
end

-- let Studio breathe during long loops (only where the caller can yield)
local function breathe(t0: number): number
	if os.clock() - t0 > 0.03 and coroutine.isyieldable() then
		task.wait()
		return os.clock()
	end
	return t0
end

function Util.base64Encode(s: string): string
	local n = #s
	local src = buffer.fromstring(s)
	local out = buffer.create(((n + 2) // 3) * 4)
	local o = 0
	local t0 = os.clock()
	for i = 0, n - 1, 3 do
		local a = buffer.readu8(src, i)
		local b = if i + 1 < n then buffer.readu8(src, i + 1) else nil
		local c = if i + 2 < n then buffer.readu8(src, i + 2) else nil
		local v = a * 65536 + (b or 0) * 256 + (c or 0)
		buffer.writeu8(out, o, B64_BYTE[v // 262144])
		buffer.writeu8(out, o + 1, B64_BYTE[(v // 4096) % 64])
		buffer.writeu8(out, o + 2, if b then B64_BYTE[(v // 64) % 64] else 61)
		buffer.writeu8(out, o + 3, if c then B64_BYTE[v % 64] else 61)
		o += 4
		if i % 98304 == 0 then
			t0 = breathe(t0)
		end
	end
	return buffer.tostring(out)
end

function Util.base64Decode(s: string): string?
	s = string.gsub(s, "[^%w%+/=]", "")
	local n = #s - #s % 4
	if n == 0 then
		return ""
	end
	local pad = 0
	if string.byte(s, n) == 61 then
		pad += 1
		if string.byte(s, n - 1) == 61 then
			pad += 1
		end
	end
	local src = buffer.fromstring(s)
	local out = buffer.create(n // 4 * 3)
	local o = 0
	local t0 = os.clock()
	for i = 0, n - 4, 4 do
		local v = (B64_INDEX[buffer.readu8(src, i)] or 0) * 262144
			+ (B64_INDEX[buffer.readu8(src, i + 1)] or 0) * 4096
			+ (B64_INDEX[buffer.readu8(src, i + 2)] or 0) * 64
			+ (B64_INDEX[buffer.readu8(src, i + 3)] or 0)
		buffer.writeu8(out, o, v // 65536)
		buffer.writeu8(out, o + 1, (v // 256) % 256)
		buffer.writeu8(out, o + 2, v % 256)
		o += 3
		if i % 131072 == 0 then
			t0 = breathe(t0)
		end
	end
	return buffer.readstring(out, 0, o - pad)
end

-------------------------------------------------------------------------------
-- LZ4 block decoder (Roblox binary .rbxm chunks are LZ4 compressed)
-------------------------------------------------------------------------------
-- Instance count a binary .rbxm declares in its header (checked before the
-- engine unpacks it: a few KB can hold a huge, highly compressible tree).
function Util.rbxmInstanceCount(bytes: string): number?
	if #bytes < 24 or string.sub(bytes, 1, 8) ~= "<roblox!" then
		return nil
	end
	return (string.unpack("<I4", bytes, 21))
end

-- Deepest parent chain in a binary .rbxm, read from its PRNT chunk before the
-- engine builds anything (Studio has crashed on trees a few hundred levels
-- deep). nil when it can't tell (zstd chunk, odd file).
function Util.rbxmMaxDepth(bytes: string): number?
	if #bytes < 32 or string.sub(bytes, 1, 8) ~= "<roblox!" then
		return nil
	end
	local p = 33
	while p + 16 <= #bytes do
		local name = string.sub(bytes, p, p + 3)
		local comp = string.unpack("<I4", bytes, p + 4)
		local uncomp = string.unpack("<I4", bytes, p + 8)
		local dataStart = p + 16
		local nextP = dataStart + (if comp == 0 then uncomp else comp)
		if name == "PRNT" then
			local chunk
			if comp == 0 then
				chunk = string.sub(bytes, dataStart, dataStart + uncomp - 1)
			elseif string.sub(bytes, dataStart, dataStart + 3) == "\x28\xB5\x2F\xFD" then
				return nil -- zstd: not decoded here
			else
				chunk = Util.lz4Block(bytes, dataStart, comp, uncomp)
			end
			local count = string.unpack("<I4", chunk, 2)
			if 5 + count * 8 > #chunk then
				return nil
			end
			-- referent arrays: big-endian ints split into byte planes, zigzag, delta
			local function readRefs(base: number): { number }
				local out, acc = table.create(count), 0
				for i = 0, count - 1 do
					local v = string.byte(chunk, base + i) * 16777216
						+ string.byte(chunk, base + count + i) * 65536
						+ string.byte(chunk, base + 2 * count + i) * 256
						+ string.byte(chunk, base + 3 * count + i)
					local n = if v % 2 == 1 then -((v + 1) // 2) else v // 2
					acc += n
					out[i + 1] = acc
				end
				return out
			end
			local children = readRefs(6)
			local parents = readRefs(6 + count * 4)
			local parentOf = {}
			for i = 1, count do
				parentOf[children[i]] = parents[i]
			end
			local depthOf, maxDepth = {}, 0
			for i = 1, count do
				-- walk up until a known depth (iterative: no recursion on deep chains)
				local chain, node, d = {}, children[i], 0
				while node ~= nil and node >= 0 and depthOf[node] == nil and #chain <= count do
					table.insert(chain, node)
					node = parentOf[node]
				end
				d = if node ~= nil and node >= 0 then depthOf[node] or 0 else 0
				for k = #chain, 1, -1 do
					d += 1
					depthOf[chain[k]] = d
				end
				if d > maxDepth then
					maxDepth = d
				end
			end
			return maxDepth
		end
		if name == "END\0" then
			break
		end
		p = nextP
	end
	return nil
end

Util.MAX_UNPACKED = 64 * 1024 * 1024 -- decompression bomb guard (a chunk claiming GBs)

function Util.lz4Block(src: string, pos: number, len: number, outLen: number): string
	if outLen < 0 or outLen > Util.MAX_UNPACKED then
		error("chunk too large", 0)
	end
	local out = buffer.create(outLen)
	local op = 0
	local i = pos
	local stop = pos + len
	while i < stop do
		local token = string.byte(src, i)
		i += 1
		local litLen = bit32.rshift(token, 4)
		if litLen == 15 then
			repeat
				local b = string.byte(src, i)
				i += 1
				litLen += b
			until b ~= 255
		end
		if litLen > 0 then
			buffer.writestring(out, op, string.sub(src, i, i + litLen - 1))
			op += litLen
			i += litLen
		end
		if i >= stop then
			break
		end
		local offset = string.byte(src, i) + string.byte(src, i + 1) * 256
		i += 2
		local matchLen = bit32.band(token, 15)
		if matchLen == 15 then
			repeat
				local b = string.byte(src, i)
				i += 1
				matchLen += b
			until b ~= 255
		end
		matchLen += 4
		local from = op - offset
		for k = 0, matchLen - 1 do
			buffer.writeu8(out, op + k, buffer.readu8(out, from + k))
		end
		op += matchLen
	end
	return buffer.tostring(out)
end

-- Roblox web-backed calls (catalog, bundles, avatars) get rate-limited (HTTP 429)
-- when browsing quickly. pcall with a couple of spaced retries for those errors only.
function Util.isRateLimit(err): boolean
	local s = string.lower(tostring(err))
	return s:find("429", 1, true) ~= nil
		or s:find("too many", 1, true) ~= nil
		or s:find("http 5", 1, true) ~= nil
		or s:find("timed out", 1, true) ~= nil
		or s:find("timeout", 1, true) ~= nil
end

-- JSONDecode for data from outside (share codes, proxy / relay responses):
-- refuses nesting deeper than maxDepth (default 32) before the engine parses it,
-- so a crafted "[[[[...]]]]" can't push the decoder's recursion. (ok, value | err)
function Util.jsonDecode(s: string, maxDepth: number?): (boolean, any)
	if type(s) ~= "string" then
		return false, "not a string"
	end
	local limit = maxDepth or 32
	local depth, inString, i, n = 0, false, 1, #s
	while i <= n do
		local c = string.byte(s, i)
		if inString then
			if c == 92 then -- backslash: skip the escaped char
				i += 1
			elseif c == 34 then
				inString = false
			end
		elseif c == 34 then
			inString = true
		elseif c == 91 or c == 123 then
			depth += 1
			if depth > limit then
				return false, "JSON nested too deeply"
			end
		elseif c == 93 or c == 125 then
			depth -= 1
		end
		i += 1
	end
	return pcall(game:GetService("HttpService").JSONDecode, game:GetService("HttpService"), s)
end

-- Text that goes inside a Lua long comment / string in a generated script:
-- break any closing bracket sequence so it can't end the comment early.
function Util.commentSafe(s: string): string
	return (string.gsub(tostring(s), "%](=*)%]", "] %1]"))
end

function Util.pcallRetry(fn, ...)
	local r
	for attempt = 1, 3 do
		r = table.pack(pcall(fn, ...))
		if r[1] or not Util.isRateLimit(r[2]) or attempt == 3 then
			break
		end
		task.wait(attempt * 1.5)
	end
	return table.unpack(r, 1, r.n)
end

-- Like pcallRetry but rethrows the final error (for code that already pcalls).
function Util.retry(fn, ...)
	local r = table.pack(Util.pcallRetry(fn, ...))
	if not r[1] then
		error(r[2], 0)
	end
	return table.unpack(r, 2, r.n)
end

return Util
