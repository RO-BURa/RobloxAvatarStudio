--[[
	Public API for scripts, other plugins and AI tools (command bar, Studio MCP).
	Exposed as _G[<name>] when Settings > External API is on (default name
	"AvatarStudio_akspp"). See docs/API.md.

	Every function returns (ok, result) or (false, errorMessage) and never throws,
	so callers can do:   local ok, rig = api.newRig()   if not ok then warn(rig) end
	Functions that take opts.rig make that rig the plugin's current target.
]]
local Selection = game:GetService("Selection")

local Catalog = require(script.Parent.Catalog)
local Anim = require(script.Parent.Anim)
local Avatars = require(script.Parent.Avatars)
local VERSION = require(script.Parent.Version)

local Api = {}
Api.API_VERSION = 1
Api.DEFAULT_NAME = "AvatarStudio_akspp"

function Api.create(ctx)
	local Rig, Store = ctx.Rig, ctx.Store
	local api = { version = VERSION, apiVersion = Api.API_VERSION }

	-- fn returns (true, result) / (false, err); thrown errors become (false, message)
	local function wrap(fn)
		return function(...)
			local r = table.pack(pcall(fn, ...))
			if not r[1] then
				return false, tostring(r[2])
			end
			return table.unpack(r, 2, r.n)
		end
	end

	local function isRig(v): boolean
		return typeof(v) == "Instance" and v:IsA("Model") and v:FindFirstChildOfClass("Humanoid") ~= nil
	end

	-- opts.rig (if any) becomes the target; returns the target rig
	local function useRig(rig: any): Model
		if rig ~= nil then
			if not isRig(rig) then
				error("rig must be a Model with a Humanoid", 0)
			end
			if Rig.target ~= rig then
				Selection:Set({ rig })
				Rig.setTarget(rig)
			end
		end
		if not Rig.target then
			error("no target rig: select one in the Explorer, or pass opts.rig", 0)
		end
		return Rig.target :: Model
	end

	-- catalog item for an id; kind "Asset" | "Bundle" | nil (try asset, then bundle)
	local function resolveItem(id: any, kind: string?)
		local n = tonumber(id)
		if not n then
			error("item id must be a number", 0)
		end
		if kind ~= "Bundle" then
			local d = Catalog.itemDetails(n, "Asset")
			if d and d.AssetType then
				return d
			end
		end
		if kind ~= "Asset" then
			local b = Catalog.itemDetails(n, "Bundle")
			if b then
				return b
			end
		end
		error(("catalog item %d not found"):format(n), 0)
	end

	local function plainItem(item)
		return {
			id = item.Id,
			itemType = item.ItemType,
			name = item.Name,
			assetType = item.AssetType,
			bundleType = item.BundleType,
			price = item.Price,
			offSale = item.OffSale,
			creatorName = item.CreatorName,
		}
	end

	---------------------------------------------------------------------------
	-- Rigs
	---------------------------------------------------------------------------
	api.getTarget = wrap(function()
		return true, Rig.target
	end)

	api.getTargets = wrap(function()
		return true, Rig.allTargets()
	end)

	api.setTarget = wrap(function(rig)
		return true, useRig(rig)
	end)

	-- opts: rigType "R15" | "R6", description (HumanoidDescription), name, position (Vector3)
	api.newRig = wrap(function(opts)
		opts = opts or {}
		local rigType = if opts.rigType == "R6" then "R6" else "R15"
		local desc = opts.description
		if desc ~= nil and not (typeof(desc) == "Instance" and desc:IsA("HumanoidDescription")) then
			error("opts.description must be a HumanoidDescription", 0)
		end
		local model, err = Rig.newRig(rigType, if desc then desc:Clone() else nil, opts.name)
		if not model then
			return false, err
		end
		if typeof(opts.position) == "Vector3" then
			model:PivotTo(CFrame.new(opts.position))
		end
		return true, model
	end)

	---------------------------------------------------------------------------
	-- Wearing
	---------------------------------------------------------------------------
	local function setWorn(id, opts, wear: boolean)
		opts = opts or {}
		local item = resolveItem(id, opts.kind)
		if not Rig.isSupported(item) then
			error(("a rig can't wear this type: %s"):format(tostring(item.AssetType or item.BundleType)), 0)
		end
		local function mutate(desc)
			if item.ItemType == "Bundle" then
				Rig.setBundle(desc, item.Id, wear)
			else
				Rig.setAsset(desc, item.Id, item.AssetType, wear)
			end
		end
		local label = (if wear then "Wear " else "Take off ") .. item.Id
		if item.ItemType ~= "Bundle" and item.AssetType == "Gear" then
			-- gear is a Tool in the rig, not part of the description
			useRig(opts.rig)
			local ok, err = Rig.setGearAll(item.Id, wear)
			if not ok then
				return false, err
			end
			return true, plainItem(item)
		end
		if opts.rig then
			useRig(opts.rig)
			local ok, err = Rig.edit(label, mutate)
			if not ok then
				return false, err
			end
		else
			useRig(nil)
			-- no rig given: every selected rig, like the marketplace does
			local ok, err = Rig.editAll(label, function(desc)
				mutate(desc)
			end)
			if not ok then
				return false, err
			end
		end
		return true, plainItem(item)
	end

	-- opts: rig, kind ("Asset" | "Bundle")
	api.wear = wrap(function(id, opts)
		return setWorn(id, opts, true)
	end)

	api.takeOff = wrap(function(id, opts)
		return setWorn(id, opts, false)
	end)

	-- { {id, assetType}, ... } of the rig (default: target)
	api.wearing = wrap(function(rig)
		local model = if rig ~= nil then rig else Rig.target
		if not isRig(model) then
			error("no rig", 0)
		end
		return true, Rig.wearing(Rig.descriptionOf(model), model)
	end)

	api.getDescription = wrap(function(rig)
		local model = if rig ~= nil then rig else Rig.target
		if not isRig(model) then
			error("no rig", 0)
		end
		return true, Rig.descriptionOf(model)
	end)

	-- one undo step; custom accessories / tools stay
	api.applyDescription = wrap(function(desc, rig)
		if not (typeof(desc) == "Instance" and desc:IsA("HumanoidDescription")) then
			error("desc must be a HumanoidDescription", 0)
		end
		useRig(rig)
		local ok, err = Rig.apply(desc:Clone(), "Apply description (API)")
		return ok, if ok then Rig.target else err
	end)

	-- kind "User" (username, @name or user id) | "Outfit" (outfit id) | "Bundle" (bundle id)
	-- returns { description, name }; opts.apply = true also applies it (opts.rig)
	api.loadAvatar = wrap(function(kind, value, opts)
		opts = opts or {}
		if kind ~= "User" and kind ~= "Outfit" and kind ~= "Bundle" then
			error('kind must be "User", "Outfit" or "Bundle"', 0)
		end
		local desc, nameOrErr = Rig.fetchDescription(kind, tostring(value))
		if not desc then
			return false, nameOrErr
		end
		if opts.apply then
			useRig(opts.rig)
			local ok, err = Rig.apply(desc:Clone(), "Load avatar (API)")
			if not ok then
				return false, err
			end
		end
		return true, { description = desc, name = nameOrErr }
	end)

	---------------------------------------------------------------------------
	-- Catalog
	---------------------------------------------------------------------------
	-- spec: keyword, category, sub, sort, creator, includeOffsale, freeOnly,
	-- minPrice, maxPrice, limit (default 30). See api.categories() for ids.
	api.search = wrap(function(spec)
		spec = table.clone(spec or {})
		local limit = math.clamp(tonumber(spec.limit) or 30, 1, 120)
		local pager, err = Catalog.search(spec)
		if not pager then
			return false, err
		end
		local out = {}
		local items = pager.items
		while true do
			for _, item in items do
				if #out >= limit then
					break
				end
				table.insert(out, plainItem(item))
			end
			if #out >= limit or pager.finished then
				break
			end
			items = pager.nextPage()
			if not items then
				break
			end
		end
		return true, out
	end)

	api.itemDetails = wrap(function(id, kind)
		return true, plainItem(resolveItem(id, kind))
	end)

	api.categories = wrap(function()
		local out = {}
		for _, c in Catalog.CATEGORIES do
			local subs = {}
			for _, s in c.subs or {} do
				table.insert(subs, { id = s.id, label = s.label })
			end
			table.insert(out, { id = c.id, label = c.label, subs = subs })
		end
		return true, out
	end)

	---------------------------------------------------------------------------
	-- Animation
	---------------------------------------------------------------------------
	-- opts: rig, loop (boolean)
	api.playEmote = wrap(function(id, opts)
		opts = opts or {}
		local item = resolveItem(id, "Asset")
		if not Anim.isEmote(item) then
			error(("%d is not an emote"):format(item.Id), 0)
		end
		local model = useRig(opts.rig)
		if opts.loop ~= nil then
			Anim.setLoop(opts.loop == true)
		end
		local ok, err = Anim.playEmote(model, item)
		return ok, if ok then plainItem(item) else err
	end)

	api.stopAnimation = wrap(function()
		Anim.stop()
		return true, nil
	end)

	---------------------------------------------------------------------------
	-- Events
	---------------------------------------------------------------------------
	-- event: "changed" (target rig, selection or its look changed) | "animation"
	-- (animation state: {playing, paused, name, loop, speed}). Returns a function
	-- that disconnects. Handler errors are caught and warned.
	api.on = wrap(function(event, callback)
		if type(callback) ~= "function" then
			error("callback must be a function", 0)
		end
		local signal = if event == "changed" then Rig.changed elseif event == "animation" then Anim.changed else nil
		if not signal then
			error(("unknown event %s (changed | animation)"):format(tostring(event)), 0)
		end
		local c = signal:Connect(function(...)
			local ok, err = pcall(callback, ...)
			if not ok then
				warn("[Avatar Studio API] " .. tostring(event) .. " handler:", err)
			end
		end)
		return true, function()
			c:Disconnect()
		end
	end)

	---------------------------------------------------------------------------
	-- Saved avatars
	---------------------------------------------------------------------------
	-- opts: where "pc" (default) | "place", rig, includeCustom (default true)
	api.saveOutfit = wrap(function(name, opts)
		opts = opts or {}
		if type(name) ~= "string" or name == "" then
			error("name must be a non-empty string", 0)
		end
		local model = useRig(opts.rig)
		local desc = Rig.descriptionOf(model)
		if not desc then
			error("the rig has no HumanoidDescription", 0)
		end
		if opts.where == "place" then
			local saved = Rig.saveToPlace(name, desc)
			if saved then
				saved:SetAttribute("AS_RigType", Rig.saveTypeOf(model))
				local list = Rig.captureForSave(model, opts.includeCustom ~= false)
				if #list > 0 then
					local folder = Instance.new("Folder")
					folder.Name = "AS_Extras"
					for _, inst in list do
						inst.Parent = folder
					end
					folder.Parent = saved
				end
			end
			return saved ~= nil, if saved then name else "couldn't find / create the place folder"
		end
		-- non-standard rigs are saved whole (see Rig.captureForSave)
		local extras = Rig.packExtras(Rig.captureForSave(model, opts.includeCustom ~= false))
		Store.addOutfit(name, Rig.serialize(desc), nil, extras, Rig.saveTypeOf(model))
		return true, name
	end)

	-- where "pc" (default) | "place"  ->  { {name, id?, created?} }
	api.listOutfits = wrap(function(where)
		local out = {}
		if where == "place" then
			for _, d in Rig.placeOutfits() do
				table.insert(out, { name = d.Name, rigType = d:GetAttribute("AS_RigType") })
			end
		else
			Store.reloadOutfits()
			for _, o in Store.data.outfits do
				table.insert(out, { name = o.name, id = o.id, created = o.created, rigType = o.rigType })
			end
		end
		return true, out
	end)

	-- nameOrId: a saved avatar's name or (pc) id. opts: where, rig
	api.applyOutfit = wrap(function(nameOrId, opts)
		opts = opts or {}
		local desc, extras
		if opts.where == "place" then
			for _, d in Rig.placeOutfits() do
				if d.Name == nameOrId then
					desc = d:Clone()
					local f = desc:FindFirstChild("AS_Extras")
					if f then
						extras = Rig.packExtras(f:GetChildren())
						f:Destroy()
					end
					break
				end
			end
		else
			Store.reloadOutfits()
			for _, o in Store.data.outfits do
				if o.name == nameOrId or o.id == nameOrId then
					desc = Rig.deserialize(o.data)
					extras = o.extras
					break
				end
			end
		end
		if not desc then
			error(("no saved avatar named %s"):format(tostring(nameOrId)), 0)
		end
		local model = useRig(opts.rig)
		local ok, err = Rig.apply(desc, "Apply avatar (API)", if extras then Rig.unpackExtras(extras) else nil)
		if not ok then
			return false, err
		end
		return true, model
	end)

	---------------------------------------------------------------------------
	-- Share codes
	---------------------------------------------------------------------------
	-- AVS1 code of the rig's look (custom accessories / tools included)
	api.shareCode = wrap(function(rig, name)
		local model = if rig ~= nil then rig else Rig.target
		if not isRig(model) then
			error("no rig", 0)
		end
		local desc = Rig.descriptionOf(model)
		local extras = Rig.packExtras(Rig.captureForSave(model, true))
		return true, Avatars.toCode(name or model.Name, Rig.serialize(desc), extras, Rig.saveTypeOf(model))
	end)

	-- returns { description, name }; opts.apply (default true), opts.rig,
	-- opts.keepScripts (default false: scripts in a code's custom items are removed)
	api.importCode = wrap(function(code, opts)
		opts = opts or {}
		local got, err = Avatars.fromCode(tostring(code))
		if not got then
			return false, err
		end
		local desc = Rig.deserialize(got.data)
		if opts.apply ~= false then
			local model = useRig(opts.rig)
			local list = if got.extras then Rig.sanitizeImported(Rig.unpackExtras(got.extras)) else nil
			if list and opts.keepScripts ~= true then
				list = Rig.stripScripts(list)
			end
			local ok, applyErr = Rig.apply(desc:Clone(), "Import code (API)", list)
			if not ok then
				return false, applyErr
			end
		end
		return true, { description = desc, name = got.name }
	end)

	---------------------------------------------------------------------------
	-- UI
	---------------------------------------------------------------------------
	-- tab: "market" | "edit" | "avatars"
	api.open = wrap(function(tab)
		tab = tab or "market"
		if tab ~= "market" and tab ~= "edit" and tab ~= "avatars" then
			error('tab must be "market", "edit" or "avatars"', 0)
		end
		ctx.selectTab(tab)
		return true, tab
	end)

	-- short reference, handy for AI tools: print(select(2, api.help()))
	api.help = wrap(function()
		return true, table.concat({
			("Avatar Studio %s API v%d. Every call returns (ok, result | error)."):format(VERSION, Api.API_VERSION),
			"getTarget() / getTargets() / setTarget(rig)",
			"newRig({rigType='R15'|'R6', description, name, position})",
			"wear(id, {rig, kind='Asset'|'Bundle'}) / takeOff(id, {rig, kind})",
			"wearing(rig?) -> {{id, assetType}} / getDescription(rig?) / applyDescription(desc, rig?)",
			"loadAvatar('User'|'Outfit'|'Bundle', value, {apply, rig}) -> {description, name}",
			"search({keyword, category, sub, sort, creator, includeOffsale, freeOnly, minPrice, maxPrice, limit})",
			"itemDetails(id, kind?) / categories()",
			"playEmote(id, {rig, loop}) / stopAnimation()",
			"saveOutfit(name, {where='pc'|'place', rig, includeCustom}) / listOutfits(where?) / applyOutfit(nameOrId, {where, rig})",
			"shareCode(rig?, name?) / importCode(code, {apply=true, rig})",
			"on('changed'|'animation', fn) -> disconnect()",
			"open('market'|'edit'|'avatars')",
		}, "\n")
	end)

	return api
end

return Api
