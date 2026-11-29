-- In-widget icons use Roblox's BuilderIcons font (ligatures: the icon name is the text).
-- Browse names at https://kaan650.github.io/builder-icons/
-- Toolbar buttons need image assets, so those stay as images (swap for rbxassetid://...).
return {
	-- Ships with Studio. Fallback if this path ever moves: "rbxassetid://72005736572569"
	FONT_FAMILY = "rbxasset://LuaPackages/Packages/_Index/BuilderIcons/BuilderIcons/BuilderIcons.json",

	-- Toolbar buttons need images: Studio's own icons, which come in Dark / Light
	-- variants (swapped when the Studio theme changes, see App).
	Toolbar = {
		Shop = function(dark: boolean)
			return ("rbxasset://studio_svg_textures/Shared/InsertableObjects/%s/Standard/AvatarClothingRules@2x.png"):format(if dark then "Dark" else "Light")
		end,
		Panel = function(dark: boolean)
			return ("rbxasset://studio_svg_textures/Shared/InsertableObjects/%s/Standard/AvatarEditorService@2x.png"):format(if dark then "Dark" else "Light")
		end,
	},
}
