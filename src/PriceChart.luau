-- Resale price chart for limited items: daily average price as a line with
-- dots, trade volume as bars underneath, 30 / 90 / 180 day ranges, hover to
-- read a day, and totals for the shown range.
local UI = require(script.Parent.UI)
local Theme = require(script.Parent.Theme)
local Util = require(script.Parent.Util)

local PriceChart = {}

local LINE = Color3.fromRGB(0, 176, 111)
local PLOT_H = 130
local VOLUME_H = 40
local AXIS_W = 40
local RANGES = { 30, 90, 180 }

-- 3500 -> "3.5K", 1250000 -> "1.3M"
local function short(n: number): string
	if n >= 1e6 then
		return (string.gsub(("%.1fM"):format(n / 1e6), "%.0M$", "M"))
	elseif n >= 1e3 then
		return (string.gsub(("%.1fK"):format(n / 1e3), "%.0K$", "K"))
	end
	return tostring(math.floor(n + 0.5))
end

local function niceStep(span: number): number
	if span <= 0 then
		return 1
	end
	local raw = span / 2
	local mag = 10 ^ math.floor(math.log10(raw))
	for _, m in { 1, 2, 2.5, 5, 10 } do
		if m * mag >= raw then
			return m * mag
		end
	end
	return 10 * mag
end

local function dateText(t: number, fmt: string): string
	return DateTime.fromUnixTimestamp(t):FormatUniversalTime(fmt, "en-us")
end

