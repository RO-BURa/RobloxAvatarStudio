-- Marketplace search via AvatarEditorService (works inside Studio plugins).
local AvatarEditorService = game:GetService("AvatarEditorService")
local Util = require(script.Parent.Util)

local Catalog = {}

Catalog.PRICE_MAX = 1000 -- price slider top end (dragging it there means "no upper limit")
Catalog.NO_LIMIT = -1 -- maxPrice value for "no upper limit"; typed prices can go above PRICE_MAX
Catalog.PRICE_TYPED_MAX = 10000000

function Catalog.hasMaxPrice(maxP: number?): boolean
	return type(maxP) == "number" and maxP >= 0
end

Catalog.CATEGORIES = {
	{ id = "hair", label = "헤어", icon = "head-female", assets = { "HairAccessory" } },
	{ id = "hats", label = "모자", icon = "hat-fedora", assets = { "Hat" } },
	{
		id = "accessories",
		label = "악세서리",
		icon = "necklace",
		assets = { "FaceAccessory", "NeckAccessory", "ShoulderAccessory", "FrontAccessory", "BackAccessory", "WaistAccessory" },
		subs = {
			{ id = "face", label = "얼굴", assets = { "FaceAccessory" } },
			{ id = "neck", label = "목", assets = { "NeckAccessory" } },
			{ id = "shoulder", label = "어깨", assets = { "ShoulderAccessory" } },
			{ id = "front", label = "앞", assets = { "FrontAccessory" } },
			{ id = "back", label = "등", assets = { "BackAccessory" } },
			{ id = "waist", label = "허리", assets = { "WaistAccessory" } },
		},
	},
	{
		id = "tops",
		label = "상의",
		icon = "jacket",
		assets = { "TShirtAccessory", "ShirtAccessory", "JacketAccessory", "SweaterAccessory" },
		subs = {
			{ id = "tshirt", label = "티셔츠", assets = { "TShirtAccessory" } },
			{ id = "shirt", label = "셔츠", assets = { "ShirtAccessory" } },
			{ id = "jacket", label = "재킷", assets = { "JacketAccessory" } },
			{ id = "sweater", label = "스웨터", assets = { "SweaterAccessory" } },
		},
	},
	{
		id = "bottoms",
		label = "하의",
		icon = "pants",
		assets = { "PantsAccessory", "ShortsAccessory", "DressSkirtAccessory" },
		subs = {
			{ id = "pants", label = "바지", assets = { "PantsAccessory" } },
			{ id = "shorts", label = "반바지", assets = { "ShortsAccessory" } },
			{ id = "skirt", label = "치마·드레스", assets = { "DressSkirtAccessory" } },
		},
	},
	{ id = "shoes", label = "신발", icon = "shoe", bundles = { "Shoes" } },
	{
		id = "classic",
		label = "클래식 옷",
		icon = "shirt-2d-text",
		assets = { "Shirt", "Pants", "TShirt" },
		subs = {
			{ id = "cshirt", label = "셔츠", assets = { "Shirt" } },
			{ id = "cpants", label = "바지", assets = { "Pants" } },
			{ id = "ctshirt", label = "티셔츠", assets = { "TShirt" } },
		},
	},
	{
		id = "heads",
		label = "머리·얼굴",
		icon = "head-male",
		bundles = { "DynamicHead" },
		subs = {
			{ id = "dyn", label = "머리", bundles = { "DynamicHead" } },
			{ id = "brows", label = "눈썹·속눈썹", assets = { "EyebrowAccessory", "EyelashAccessory" } },
		},
	},
	{
		id = "bodies",
		label = "몸",
		icon = "person-standing",
		bundles = { "BodyParts" },
		subs = {
			{ id = "bodyall", label = "캐릭터", bundles = { "BodyParts" } },
			-- single body parts are only sold inside bundles, so they need IncludeOffSale
			{ id = "bhead", label = "머리", assets = { "DynamicHead" }, offsale = true, defaultSort = "MostFavorited" },
			{ id = "btorso", label = "몸통", assets = { "Torso" }, offsale = true, defaultSort = "MostFavorited" },
			{ id = "barms", label = "팔", assets = { "LeftArm", "RightArm" }, offsale = true, defaultSort = "MostFavorited" },
			{ id = "blegs", label = "다리", assets = { "LeftLeg", "RightLeg" }, offsale = true, defaultSort = "MostFavorited" },
		},
	},
	{ id = "anims", label = "애니메이션", icon = "person-running", bundles = { "Animations" } },
	{ id = "emotes", label = "감정표현", icon = "person-jumping", assets = { "EmoteAnimation" } },
	-- catalog tools; worn as a Tool in the rig (Rig.setGearAll)
	{ id = "gear", label = "기어", icon = "sword", assets = { "Gear" } },
}

