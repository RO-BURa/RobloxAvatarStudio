-- Persistent plugin data in plugin settings
-- (%LOCALAPPDATA%\Roblox\<UserId>\InstalledPlugins\0\settings.json, shared by all
-- local plugins, so every key is prefixed):
--   AvatarStudio_v1           prefs, favorites, recent, windows, colors...
--   AvatarStudio_outfits      ids of the avatars saved on this PC (newest first)
--   AvatarStudio_outfit_<id>  one saved avatar each
-- Avatars live in their own keys so that saving prefs (often) never rewrites
-- them, and two Studio windows don't wipe each other's saved avatars: the id
-- list is re-read and merged right before every change to it.
local HttpService = game:GetService("HttpService")
local Util = require(script.Parent.Util)

local KEY = "AvatarStudio_v1"
local OUTFIT_INDEX = "AvatarStudio_outfits"
local OUTFIT_PREFIX = "AvatarStudio_outfit_"
local MAX_RECENT = 60

local DEFAULT_PREFS = {
	rigType = "R15",
	importKind = "User",
	-- shop filters
	sort = "Relevance",
	creatorMode = "all", -- all | roblox | community | name
	creatorName = "",
	minPrice = 0,
	priceMax = -1, -- -1 = no upper limit (replaces the old maxPrice, where 1000 meant no limit)
	freeOnly = false,
	includeOffsale = false,
	limitedOnly = false,
	filterAdvancedOpen = false,
	-- editor
	limitScales = true,
	-- windows
	quickBar = true,
	-- rigs / previews
	newRigMode = "ask", -- ask | R15 | R6
	previewAvatar = "dummy", -- dummy | me
	preview3D = false,
	bypassLimits = false,
	mainTab = "market",
	lockScale = true,
	refineFree = false,
	language = "auto", -- auto | ko | en
	webMode = "auto", -- roblox.com web APIs: auto (local relay, then proxy site) | proxy | off
	proxyTemplate = "", -- proxy website URL template; "" = roproxy (see LocalRobloxRelay)
	apiEnabled = true, -- expose the external API on _G
	apiName = "AvatarStudio_akspp", -- _G key for the external API (see Api.DEFAULT_NAME)
	relayPort = 0, -- 0 = scan 22600-22609
	creatorId = 0, -- set when the creator came from an item page (user or group id)
	creatorType = "", -- "User" | "Group"
	quickBarCollapsed = false,
}

