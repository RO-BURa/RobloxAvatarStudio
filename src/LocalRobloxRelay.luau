--[[
	LocalRobloxRelay client for Roblox Studio plugins (drop this ModuleScript into your plugin).
	Unofficial; not affiliated with or endorsed by Roblox Corporation. License: CC0 1.0.

	Studio's HttpService refuses *.roblox.com URLs. This module sends them through
	the LocalRobloxRelay program (relay.ps1 / relay.js on 127.0.0.1:22600-22609) when it's
	running, otherwise through a proxy website (roproxy.com by default).

		local Relay = require(path.to.LocalRobloxRelay)
		local json = Relay.get("https://catalog.roblox.com/v2/search/items/details?Keyword=hat")

	Relay.get(url) returns the body or throws (message of the last attempt, e.g.
	"HTTP 429 (Too Many Requests)").
	Relay.mode: "auto" (local relay, then proxy site) | "relay" | "proxy" | "off"
	            ("roproxy" is accepted as an old name for "proxy")
	Relay.manualPort: a port to try first (relay started with a custom port)
	Relay.proxyTemplate: the proxy website, as a URL template:
	    {host} = catalog.roblox.com   {sub} = catalog   {path} = /v2/search/...?query
	    "https://{sub}.roproxy.com{path}"        (default, roproxy style)
	    "https://myproxy.example.com/{host}{path}" (path style)
]]
local HttpService = game:GetService("HttpService")

local Relay = {}

Relay.PORT_BASE = 22600
Relay.PORT_COUNT = 10
Relay.RECHECK_SECONDS = 60
Relay.mode = "auto"
Relay.manualPort = nil :: number?
Relay.proxyTemplate = "https://{sub}.roproxy.com{path}"
Relay.DEFAULT_PROXY = Relay.proxyTemplate
Relay.lastVia = nil :: string? -- "relay" | "proxy" for the last successful request

-- Fill a proxy template for https://<host><path>. nil if the template is unusable.
function Relay.proxyUrl(host: string, path: string, template: string?): string?
	local t = template or Relay.proxyTemplate
	if type(t) ~= "string" or not string.match(t, "^https?://") or not string.find(t, "{path}", 1, true) then
		return nil
	end
	local sub = string.match(host, "^(.-)%.roblox%.com$") or host
	-- plain find/replace (no patterns): hosts and paths contain % and other magic characters
	local function put(s: string, key: string, value: string): string
		local a, b = string.find(s, key, 1, true)
		while a do
			s = string.sub(s, 1, a - 1) .. value .. string.sub(s, b + 1)
			a, b = string.find(s, key, a + #value, true)
		end
		return s
	end
	return put(put(put(t, "{host}", host), "{sub}", sub), "{path}", path)
end

-- true if the template is usable (has a scheme and {path})
function Relay.isValidTemplate(template: string): boolean
	return Relay.proxyUrl("catalog.roblox.com", "/x", template) ~= nil
end

local foundPort: number? = nil
local checkedAt = -math.huge

local function isRelay(port: number): boolean
	local ok, body = pcall(HttpService.GetAsync, HttpService, ("http://127.0.0.1:%d/health"):format(port), true)
	if not ok then
		return false
	end
	local okJ, data = pcall(HttpService.JSONDecode, HttpService, body)
	return okJ and type(data) == "table" and data.name == "local-roblox-relay"
end

-- Port of a running relay, or nil. A closed port takes ~2 s to fail from
-- Studio, so all candidates are checked at the same time (one ~2 s wait, not
-- 20). Yields; the answer is remembered for RECHECK_SECONDS.
local scanning = false
function Relay.findPort(force: boolean?): number?
	if not force and os.clock() - checkedAt < Relay.RECHECK_SECONDS then
		return foundPort
	end
	if scanning then
		while scanning do
			task.wait(0.05)
		end
		return foundPort
	end
	scanning = true
	local order = {}
	local function add(p)
		if p and not table.find(order, p) then
			table.insert(order, p)
		end
	end
	add(Relay.manualPort)
	add(foundPort)
	for p = Relay.PORT_BASE, Relay.PORT_BASE + Relay.PORT_COUNT - 1 do
		add(p)
	end
	local results, pending = {}, #order
	for i, p in order do
		task.spawn(function()
			results[i] = isRelay(p)
			pending -= 1
		end)
	end
	local t0 = os.clock()
	while pending > 0 and os.clock() - t0 < 10 do
		task.wait(0.05)
	end
	foundPort = nil
	for i, p in order do -- first in preference order wins
		if results[i] then
			foundPort = p
			break
		end
	end
	checkedAt = os.clock()
	scanning = false
	return foundPort
end

-- Non-blocking: start a background scan when the last one is stale.
local function refreshInBackground()
	if not scanning and os.clock() - checkedAt >= Relay.RECHECK_SECONDS then
		task.spawn(Relay.findPort)
	end
end

function Relay.get(url: string): string
	local host, rest = string.match(url, "^https?://([%w%.%-]+)(.*)$")
	if not host or not string.find(string.lower(host), "roblox%.com$") then
		error("LocalRobloxRelay: not a roblox.com URL: " .. tostring(url), 2)
	end
	if Relay.mode == "off" then
		error("LocalRobloxRelay: web requests are turned off", 0)
	end
	local lastErr = nil
	if Relay.mode == "auto" or Relay.mode == "relay" then
		-- never wait for a scan here: use the relay we know about, scan in the background
		if Relay.mode == "relay" and checkedAt == -math.huge then
			Relay.findPort() -- relay-only mode has nothing else to fall back on
		end
		refreshInBackground()
		local port = foundPort
		if port then
			local ok, body = pcall(HttpService.GetAsync, HttpService, ("http://127.0.0.1:%d/%s%s"):format(port, host, rest), true)
			if ok then
				Relay.lastVia = "relay"
				return body
			end
			lastErr = body
			if string.find(tostring(body), "ConnectFail", 1, true) then
				foundPort = nil -- the relay was closed
				checkedAt = -math.huge
				refreshInBackground()
			end
		end
	end
	if Relay.mode == "auto" or Relay.mode == "proxy" or Relay.mode == "roproxy" then
		local proxied = Relay.proxyUrl(host, rest) or Relay.proxyUrl(host, rest, Relay.DEFAULT_PROXY)
		local ok, body = pcall(HttpService.GetAsync, HttpService, proxied, true)
		if ok then
			Relay.lastVia = "proxy"
			return body
		end
		lastErr = body
	end
	error(lastErr or "LocalRobloxRelay: no route (relay not running)", 0)
end

return Relay