-- A category's own search ("All" chip) covers every sub-category: its asset /
-- bundle types are the union of the subs', and if any sub needs off-sale items
-- (single body parts) or a default sort, the category does too.
for _, cat in Catalog.CATEGORIES do
	if cat.subs then
		local assets, bundles, seenA, seenB = {}, {}, {}, {}
		for _, s in cat.subs do
			for _, a in s.assets or {} do
				if not seenA[a] then
					seenA[a] = true
					table.insert(assets, a)
				end
			end
			for _, b in s.bundles or {} do
				if not seenB[b] then
					seenB[b] = true
					table.insert(bundles, b)
				end
			end
			if s.offsale then
				cat.offsale = true
			end
			if s.defaultSort and not cat.defaultSort then
				cat.defaultSort = s.defaultSort
			end
		end
		cat.assets = if #assets > 0 then assets else nil
		cat.bundles = if #bundles > 0 then bundles else nil
	end
end

Catalog.HOME_SECTIONS = {
	{ id = "popular", title = "인기 아이템", sort = "MostFavorited" },
	{ id = "best", title = "많이 팔린 아이템", sort = "Bestselling" },
	{ id = "new", title = "새로 나온 아이템", sort = "RecentlyCreated" },
	{ id = "free", title = "무료 아이템", sort = "MostFavorited", freeOnly = true },
}

Catalog.SORTS = {
	{ "Relevance", "관련성" },
	{ "MostFavorited", "즐겨찾기 많은순" },
	{ "Bestselling", "많이 팔린순" },
	{ "RecentlyCreated", "최신순" },
	{ "PriceLowToHigh", "가격 낮은순" },
	{ "PriceHighToLow", "가격 높은순" },
}

function Catalog.sortLabel(id: string): string
	for _, s in Catalog.SORTS do
		if s[1] == id then
			return s[2]
		end
	end
	return id
end

function Catalog.category(id: string?)
	for _, c in Catalog.CATEGORIES do
		if c.id == id then
			return c
		end
	end
	return nil
end

function Catalog.sub(cat, subId: string?)
	if not cat or not cat.subs or not subId then
		return nil
	end
	for _, s in cat.subs do
		if s.id == subId then
			return s
		end
	end
	return nil
end

-- Limited / collectible items and where an item can be bought. Fills:
--   Limited   = "Limited" | "LimitedU" (LimitedUnique or a new-style Collectible)
--   Resale    = true when the price shown is the lowest resale price
--   InGameOnly= true when it's only obtainable inside experiences
--   Remaining, Total, CollectibleItemId
-- and fixes Price / OffSale: a limited with no stock left and no resellers
-- reports Price = 0, which isn't "free".
local function applyRestrictions(item, raw, k)
	local restrictions = raw[k.restrictions]
	local set = {}
	if type(restrictions) == "table" then
		for _, r in restrictions do
			set[tostring(r)] = true
		end
	end
	if set.LimitedUnique or set.Collectible then
		item.Limited = "LimitedU"
	elseif set.Limited then
		item.Limited = "Limited"
	end
	local sale = raw[k.saleLocation]
	item.SaleLocation = if type(sale) == "string" then sale else nil
	item.InGameOnly = item.SaleLocation ~= nil and not string.find(item.SaleLocation, "Shop", 1, true)
	item.Remaining = tonumber(raw[k.remaining])
	item.Total = tonumber(raw[k.total])
	item.CollectibleItemId = raw[k.collectibleId]
	item.PriceStatus = raw[k.priceStatus]
	-- an off-sale item can still carry its last price (Pants of Madness: Price = 1,
	-- IsOffSale = true): the off-sale flags win
	if raw.IsOffSale == true or raw.isOffSale == true or item.PriceStatus == "Off Sale" then
		item.Price, item.OffSale = nil, true
	end
	if item.Limited then
		local resale = tonumber(raw[k.resale])
		local stockLeft = item.Remaining ~= nil and item.Remaining > 0 and item.PriceStatus ~= "Off Sale"
		if stockLeft and item.Price ~= nil then
			item.OffSale = false
		-- HasResellers is sometimes false while a resale price is listed (Valkyrie
		-- Helm): the price is what counts
		elseif resale and resale > 0 then
			item.Price, item.OffSale, item.Resale = resale, false, true
		elseif item.Total and not stockLeft then
			item.Price, item.OffSale = nil, true -- sold out, nobody reselling
		end
	end
	return item
