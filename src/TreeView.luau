-- "File structure" window: the instance tree inside imported custom items /
-- whole models, so you can see what a code or file brings before using it.
-- Scripts open read-only in a temporary tab (double-click); they never run.
local UI = require(script.Parent.UI)
local Theme = require(script.Parent.Theme)
local Lang = require(script.Parent.Lang)
local Util = require(script.Parent.Util)

local TreeView = {}

local MAX_ROWS = 1500 -- rows drawn at once (expanded nodes only)
local ROW_H = 22
local INDENT = 14

local function escape(s: string): string
	return (string.gsub(s, "[<>&]", { ["<"] = "&lt;", [">"] = "&gt;", ["&"] = "&amp;" }))
end

-- instances: top-level instances (not parented anywhere)
function TreeView.show(root: GuiObject, ctx, instances: { Instance }, title: string?)
	local modal = UI.modal(root, { title = title or "파일 구조", width = 440, height = 540, footer = true })
	local body = modal.body
	local list = body:FindFirstChildOfClass("UIListLayout")
	if list then
		list.Padding = UDim.new(0, 0)
	end

	local total, scripts = 0, 0
	for _, inst in instances do
		total += 1
		if inst:IsA("LuaSourceContainer") then
			scripts += 1
		end
		for _, d in inst:GetDescendants() do
			total += 1
			if d:IsA("LuaSourceContainer") then
				scripts += 1
			end
		end
	end

	local expanded = {}
	for _, inst in instances do
		expanded[inst] = true
	end
	local lastClick, lastInst = 0, nil

	local function openScript(inst: Instance)
		local ok, source = pcall(function()
			return (inst :: any).Source
		end)
		if not ok then
			return
		end
		local header = Lang.t("--[[ Avatar Studio: %s (%s) · 미리보기 전용, 실행되지 않으며 탭을 닫으면 지워집니다 ]]\n"):format(Util.commentSafe(string.sub(inst:GetFullName(), 1, 200)), inst.ClassName)
		ctx.openTempScript("AvatarStudio_Preview_" .. string.gsub(inst.Name, "[^%w_]", "_"), header .. tostring(source), nil, inst.ClassName)
	end

	local render
	function render()
		for _, c in body:GetChildren() do
			if c:IsA("GuiObject") then
				c:Destroy()
			end
		end
		UI.label(body, {
			text = ("인스턴스 %d개 · 스크립트 %d개"):format(total, scripts),
			textSize = 12,
			color = "text2",
			order = 0,
			size = UDim2.new(1, 0, 0, 24),
		})
		local rows = 0
		local function add(inst: Instance, depth: number)
			if rows >= MAX_ROWS then
				return
			end
			rows += 1
			local kids = inst:GetChildren()
			local isScript = inst:IsA("LuaSourceContainer")
			local row = UI.new("TextButton", {
				Text = "",
				AutoButtonColor = false,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, 0, 0, ROW_H),
				LayoutOrder = rows,
				Parent = body,
			})
			local x = math.min(depth, 30) * INDENT
			if #kids > 0 then
				UI.icon(row, {
					name = if expanded[inst] then "chevron-small-down" else "chevron-small-right",
					size = 16,
					color = "text3",
					position = UDim2.fromOffset(x, 3),
				})
			end
			UI.label(row, {
				text = ("%s  <font transparency=\"0.45\">%s%s</font>"):format(
					escape(string.sub(inst.Name, 1, 120)),
					inst.ClassName,
					if #kids > 0 and not expanded[inst] then (" · %d"):format(#kids) else ""
				),
				rich = true,
				textSize = 13,
				color = if isScript then "accent" else "text",
				position = UDim2.fromOffset(x + 18, 0),
				size = UDim2.new(1, -(x + 18), 1, 0),
			})
			row.MouseEnter:Connect(function()
				row.BackgroundTransparency = 0
				row.BackgroundColor3 = Theme.c("surfaceHover")
			end)
			row.MouseLeave:Connect(function()
				row.BackgroundTransparency = 1
			end)
			row.Activated:Connect(function()
				local now = os.clock()
				local double = lastInst == inst and now - lastClick < 0.4
				lastClick, lastInst = now, inst
				if isScript and double then
					openScript(inst)
				elseif #kids > 0 and not double then
					expanded[inst] = not expanded[inst]
					render()
				end
			end)
			if isScript then
				UI.tooltip(row, "더블클릭: 스크립트 보기 (실행되지 않음)")
			end
			if expanded[inst] then
				for _, k in kids do
					add(k, depth + 1)
				end
			end
		end
		for _, inst in instances do
			add(inst, 0)
		end
		if rows >= MAX_ROWS then
			UI.label(body, { text = "너무 많아서 일부만 표시 — 접어서 보세요", textSize = 12, color = "warn", order = rows + 1 })
		end
	end
	render()

	UI.label(modal.footer, {
		text = if scripts > 0 then "스크립트는 더블클릭해서 볼 수 있음" else "",
		textSize = 12,
		color = "text3",
		size = UDim2.new(1, -100, 1, 0),
	})
	UI.button(modal.footer, {
		text = "닫기",
		kind = "primary",
		size = UDim2.new(0, 90, 1, 0),
		position = UDim2.new(1, 0, 0, 0),
		anchor = Vector2.new(1, 0),
		onClick = modal.close,
	})
	return modal
end

return TreeView
