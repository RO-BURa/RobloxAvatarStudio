# Avatar Studio

A Roblox Studio plugin for dressing rigs: browse the Marketplace, try items on,
edit skin and body, save and share looks, and preview emotes and animations —
without leaving Studio.

> **Not affiliated with Roblox.** Avatar Studio is an independent, unofficial
> project. It is not made, endorsed, sponsored or supported by Roblox Corporation.
> "Roblox" and "Roblox Studio" are trademarks of Roblox Corporation, used here only
> to describe what this plugin works with.

<p>
  <img src="docs/marketplace.png" alt="Marketplace" height="420">
  <img src="docs/my-avatars.png" alt="My avatars" height="420">
</p>

![Avatar editor, accessory adjust, layered clothing order and animation window](docs/editor.webp)

## Features

- **Marketplace** (Creator Store–style browser)
  - Categories, search, sort / price / creator filters, favorites, recently tried
  - Item pages with 3D try-on (your avatar or a grey dummy), related items,
    clickable bundle contents
  - Shift+click (or the shirt button) to wear / take off; emotes play on the rig
  - A creator's items by category, including off-sale ones (via LocalRobloxRelay)
  - Body parts (heads, torsos, arms, legs), community-only filter
- **Avatar editor**
  - Orbit preview; wearing / skin / body tabs; typed body percentages; HSV colors
  - R6 ↔ R15 conversion (keeps custom items, scripts, attributes, nested rigs)
  - Layered clothing order, accessory fine-tuning (sliders or Studio's move /
    rotate / scale tools), custom accessories and tools
  - Several rigs selected: wear on all at once (blue = all wear it, purple = some)
- **My avatars**
  - Import by username (with the player's saved outfits), outfit ID, bundle,
    share code or file
  - Save to this PC or into the place (shared with Team Create), name search
  - Share codes (`AVS1:…`) and `.avatar` files
- **Animation window**: emotes, animation packs, favorites, timeline, speed,
  pause, pose freeze
- **Viewport panel**: quick buttons, worn-items price total with buy links
- Korean / English UI (auto from Studio / Windows language), dark and light themes
- **Scriptable**: an API on `_G.AvatarStudio_akspp` for the command bar, other plugins
  and AI tools — see [docs/API.md](docs/API.md)

## Install

Download `AvatarStudio.rbxm` from the [latest release](https://github.com/RO-BURa/RobloxAvatarStudio/releases/latest)
and put it in your local plugins folder (`%LOCALAPPDATA%\Roblox\Plugins` on Windows;
Studio: Plugins tab → Plugins Folder), then restart Roblox Studio.

Or build it yourself with [Rojo](https://rojo.space):

```
rojo build -o "%LOCALAPPDATA%\Roblox\Plugins\AvatarStudio.rbxm"
```

## Roblox web APIs (optional)

A few features need public `roblox.com` web APIs, which Studio's `HttpService`
can't call directly (creator off-sale search, group lookup, a player's saved
outfits). They go through [LocalRobloxRelay](https://github.com/RO-BURa/LocalRobloxRelay) when it runs on
your PC, otherwise through a proxy website (`roproxy.com` by default, changeable in
Settings → Advanced). Everything else works without it. Settings → Roblox web
requests can also turn this off.

## Saved data

Plugin settings (`%LOCALAPPDATA%\Roblox\<UserId>\InstalledPlugins\0\settings.json`,
shared with other plugins, so every key is prefixed):

| Key | Contents |
|---|---|
| `AvatarStudio_v1` | settings, favorites, recent items, colors, window positions |
| `AvatarStudio_outfits` | IDs of avatars saved on this PC |
| `AvatarStudio_outfit_<ID>` | one saved avatar each |

In the place: the `AvatarStudio_OutfitPath` attribute on ServerStorage (only if
you change the save location), the outfits folder (`ServerStorage/AvatarStudio_Outfits`
by default), and `AS_*` attributes on custom accessories. Settings → Saved data
lists all of it.

## Development

```
src/                 plugin source (Rojo project: default.project.json)
dev/serve.js         serves src/ to Studio for hot reloading
dev/mount.luau       mounts the plugin with mock windows (no restart needed)
dev/check-lang.js    lists Korean UI strings without an English translation
dev/lang/en.json     Korean → English pairs; dev/lang/build.js turns them into src/Lang.luau
.github/workflows/   pushing a vX.Y.Z tag builds the .rbxm and publishes a release
```

1. `node dev/serve.js`
2. In the Studio command bar:
   ```lua
   loadstring(game:GetService("HttpService"):GetAsync("http://127.0.0.1:34874/mount"))()
   ```
   Run it again to reload; `_G.AvatarStudioDev.destroy()` to remove it.

UI text is written in Korean in the source; `src/Lang.luau` holds the English
table and translates on screen. After adding text: `node dev/check-lang.js`, add the
missing `[Korean, English]` pairs to `dev/lang/en.json`, then `node dev/lang/build.js`.

Releasing: bump `src/Version.luau`, commit, then `git tag vX.Y.Z` and
`git push origin vX.Y.Z` (the workflow checks that the tag matches the version).

## License

[MIT](LICENSE). `src/LocalRobloxRelay.luau` is
[LocalRobloxRelay](https://github.com/RO-BURa/LocalRobloxRelay), CC0 1.0 (public domain).

---

### 한국어 요약

**Roblox와 관계없는 비공식 프로젝트입니다.** Roblox Corporation이 만들거나 승인·후원·지원하지
않으며, "Roblox"·"Roblox Studio"는 Roblox Corporation의 상표로, 이 플러그인이 무엇과 함께
쓰이는지 설명하기 위해서만 언급합니다.

Studio 안에서 마켓플레이스를 둘러보고, 리그에 입혀보고, 피부·체형을 고치고, 아바타를
저장·공유하고, 감정표현·애니메이션을 미리 볼 수 있는 플러그인입니다. 위의 `rojo build`
명령으로 로컬 플러그인 폴더에 빌드한 뒤 Studio를 재시작하면 됩니다. 크리에이터 판매 중지
검색 같은 일부 기능은 LocalRobloxRelay(선택)나 프록시 사이트를 거칩니다. 라이선스는 MIT입니다.