end
local ENGINE_KEYS = {
	restrictions = "ItemRestrictions", saleLocation = "SaleLocationType", remaining = "UnitsAvailableForConsumption",
	total = "TotalQuantity", collectibleId = "CollectibleItemId", priceStatus = "PriceStatus",
	resale = "LowestResalePrice", hasResellers = "HasResellers",
}
local WEB_KEYS = {
	restrictions = "itemRestrictions", saleLocation = "saleLocationType", remaining = "unitsAvailableForConsumption",
	total = "totalQuantity", collectibleId = "collectibleItemId", priceStatus = "priceStatus",
	resale = "lowestResalePrice", hasResellers = "hasResellers",
}

local function normalize(raw)
	local price = raw.Price
	if price == nil then
		price = raw.LowestPrice
	end
	return applyRestrictions({
		Id = raw.Id,
		ItemType = raw.ItemType or "Asset",
		Name = raw.Name or ("#" .. tostring(raw.Id)),
		AssetType = raw.AssetType,
		BundleType = raw.BundleType,
		Price = price,
		CreatorName = raw.CreatorName,
		CreatorType = raw.CreatorType,
		FavoriteCount = raw.FavoriteCount,
		Description = raw.Description,
		BundledItems = raw.BundledItems,
		CreatorTargetId = raw.CreatorTargetId,
		OffSale = price == nil,
	}, raw, ENGINE_KEYS)
end
Catalog.normalize = normalize

-------------------------------------------------------------------------------
-- Creator search including off-sale items (web catalog v2, via LocalRobloxRelay:
-- the local relay when it runs, else roproxy).
-- AvatarEditorService barely returns a creator's off-sale items, the web v2
-- search does (IncludeNotForSale). v2 ignores Category / Subcategory; asset
-- types go in AssetTypeIds, repeated per type (AssetTypeIds=42&AssetTypeIds=43),
-- so a multi-type category is still one request. Bundles filter reliably by
-- Taxonomy (one id per request). Results are type-checked here as well. Used
-- only for creator + off-sale; any failure falls back to the engine search.
-------------------------------------------------------------------------------
local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")

