# Avatar Studio API

Avatar Studio exposes its features to Luau code: the Studio command bar, other
plugins, and AI tools that run Luau in Studio (for example through the Studio MCP).

```lua
local api = _G.AvatarStudio_akspp
print(select(2, api.help()))
```

- **Turn it on/off or rename it:** Settings → External API (_G). It is on by default.
  The default name is `AvatarStudio_akspp`. A random suffix keeps it from clashing
  with anything else.
- **Every function returns `ok, result`** and never throws. On failure, `result` is
  an error message.
- **Rigs:** functions that take `opts.rig` make that rig the plugin's current target
  (it gets selected). Without it, they use the current target. `wear` / `takeOff`
  without a rig apply to every selected rig, like the marketplace does.
- **Undo:** each change is one undo step (Ctrl+Z).
- `api.version` is the plugin version and `api.apiVersion` the API version (`1`).
  The API version only goes up when existing calls change.

```lua
local api = _G.AvatarStudio_akspp
local ok, rig = api.newRig({ rigType = "R15", name = "Dummy" })
if not ok then warn(rig) return end
api.wear(17165040274)                              -- an asset id
api.wear(1, { kind = "Bundle" })                   -- a bundle
api.loadAvatar("User", "builderman", { apply = true })
api.saveOutfit("Builder look")                     -- saved on this PC
print(select(2, api.shareCode()))                  -- AVS1:... code
```

## Rigs

| Call | Returns |
|---|---|
| `getTarget()` | the current target rig (or `nil`) |
| `getTargets()` | every selected rig, current target first |
| `setTarget(rig)` | the rig. It is also selected |
| `newRig(opts?)` | the new rig. `opts`: `rigType` (`"R15"` default, or `"R6"`), `description` (HumanoidDescription), `name`, `position` (Vector3). It is placed in front of the camera unless `position` is given |

## Wearing

| Call | Returns |
|---|---|
| `wear(id, opts?)` | the item `{id, itemType, name, assetType, bundleType, price, offSale, creatorName}`. `opts`: `rig`, `kind` (`"Asset"` or `"Bundle"`). Gear goes in the rig as a Tool (one at a time) |
| `takeOff(id, opts?)` | same as `wear` |
| `wearing(rig?)` | `{ {id, assetType}, ... }` (gear included, `assetType = "Gear"`) |
| `getDescription(rig?)` | a copy of the rig's HumanoidDescription |
| `applyDescription(desc, rig?)` | the rig. Custom accessories and tools stay |
| `loadAvatar(kind, value, opts?)` | `{description, name}`. `kind`: `"User"` (username, `@name` or user id), `"Outfit"` (outfit id) or `"Bundle"` (bundle id). `opts`: `apply` (also put it on the rig), `rig` |

Without `kind`, an id is tried as an asset first, then as a bundle. Asset and
bundle ids overlap (asset `1` doesn't exist, but bundle `1` is "Cy the Cyborg").
Pass `kind` when you know which one you mean.

Wear limits (3 hats, one hair, ...) follow Settings → Wear rules.

## Catalog

| Call | Returns |
|---|---|
| `search(spec?)` | up to `spec.limit` (default 30, max 120) items, same shape as `wear` |
| `itemDetails(id, kind?)` | one item |
| `categories()` | `{ {id, label, subs = {{id, label}}} }`, the ids for `spec.category` / `spec.sub` |

`spec`: `keyword`, `category`, `sub`, `sort` (`"Relevance"`, `"MostFavorited"`,
`"Bestselling"`, `"RecentlyCreated"`, `"PriceLowToHigh"`, `"PriceHighToLow"`),
`creator` (a name, `"Roblox"`), `includeOffsale`, `freeOnly`, `minPrice`,
`maxPrice`, `limit`.

```lua
local ok, hats = api.search({ category = "hats", sort = "MostFavorited", limit = 5 })
for _, item in hats do print(item.id, item.name, item.price) end
```

## Animation

| Call | Returns |
|---|---|
| `playEmote(id, opts?)` | the emote item. `opts`: `rig`, `loop` (boolean). Plays in edit mode, R15 only |
| `stopAnimation()` | stops it and puts the rig back in its rest pose |

## Saved avatars

| Call | Returns |
|---|---|
| `saveOutfit(name, opts?)` | the name. `opts`: `where` (`"pc"` default, or `"place"`), `rig`, `includeCustom` (default `true`: custom accessories and tools). A rig that isn't a standard R6/R15 body is saved as a whole model |
| `listOutfits(where?)` | `{ {name, rigType?, id?, created?} }` (`rigType` is `"R6"`, `"R15"` or `"Custom"` (whole model) when known; `id` and `created` for `"pc"`) |
| `applyOutfit(nameOrId, opts?)` | the rig. `opts`: `where`, `rig` |

## Share codes

| Call | Returns |
|---|---|
| `shareCode(rig?, name?)` | an `AVS1:...` code with custom accessories and tools (and the whole model for a non-standard rig) |
| `importCode(code, opts?)` | `{description, name}`. `opts`: `apply` (default `true`), `rig`, `keepScripts` (default `false`: scripts inside the code's custom items are removed) |

## Events

| Call | Returns |
|---|---|
| `on(event, callback)` | a function that disconnects. `event`: `"changed"` (the target rig, the selected rigs or their look changed) or `"animation"` (callback gets `{playing, paused, name, loop, speed}`). Errors in the callback are caught and warned |

```lua
local ok, disconnect = api.on("changed", function()
	print("target:", select(2, api.getTarget()))
end)
-- later: disconnect()
```

## UI

| Call | Returns |
|---|---|
| `open(tab?)` | opens the main window on `"market"` (default), `"edit"` or `"avatars"` |
| `help()` | a short text list of every call |

## Notes

- Calls that reach Roblox web services (catalog, avatars, bundles) yield. They retry
  briefly on rate limits (HTTP 429) and then return `false, "HTTP 429 ..."`.
- `_G` is shared by the plugins running in Studio, so other plugins and AI tools (e.g.
  the Studio MCP) can call it. Avatar Studio sets the entry when it starts and removes
  it when it unloads or the setting is turned off.
- Not affiliated with Roblox Corporation.