-- data = { points = {{time, price, volume?}} oldest first, average?, original? }
function PriceChart.draw(holder: Frame, data, item)
	for _, c in holder:GetChildren() do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
	local all = data.points
	if #all == 0 then
		UI.label(holder, { text = "가격 기록 없음", textSize = 12, color = "text3", order = 1 })
		return
	end
	local range = 30

	local box = UI.box(holder, "surface", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 1 }, 8)
	UI.padding(box, 10, 10, 10, 10)
	UI.list(box, 8)

	-- legend + range chips
	local head = UI.frame(box, { Size = UDim2.new(1, 0, 0, 24), LayoutOrder = 1 })
	local legend = UI.frame(head, { Size = UDim2.new(1, -150, 1, 0) })
	UI.list(legend, 6, true, Enum.VerticalAlignment.Center)
	local dot = UI.new("Frame", { BackgroundColor3 = LINE, BorderSizePixel = 0, Size = UDim2.fromOffset(10, 4), LayoutOrder = 1, Parent = legend })
	UI.corner(dot, 2)
	UI.label(legend, { text = "평균 가격", textSize = 11, color = "text2", autoX = true, size = UDim2.new(0, 0, 1, 0), order = 2 })
	local vdot = UI.box(legend, "text3", { Size = UDim2.fromOffset(4, 10), LayoutOrder = 3 }, 1)
	local _ = vdot
	UI.label(legend, { text = "거래량", textSize = 11, color = "text2", autoX = true, size = UDim2.new(0, 0, 1, 0), order = 4 })
	local chips = UI.frame(head, { Size = UDim2.new(0, 150, 1, 0), Position = UDim2.new(1, 0, 0, 0), AnchorPoint = Vector2.new(1, 0) })
	UI.list(chips, 4, true, Enum.VerticalAlignment.Center, Enum.HorizontalAlignment.Right)

	local plotRow = UI.frame(box, { Size = UDim2.new(1, 0, 0, PLOT_H), LayoutOrder = 2 })
	local axis = UI.frame(plotRow, { Size = UDim2.new(0, AXIS_W, 1, 0) })
	local plot = UI.frame(plotRow, { Size = UDim2.new(1, -AXIS_W, 1, 0), Position = UDim2.fromOffset(AXIS_W, 0), ClipsDescendants = false })
	local xRow = UI.frame(box, { Size = UDim2.new(1, -AXIS_W, 0, 14), LayoutOrder = 3 })
	xRow.Position = UDim2.fromOffset(AXIS_W, 0)
	local xWrap = UI.frame(box, { Size = UDim2.new(1, 0, 0, 14), LayoutOrder = 3 })
	xRow.Parent = xWrap
	local volume = UI.frame(box, { Size = UDim2.new(1, -AXIS_W, 0, VOLUME_H), LayoutOrder = 4 })
	local volWrap = UI.frame(box, { Size = UDim2.new(1, 0, 0, VOLUME_H), LayoutOrder = 4 })
	volume.Parent = volWrap
	volume.Position = UDim2.fromOffset(AXIS_W, 0)
	local stats = UI.frame(box, { Size = UDim2.new(1, 0, 0, 40), LayoutOrder = 5 })
	UI.list(stats, 0, true)

	local layer -- everything drawn for the current range / size
	local function render()
		if layer then
			layer:Destroy()
		end
		layer = Instance.new("Folder")
		layer.Parent = plot
		for _, f in { axis, xRow, volume, stats } do
			for _, c in f:GetChildren() do
				if c:IsA("GuiObject") then
					c:Destroy()
				end
			end
		end
		local w, h = plot.AbsoluteSize.X, plot.AbsoluteSize.Y
		if w <= 10 then
			return
		end
		local cutoff = all[#all].time - (range - 1) * 86400
		local pts = {}
		for _, p in all do
			if p.time >= cutoff then
				table.insert(pts, p)
			end
		end
		if #pts == 0 then
			pts = { all[#all] }
		end
		local lo, hi, maxVol, sold, sum = math.huge, 0, 0, 0, 0
		for _, p in pts do
			lo, hi = math.min(lo, p.price), math.max(hi, p.price)
			maxVol = math.max(maxVol, p.volume or 0)
			sold += p.volume or 0
			sum += p.price
		end
		-- y axis: rounded grid lines around the data
		local step = niceStep(hi - lo)
		local y0 = math.floor(lo / step) * step
		local y1 = math.max(math.ceil(hi / step) * step, y0 + step)
		local function yOf(v: number): number
			return h - 6 - (v - y0) / (y1 - y0) * (h - 12)
		end
		local n = #pts
		local function xOf(i: number): number
			return if n == 1 then w / 2 else (i - 1) / (n - 1) * (w - 8) + 4
		end
		local v = y0
		while v <= y1 + step * 0.01 do
			local y = yOf(v)
			UI.box(layer, "divider", { Size = UDim2.new(1, 0, 0, 1), Position = UDim2.fromOffset(0, y), Parent = plot })
			UI.label(axis, { text = short(v), textSize = 10, color = "text3", align = Enum.TextXAlignment.Right, size = UDim2.new(1, -6, 0, 12), position = UDim2.fromOffset(0, y - 6) })
			v += step
		end
		-- the line, then the dots on top
		local coords = {}
		for i, p in pts do
			coords[i] = Vector2.new(xOf(i), yOf(p.price))
		end
		for i = 2, n do
			local a, b = coords[i - 1], coords[i]
			local d = b - a
			UI.new("Frame", {
				BackgroundColor3 = LINE,
				BorderSizePixel = 0,
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromOffset((a.X + b.X) / 2, (a.Y + b.Y) / 2),
				Size = UDim2.fromOffset(d.Magnitude + 1, 2),
				Rotation = math.deg(math.atan2(d.Y, d.X)),
				Parent = layer,
			}).Parent = plot
		end
		local dotSize = if n <= 40 then 6 else 0
		local dots = {}
		for i, c in coords do
			if dotSize > 0 then
				local f = UI.new("Frame", {
					BackgroundColor3 = LINE,
					BorderSizePixel = 0,
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = UDim2.fromOffset(c.X, c.Y),
					Size = UDim2.fromOffset(dotSize, dotSize),
					ZIndex = 2,
					Parent = plot,
				})
				UI.corner(f, dotSize)
				dots[i] = f
			end
		end
		-- dates under the plot (about five)
		local every = math.max(1, math.ceil(n / 5))
		for i = 1, n, every do
			UI.label(xRow, {
				text = dateText(pts[i].time, "MM/DD"),
				textSize = 10,
				color = "text3",
				align = Enum.TextXAlignment.Center,
				size = UDim2.fromOffset(40, 14),
				position = UDim2.fromOffset(xOf(i) - 20, 0),
			})
		end
		-- volume bars
		if maxVol > 0 then
			local bw = math.max(1, math.min(6, (w - 8) / n - 1))
			for i, p in pts do
				local bh = math.max(1, (p.volume or 0) / maxVol * (VOLUME_H - 2))
				UI.box(volume, "text3", {
					AnchorPoint = Vector2.new(0.5, 1),
					Position = UDim2.new(0, xOf(i), 1, 0),
					Size = UDim2.fromOffset(bw, bh),
				}, 0)
			end
		end
		-- totals for the shown range
		local function stat(order, title, value)
			local c = UI.frame(stats, { Size = UDim2.new(1 / 3, 0, 1, 0), LayoutOrder = order })
			UI.label(c, { text = title, textSize = 11, color = "text2", align = Enum.TextXAlignment.Center, size = UDim2.new(1, 0, 0, 16) })
			UI.label(c, { text = value, textSize = 14, weight = "Bold", align = Enum.TextXAlignment.Center, size = UDim2.new(1, 0, 0, 20), position = UDim2.fromOffset(0, 18) })
		end
		stat(1, "거래량", if sold > 0 then Util.formatNumber(sold) else "-")
		stat(2, "원래 가격", if data.original then Util.formatNumber(data.original) else "-")
		stat(3, "평균 가격", Util.formatNumber(math.floor(sum / #pts + 0.5)))

		-- hover: a guide line, the day's dot enlarged and a small readout
		local guide = UI.box(layer, "text3", { Size = UDim2.new(0, 1, 1, 0), Visible = false, ZIndex = 1 }, 0)
		guide.Parent = plot
		local tip = UI.box(plot, "bg", { Size = UDim2.fromOffset(0, 34), AutomaticSize = Enum.AutomaticSize.X, Visible = false, ZIndex = 5 }, 6)
		UI.padding(tip, 8, 8, 3, 3)
		UI.list(tip, 0)
		local tipDate = UI.label(tip, { text = "", textSize = 10, color = "text3", autoX = true, size = UDim2.new(0, 0, 0, 13), order = 1 })
		local tipValue = UI.label(tip, { text = "", textSize = 12, weight = "Bold", autoX = true, size = UDim2.new(0, 0, 0, 15), order = 2 })
		tipDate.ZIndex, tipValue.ZIndex = 6, 6
		local hit = UI.new("TextButton", { Text = "", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 7, Parent = plot })
		hit.Parent = plot
		local hover = UI.new("Frame", { BackgroundColor3 = LINE, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(9, 9), Visible = false, ZIndex = 3, Parent = plot })
		UI.corner(hover, 9)
		for _, x in { guide, tip, hit, hover } do
			x:SetAttribute("ChartLayer", true)
		end
		local function show(px: number)
			local i = math.clamp(math.floor(if n == 1 then 1 else (px - 4) / (w - 8) * (n - 1) + 1.5), 1, n)
			local c, p = coords[i], pts[i]
			guide.Visible, hover.Visible, tip.Visible = true, true, true
			guide.Position = UDim2.fromOffset(c.X, 0)
			hover.Position = UDim2.fromOffset(c.X, c.Y)
			tipDate.Text = dateText(p.time, "YYYY-MM-DD")
			tipValue.Text = ("R$ %s"):format(Util.formatNumber(p.price)) .. (if p.volume then ("  ·  %s"):format(Util.formatNumber(p.volume)) else "")
			local tw = tip.AbsoluteSize.X
			tip.Position = UDim2.fromOffset(math.clamp(c.X - tw / 2, 0, math.max(0, w - tw)), math.max(0, c.Y - 44))
		end
		hit.MouseMoved:Connect(function(x)
			show(x - plot.AbsolutePosition.X)
		end)
		hit.MouseLeave:Connect(function()
			guide.Visible, hover.Visible, tip.Visible = false, false, false
		end)
	end
	-- anything parented straight to `plot` above belongs to this render
	local function clearPlot()
		for _, c in plot:GetChildren() do
			if c:IsA("GuiObject") then
				c:Destroy()
			end
		end
	end

	local chipButtons = {}
	for i, days in RANGES do
		chipButtons[days] = UI.button(chips, {
			text = ("%d일"):format(days),
			kind = "chip",
			autoX = true,
			size = UDim2.new(0, 0, 0, 24),
			textSize = 11,
			order = i,
			onClick = function()
				range = days
				for d, b in chipButtons do
					b.setSelected(d == range)
				end
				clearPlot()
				render()
			end,
		})
	end
	chipButtons[30].setSelected(true)
	local lastW = 0
	plot:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		if math.abs(plot.AbsoluteSize.X - lastW) >= 2 then
			lastW = plot.AbsoluteSize.X
			clearPlot()
			render()
		end
	end)
	task.defer(function()
		lastW = plot.AbsoluteSize.X
		clearPlot()
		render()
	end)
	local _ = item
end

return PriceChart