local Relay = require(script.Parent.LocalRobloxRelay)
local WEB_SEARCH = "https://catalog.roblox.com/v2/search/items/details"
-- bundle categories (BundleTypeIds didn't filter together with a creator)
local BUNDLE_TAXONOMY = {
	BodyParts = "kfHzJwaNYM8s2CWRqYUhRa",
	Animations = "whf6kUVBwk2xdwKUmRYN6G",
	Shoes = "uLRgNoJ1awZkhpVw9WyvKo",
	DynamicHead = "s5NLP7BS9PRLKvUVca4XKg",
}
local WEB_SORT = { Relevance = 0, MostFavorited = 1, Bestselling = 2, RecentlyCreated = 3, PriceLowToHigh = 4, PriceHighToLow = 5 }

local assetTypeName, bundleTypeName = {}, {}
for _, e in Enum.AvatarAssetType:GetEnumItems() do
	assetTypeName[e.Value] = e.Name
end
for _, e in Enum.BundleType:GetEnumItems() do
	bundleTypeName[e.Value] = e.Name
end

local function normalizeWeb(raw)
	local isBundle = raw.itemType == "Bundle"
	local price = raw.price
	if price == nil then
		price = raw.lowestPrice
	end
	return applyRestrictions({
		Id = raw.id,
		ItemType = if isBundle then "Bundle" else "Asset",
		Name = raw.name or ("#" .. tostring(raw.id)),
		AssetType = if isBundle then nil else assetTypeName[raw.assetType],
		BundleType = if isBundle then bundleTypeName[raw.bundleType] else nil,
		Price = price,
		CreatorName = raw.creatorName,
		CreatorType = raw.creatorType,
		CreatorTargetId = raw.creatorTargetId,
		FavoriteCount = raw.favoriteCount,
		Description = raw.description,
		OffSale = price == nil,
	}, raw, WEB_KEYS)
end

local creatorIdCache = {}
-- (id, "User" | "Group") for the spec's creator, or nil
local function creatorOf(spec)
	if spec.creatorId and spec.creatorId ~= 0 then
		return spec.creatorId, if spec.creatorType == "Group" then "Group" else "User"
	end
	local name = spec.creator
	if not name or name == "" or name == "Roblox" then
		return nil
	end
	local key = string.lower(name)
	if creatorIdCache[key] == nil then
		-- a user of that name first, otherwise a group (exact name, web lookup)
		local ok, id = Util.pcallRetry(Players.GetUserIdFromNameAsync, Players, name)
		if ok and id then
			creatorIdCache[key] = { id, "User" }
		else
			local okG, body = Util.pcallRetry(Relay.get, "https://groups.roblox.com/v1/groups/search/lookup?groupName=" .. HttpService:UrlEncode(name))
			local okJ, data = Util.jsonDecode(if okG then body else "")
			if okG and okJ and type(data) == "table" and type(data.data) == "table" then
				creatorIdCache[key] = false -- looked up, no such user or group (a failed request is retried later)
				for _, g in data.data do
					if type(g.name) == "string" and string.lower(g.name) == key and tonumber(g.id) then
						creatorIdCache[key] = { tonumber(g.id), "Group" }
						break
					end
				end
			end
		end
	end
	local hit = creatorIdCache[key]
	if not hit then
		return nil
	end
	return hit[1], hit[2]
end

-- the web search misses most classic clothing (Ellzd: 4 vs 29 in the engine)
local ENGINE_ONLY = { Shirt = true, Pants = true, TShirt = true }

function Catalog.searchWeb(spec, node, keep)
	for _, n in (node and node.assets or {}) do
		if ENGINE_ONLY[n] then
			return nil, "classic clothing: engine search is more complete"
		end
	end
	local creatorId, creatorType = creatorOf(spec)
	if not creatorId then
		return nil, "creator not resolved"
	end
	-- allowed types; assets: one AssetTypeIds query; bundles: one Taxonomy query each
	local allowed, queries = nil, {}
	if node and (node.assets or node.bundles) then
		allowed = {}
		if node.assets then
			local q = ""
			for _, n in node.assets do
				allowed["A" .. n] = true
				local e = Enum.AvatarAssetType[n]
				q ..= "&AssetTypeIds=" .. e.Value
			end
			table.insert(queries, q)
		end
		for _, n in node.bundles or {} do
			allowed["B" .. n] = true
			-- unknown bundle taxonomy: unfiltered query, the type check below sorts it out
			table.insert(queries, if BUNDLE_TAXONOMY[n] then "&Taxonomy=" .. BUNDLE_TAXONOMY[n] else "")
		end
	end
	if #queries == 0 then
		queries = { "" }
	end
	local baseUrl = ("%s?CreatorType=%d&CreatorTargetId=%d&Limit=120&IncludeNotForSale=true&SortType=%d"):format(
		WEB_SEARCH,
		if creatorType == "Group" then 2 else 1,
		creatorId,
		WEB_SORT[spec.sort or "Relevance"] or 0
	)
	if spec.keyword and spec.keyword ~= "" then
		baseUrl ..= "&Keyword=" .. HttpService:UrlEncode(spec.keyword)
	end
	if spec.limitedOnly then
		baseUrl ..= "&SalesTypeFilter=2" -- collectibles
	end

	local tIndex, cursor = 1, nil
	local function fetchPage()
		local url = baseUrl
		url ..= queries[tIndex]
		if cursor then
			url ..= "&Cursor=" .. HttpService:UrlEncode(cursor)
		end
		local ok, body = Util.pcallRetry(Relay.get, url)
		if not ok then
			return nil, tostring(body)
		end
		local okJ, data = Util.jsonDecode(body)
		if not okJ or type(data) ~= "table" or type(data.data) ~= "table" then
			return nil, "bad response"
		end
		cursor = if type(data.nextPageCursor) == "string" and data.nextPageCursor ~= "" then data.nextPageCursor else nil
		if not cursor then
			tIndex += 1 -- this query is done, the next request starts the next one
		end
		local out = {}
		for _, raw in data.data do
			local item = normalizeWeb(raw)
			local typeKey = if item.ItemType == "Bundle" then "B" .. tostring(item.BundleType) else "A" .. tostring(item.AssetType)
			if (not allowed or allowed[typeKey]) and keep(item) then
				table.insert(out, item)
			end
		end
		return out
	end

	-- a page can be entirely filtered out while more exist; keep going a little so
	-- the list (and infinite scroll) doesn't stall on an empty page
	local function fetchNonEmpty()
		local items, err
		for i = 1, 5 do
			if i > 1 then
				task.wait(0.4)
			end
			items, err = fetchPage()
			if not items or #items > 0 or tIndex > #queries then
				break
			end
		end
		return items, err
	end

	local first, err = fetchNonEmpty()
	if not first then
		return nil, err
	end
	local pager = { items = first, finished = tIndex > #queries, source = "web" }
	function pager.nextPage()
		if pager.finished then
			return nil
		end
		local items = fetchNonEmpty()
		pager.finished = items == nil or tIndex > #queries
		return items
	end
	return pager
end


function Catalog.thumb(item, size: number?): string
	local s = size or 150
	if item.ItemType == "Bundle" then
		return ("rbxthumb://type=BundleThumbnail&id=%d&w=%d&h=%d"):format(item.Id, s, s)
	end
	return ("rbxthumb://type=Asset&id=%d&w=%d&h=%d"):format(item.Id, s, s)
end

local BUNDLE_ONLY = { DynamicHead = true, Head = true, Torso = true, LeftArm = true, RightArm = true, LeftLeg = true, RightLeg = true }

function Catalog.priceText(item): string
	if item.OffSale and BUNDLE_ONLY[item.AssetType or ""] then
		return "번들 전용"
	elseif item.OffSale and item.Limited then
		return "재판매자 없음"
	elseif item.OffSale then
		return "판매 중지"
	elseif item.InGameOnly then
		-- the catalog lists these as free, but they're handed out inside a game
		return if (item.Price or 0) == 0 then "게임에서 무료" else "게임 전용"
	elseif (item.Price or 0) == 0 then
		return "무료"
	end
	return tostring(item.Price)
end

-- spec: keyword, category, sub, sort, creator ("" | "Roblox" | name), excludeRoblox, minPrice, maxPrice,
--       freeOnly, includeOffsale
-- returns pager {items, nextPage() -> items?, finished} or nil, err
function Catalog.search(spec)
	local cat = Catalog.category(spec.category)
	local node = Catalog.sub(cat, spec.sub) or cat
	local params = CatalogSearchParams.new()
	params.SearchKeyword = spec.keyword or ""
	if node and node.assets then
		local types = {}
		for _, name in node.assets do
			table.insert(types, Enum.AvatarAssetType[name])
		end
		params.AssetTypes = types
	end
	if node and node.bundles then
		local types = {}
		for _, name in node.bundles do
			table.insert(types, Enum.BundleType[name])
		end
		params.BundleTypes = types
	end
	local sort = spec.sort or "Relevance"
	-- body-part tabs: "relevance" without a keyword is mostly junk uploads
	if node and node.defaultSort and sort == "Relevance" and (spec.keyword or "") == "" then
		sort = node.defaultSort
	end
	params.SortType = Enum.CatalogSortType[sort]
	-- single body parts are only sold inside bundles, so their category always includes off-sale
	local includeOffsale = spec.includeOffsale == true or (node ~= nil and node.offsale == true)
	params.IncludeOffSale = includeOffsale
	if spec.limitedOnly then
		params.SalesTypeFilter = Enum.SalesTypeFilter.Collectibles
	end
	if spec.creator and spec.creator ~= "" then
		params.CreatorName = spec.creator
	elseif spec.excludeRoblox then
		-- the API filter alone still mixes in Roblox items, so they are also dropped below
		params.CategoryFilter = Enum.CatalogCategoryFilter.CommunityCreations
	end
	local minP = spec.minPrice or 0
	local maxP = spec.maxPrice
	if spec.freeOnly then
		minP, maxP = 0, 0
	end
	params.MinPrice = minP
	if Catalog.hasMaxPrice(maxP) then
		params.MaxPrice = maxP
	end
	pcall(function()
		params.Limit = 60
	end)

	-- price filters are ignored by the API for some sorts, so filter here too
	local function keep(item)
		if spec.filter and not spec.filter(item) then
			return false
		end
		if spec.excludeRoblox and item.CreatorName == "Roblox" then
			return false
		end
		if spec.limitedOnly and not item.Limited then
			return false
		end
		if item.OffSale then
			return includeOffsale and not spec.freeOnly
		end
		local p = item.Price or 0
		if p < minP then
			return false
		end
		if Catalog.hasMaxPrice(maxP) and p > maxP then
			return false
		end
		return true
	end

	-- a creator's off-sale items: the web search finds them, the engine mostly doesn't
	local hasCreator = (spec.creatorId ~= nil and spec.creatorId ~= 0) or (spec.creator ~= nil and spec.creator ~= "" and spec.creator ~= "Roblox")
	if spec.includeOffsale and hasCreator then
		local webPager = Catalog.searchWeb(spec, node, keep)
		if webPager then
			return webPager
		end
	end

	local ok, pages = Util.pcallRetry(AvatarEditorService.SearchCatalogAsync, AvatarEditorService, params)
	if not ok then
		return nil, tostring(pages)
	end

	local function filter(page)
		local out = {}
		for _, raw in page do
			local item = normalize(raw)
			if keep(item) then
				table.insert(out, item)
			end
		end
		return out
	end

	local pager = {}
	pager.items = filter(pages:GetCurrentPage())
	pager.finished = pages.IsFinished
	function pager.nextPage()
		if pager.finished then
			return nil
		end
		local okNext = Util.pcallRetry(function()
			pages:AdvanceToNextPageAsync()
		end)
		if not okNext then
			pager.finished = true
			return nil
		end
		pager.finished = pages.IsFinished
		return filter(pages:GetCurrentPage())
	end
	return pager
end

local detailCache = {}

-- Details for many asset ids (cached). Returns map id -> item.
function Catalog.assetDetails(ids: { number })
	local result, missing = {}, {}
	for _, id in ids do
		if detailCache[id] then
			result[id] = detailCache[id]
		else
			table.insert(missing, id)
		end
	end
	local failed = false
	for i = 1, #missing, 50 do
		local chunk = table.move(missing, i, math.min(i + 49, #missing), 1, {})
		local ok, list = Util.pcallRetry(AvatarEditorService.GetBatchItemDetailsAsync, AvatarEditorService, chunk, Enum.AvatarItemType.Asset)
		if not ok then
			failed = true
		end
		if ok then
			for _, raw in list do
				local item = normalize(raw)
				item.ItemType = "Asset"
				detailCache[item.Id] = item
				result[item.Id] = item
			end
		end
	end
	return result, failed
end

-- Bundles that contain an asset (web API through LocalRobloxRelay; the engine
-- only goes bundle -> items). { {Id, Name, Price, OffSale, ItemType="Bundle", assetIds} } or nil
local bundlesOfAsset = {}
function Catalog.bundlesForAsset(assetId: number)
	if bundlesOfAsset[assetId] then
		return bundlesOfAsset[assetId]
	end
	local ok, body = Util.pcallRetry(Relay.get, ("https://catalog.roblox.com/v1/assets/%d/bundles?limit=10"):format(assetId))
	if not ok then
		return nil
	end
	local okJ, data = Util.jsonDecode(body)
	if not okJ or type(data) ~= "table" or type(data.data) ~= "table" then
		return nil
	end
	local out = {}
	for _, b in data.data do
		local product = type(b.product) == "table" and b.product or {}
		local forSale = product.isForSale == true or product.isFree == true
		local assetIds = {}
		for _, it in (type(b.items) == "table" and b.items or {}) do
			if it.type == "Asset" and tonumber(it.id) then
				table.insert(assetIds, tonumber(it.id))
			end
		end
		table.insert(out, {
			Id = b.id,
			ItemType = "Bundle",
			Name = b.name or ("#" .. tostring(b.id)),
			BundleType = b.bundleType,
			Price = if forSale then (product.priceInRobux or 0) else nil,
			OffSale = not forSale,
			assetIds = assetIds,
		})
	end
	bundlesOfAsset[assetId] = out
	return out
end

-- Candidate bundles for a set of off-sale asset ids ({ [bundleId] = bundle }).
-- One request per asset, but an asset already inside an on-sale bundle found
-- so far is skipped (a body bundle usually holds all six parts: 1 request, not 6).
function Catalog.bundlesForAssets(ids: { number })
	local candidates, covered = {}, {}
	local requested = false
	for _, id in ids do
		if not covered[id] then
			local cached = bundlesOfAsset[id] ~= nil
			if requested and not cached then
				task.wait(0.25) -- spaced out: the catalog API rate-limits
			end
			requested = requested or not cached
			for _, b in Catalog.bundlesForAsset(id) or {} do
				candidates[b.Id] = b
				if not b.OffSale then
					for _, aid in b.assetIds do
						covered[aid] = true
					end
				end
			end
		end
	end
	return candidates
end

-- Roblox links in text (search box, item descriptions).
-- { {kind = "catalog" | "bundle" | "user" | "group" | "share", id = number?, url = string} }
local LINK_PATTERNS = {
	{ "catalog", "roblox%.com/catalog/(%d+)" },
	{ "bundle", "roblox%.com/bundles/(%d+)" },
	{ "user", "roblox%.com/users/(%d+)" },
	{ "group", "roblox%.com/groups/(%d+)" },
	{ "group", "roblox%.com/communities/(%d+)" },
}
local LINK_URL = {
	catalog = "https://www.roblox.com/catalog/%d",
	bundle = "https://www.roblox.com/bundles/%d",
	user = "https://www.roblox.com/users/%d/profile",
	group = "https://www.roblox.com/communities/%d",
}
function Catalog.parseLinks(text: string?)
	local out, seen = {}, {}
	if type(text) ~= "string" or text == "" then
		return out
	end
	local lower = string.lower(string.sub(text, 1, 20000))
	for _, p in LINK_PATTERNS do
		for id in string.gmatch(lower, p[2]) do
			local key = p[1] .. id
			local n = tonumber(id)
			if n and not seen[key] then
				seen[key] = true
				table.insert(out, { kind = p[1], id = n, url = (LINK_URL[p[1]]):format(n) })
			end
		end
	end
	-- share links (roblox.com/share?code=…, ro.blox.com/…) only resolve with a
	-- signed-in POST request, so they're recognised but not opened
	if string.find(lower, "roblox%.com/share%?") or string.find(lower, "ro%.blox%.com/") then
		table.insert(out, { kind = "share" })
	end
	return out
end

-- Group name by id (public web API) or nil
local groupNames = {}
function Catalog.groupName(id: number): string?
	if groupNames[id] then
		return groupNames[id]
	end
	local ok, body = Util.pcallRetry(Relay.get, ("https://groups.roblox.com/v1/groups/%d"):format(id))
	if not ok then
		return nil
	end
	local okJ, data = Util.jsonDecode(body)
	if okJ and type(data) == "table" and type(data.name) == "string" then
		groupNames[id] = data.name
		return data.name
	end
	return nil
end

-- Extra details of an asset from the public web APIs (economy v2 details +
-- catalog v1 details): { category, created, updated, sales, limitPerUser,
-- saleLocation } (fields may be nil) or nil, err
local infoCache = {}
function Catalog.assetInfo(id: number)
	if infoCache[id] then
		return infoCache[id]
	end
	local info = {}
	local okE, bodyE = Util.pcallRetry(Relay.get, ("https://economy.roblox.com/v2/assets/%d/details"):format(id))
	if okE then
		local okJ, d = Util.jsonDecode(bodyE)
		if okJ and type(d) == "table" then
			info.created = if type(d.Created) == "string" then d.Created else nil
			info.updated = if type(d.Updated) == "string" then d.Updated else nil
			info.sales = tonumber(d.Sales)
			info.limited = d.IsLimited == true or d.IsLimitedUnique == true
		end
	end
	local okC, bodyC = Util.pcallRetry(Relay.get, ("https://catalog.roblox.com/v1/catalog/items/%d/details?itemType=Asset"):format(id))
	if okC then
		local okJ, d = Util.jsonDecode(bodyC)
		if okJ and type(d) == "table" then
			local tax = type(d.taxonomy) == "table" and d.taxonomy[1]
			info.category = if type(tax) == "table" and type(tax.taxonomyName) == "string" then tax.taxonomyName else nil
			info.limitPerUser = tonumber(d.quantityLimitPerUser)
			info.saleLocation = if type(d.saleLocationType) == "string" then d.saleLocationType else nil
			info.created = info.created or (if type(d.itemCreatedUtc) == "string" then d.itemCreatedUtc else nil)
		end
	end
	if not okE and not okC then
		return nil, tostring(bodyE)
	end
	infoCache[id] = info
	return info
end

-- Resale price history of a limited (public web API, through LocalRobloxRelay).
-- { points = {{time, price, volume?}} oldest first, average } or nil, err
function Catalog.resaleData(item)
	local url = if type(item.CollectibleItemId) == "string" and item.CollectibleItemId ~= ""
		then ("https://apis.roblox.com/marketplace-sales/v1/item/%s/resale-data"):format(HttpService:UrlEncode(item.CollectibleItemId))
		else ("https://economy.roblox.com/v1/assets/%d/resale-data"):format(item.Id)
	local ok, body = Util.pcallRetry(Relay.get, url)
	if not ok then
		return nil, tostring(body)
	end
	local okJ, data = Util.jsonDecode(body)
	if not okJ or type(data) ~= "table" or type(data.priceDataPoints) ~= "table" then
		return nil, "가격 기록 없음"
	end
	local volumes = {}
	for _, v in (if type(data.volumeDataPoints) == "table" then data.volumeDataPoints else {}) do
		if type(v) == "table" and type(v.date) == "string" then
			volumes[v.date] = tonumber(v.value)
		end
	end
	local points = {}
	for _, p in data.priceDataPoints do
		local value = type(p) == "table" and tonumber(p.value)
		local okT, dt = pcall(DateTime.fromIsoDate, if type(p) == "table" then p.date else nil)
		if value and okT and dt then
			table.insert(points, { time = dt.UnixTimestamp, price = value, volume = volumes[p.date] })
		end
	end
	table.sort(points, function(a, b)
		return a.time < b.time
	end)
	return { points = points, average = tonumber(data.recentAveragePrice), original = tonumber(data.originalPrice) }
end

function Catalog.itemDetails(id: number, itemType: string)
	local ok, raw = Util.pcallRetry(
		AvatarEditorService.GetItemDetailsAsync,
		AvatarEditorService,
		id,
		if itemType == "Bundle" then Enum.AvatarItemType.Bundle else Enum.AvatarItemType.Asset
	)
	if ok then
		local item = normalize(raw)
		item.ItemType = itemType
		return item
	end
	return nil
end

return Catalog