return function(plugin)
	local Store = {}
	Store.changed = Util.Signal()

	local okGet, data = pcall(plugin.GetSetting, plugin, KEY)
	if not okGet or type(data) ~= "table" then
		data = {}
	end
	-- a hand-edited / corrupted settings file must not break the plugin
	for _, k in { "favorites", "outfits", "recent", "windows", "customColors", "emoteFavorites", "recentUsers", "prefs" } do
		if type(data[k]) ~= "table" then
			data[k] = {}
		end
	end
	-- data.windows: [id] = {mode, x, y, w, h}; customColors: hex strings
	-- data.myAvatar = {userId, saved, desc} (serialized HumanoidDescription)
	for k, v in DEFAULT_PREFS do
		if data.prefs[k] == nil or type(data.prefs[k]) ~= type(v) then
			data.prefs[k] = v
		end
	end
	if data.prefs.webMode == "roproxy" then
		data.prefs.webMode = "proxy" -- renamed: any proxy website, roproxy by default
	end
	Store.data = data

	local saveQueued = false
	function Store.save()
		Store.changed:Fire()
		if saveQueued then
			return
		end
		saveQueued = true
		task.delay(0.3, function()
			saveQueued = false
			local copy = table.clone(data)
			copy.outfits = nil -- stored under their own keys
			local ok, err = pcall(plugin.SetSetting, plugin, KEY, copy)
			if not ok then
				warn("[Avatar Studio] settings save failed: " .. tostring(err))
			end
		end)
	end

	function Store.pref(key: string)
		return data.prefs[key]
	end

	function Store.setPref(key: string, value)
		data.prefs[key] = value
		Store.save()
	end

	function Store.resetFilters()
		for _, k in { "sort", "creatorMode", "creatorName", "minPrice", "priceMax", "freeOnly", "includeOffsale", "limitedOnly" } do
			data.prefs[k] = DEFAULT_PREFS[k]
		end
		Store.save()
	end

	local function slim(item)
		return {
			Id = item.Id,
			ItemType = item.ItemType,
			Name = item.Name,
			AssetType = item.AssetType,
			BundleType = item.BundleType,
			Price = item.Price,
			OffSale = item.OffSale,
			CreatorName = item.CreatorName,
			Limited = item.Limited,
			InGameOnly = item.InGameOnly,
			Resale = item.Resale,
		}
	end

	local function indexOf(list, id, itemType)
		for i, f in list do
			if f.Id == id and f.ItemType == itemType then
				return i
			end
		end
		return nil
	end

	Store.slim = slim

	function Store.toggleEmoteFavorite(item): boolean
		local i = indexOf(data.emoteFavorites, item.Id, item.ItemType)
		if i then
			table.remove(data.emoteFavorites, i)
			Store.save()
			return false
		end
		table.insert(data.emoteFavorites, 1, slim(item))
		Store.save()
		return true
	end

	function Store.isEmoteFavorite(id: number, itemType: string): boolean
		return indexOf(data.emoteFavorites, id, itemType) ~= nil
	end

	function Store.isFavorite(id: number, itemType: string): boolean
		return indexOf(data.favorites, id, itemType) ~= nil
	end

	function Store.toggleFavorite(item): boolean
		local i = indexOf(data.favorites, item.Id, item.ItemType)
		if i then
			table.remove(data.favorites, i)
			Store.save()
			return false
		end
		table.insert(data.favorites, 1, slim(item))
		Store.save()
		return true
	end

	function Store.pushRecent(item)
		local i = indexOf(data.recent, item.Id, item.ItemType)
		if i then
			table.remove(data.recent, i)
		end
		table.insert(data.recent, 1, slim(item))
		while #data.recent > MAX_RECENT do
			table.remove(data.recent)
		end
		Store.save()
	end

	function Store.clearRecent()
		table.clear(data.recent)
		Store.save()
	end

	-- Saved avatars ---------------------------------------------------------
	local function getSetting(key: string)
		local ok, v = pcall(plugin.GetSetting, plugin, key)
		return if ok then v else nil
	end
	local function setSetting(key: string, value): boolean
		local ok, err = pcall(plugin.SetSetting, plugin, key, value)
		if not ok then
			warn("[Avatar Studio] settings save failed: " .. tostring(err))
		end
		return ok
	end
	local function readIndex(): { string }
		local ids = getSetting(OUTFIT_INDEX)
		local out = {}
		if type(ids) == "table" then
			for _, id in ids do
				if type(id) == "string" and not table.find(out, id) then
					table.insert(out, id)
				end
			end
		end
		return out
	end
	-- ids as currently stored (cheap: used to notice saves from another window)
	function Store.outfitIds(): { string }
		return readIndex()
	end
	local outfitCache = {} -- id -> entry
	-- rebuilds Store.data.outfits from the settings (picks up other windows' saves)
	function Store.reloadOutfits()
		local list = {}
		for _, id in readIndex() do
			local entry = outfitCache[id] or getSetting(OUTFIT_PREFIX .. id)
			if type(entry) == "table" and entry.data then
				entry.id = id
				outfitCache[id] = entry
				table.insert(list, entry)
			end
		end
		data.outfits = list
	end
	local function newId(): string
		return (string.gsub(HttpService:GenerateGUID(false), "-", "")):sub(1, 16)
	end
	function Store.addOutfit(name: string, serialized, view, extras: string?, rigType: string?)
		local id = newId()
		local entry = { name = name, data = serialized, created = os.time(), view = view, extras = extras, rigType = rigType }
		if setSetting(OUTFIT_PREFIX .. id, entry) then
			local ids = readIndex() -- latest list, so another window's saves stay
			table.insert(ids, 1, id)
			setSetting(OUTFIT_INDEX, ids)
			outfitCache[id] = entry
		end
		Store.reloadOutfits()
		Store.changed:Fire()
	end

	function Store.removeOutfit(index: number)
		local entry = data.outfits[index]
		if not entry or not entry.id then
			return
		end
		local ids = readIndex()
		local at = table.find(ids, entry.id)
		if at then
			table.remove(ids, at)
		end
		setSetting(OUTFIT_INDEX, ids)
		setSetting(OUTFIT_PREFIX .. entry.id, nil)
		outfitCache[entry.id] = nil
		Store.reloadOutfits()
		Store.changed:Fire()
	end

	-- one-time move from the old layout (all avatars inside AvatarStudio_v1)
	if #data.outfits > 0 then
		local existing = readIndex()
		local ids = {}
		for _, o in data.outfits do
			if type(o) == "table" and o.data then
				local id = newId()
				if setSetting(OUTFIT_PREFIX .. id, o) then
					table.insert(ids, id)
				end
			end
		end
		for _, id in existing do
			table.insert(ids, id)
		end
		if setSetting(OUTFIT_INDEX, ids) then
			data.outfits = {}
			Store.save()
		end
	end
	Store.reloadOutfits()

	function Store.addCustomColor(hex: string)
		local i = table.find(data.customColors, hex)
		if i then
			table.remove(data.customColors, i)
		end
		table.insert(data.customColors, 1, hex)
		while #data.customColors > 12 do
			table.remove(data.customColors)
		end
		Store.save()
	end

	Store.KEY = KEY

	function Store.window(id: string)
		data.windows[id] = data.windows[id] or { mode = "dock" }
		return data.windows[id]
	end

	-- Approximate size of what we store, in bytes.
	-- Every plugin-settings key this plugin writes, with its size (JSON bytes),
	-- for the Saved data section. Outfit keys come with one child per avatar.
	local function jsonBytes(v): number
		local ok, json = pcall(HttpService.JSONEncode, HttpService, v)
		return if ok then #json else 0
	end
	function Store.keyInfo()
		local main = table.clone(data)
		main.outfits = nil
		local ids = readIndex()
		local children, outfitBytes = {}, 0
		for _, id in ids do
			local entry = outfitCache[id] or getSetting(OUTFIT_PREFIX .. id)
			if type(entry) == "table" then
				local b = jsonBytes(entry)
				outfitBytes += b
				table.insert(children, { key = OUTFIT_PREFIX .. id, name = tostring(entry.name or "?"), bytes = b, extras = entry.extras ~= nil })
			end
		end
		return {
			{ key = KEY, kind = "main", bytes = jsonBytes(main) },
			{ key = OUTFIT_INDEX, kind = "index", bytes = jsonBytes(ids), count = #ids },
			{ key = OUTFIT_PREFIX .. "<ID>", kind = "outfits", bytes = outfitBytes, count = #children, children = children },
		}
	end
	Store.OUTFIT_PREFIX = OUTFIT_PREFIX

	function Store.sizeBytes(): number
		local ok, json = pcall(HttpService.JSONEncode, HttpService, data)
		return if ok then #json else 0
	end

	return Store
end
