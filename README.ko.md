# Avatar Studio

[English](README.md) · **한국어**

Roblox Studio 안에서 리그에 옷을 입히는 플러그인입니다. 마켓플레이스를 둘러보고, 아이템을
입혀보고, 피부·체형을 고치고, 아바타를 저장·공유하고, 감정표현과 애니메이션을 미리 볼 수
있습니다. Studio를 떠날 필요가 없습니다.

> **Roblox와 관계없는 비공식 프로젝트입니다.** Avatar Studio는 개인이 만든 독립 프로젝트로,
> Roblox Corporation이 만들거나 승인·후원·지원하지 않습니다. "Roblox"와 "Roblox Studio"는
> Roblox Corporation의 상표이며, 이 플러그인이 무엇과 함께 쓰이는지 설명하기 위해서만
> 언급합니다.

## 설치 (초보자 가이드)

1. **[AvatarStudio.rbxm](https://github.com/RO-BURa/RobloxAvatarStudio/releases/latest/download/AvatarStudio.rbxm)** 을
   다운로드합니다. (항상 최신 버전입니다. 변경 내용은 [최신 릴리즈](https://github.com/RO-BURa/RobloxAvatarStudio/releases/latest) 페이지에 있습니다.)
2. Roblox Studio 맨 위의 **플러그인** 탭에서 **플러그인 폴더**를 누릅니다.
3. 다운로드한 `AvatarStudio.rbxm`을 그 폴더에 넣습니다. (Windows에서는 `%LOCALAPPDATA%\Roblox\Plugins`)
4. Roblox Studio를 다시 시작하면 플러그인 탭에 **Avatar Studio** 버튼이 생깁니다.

업데이트할 때는 새 파일을 받아서 예전 파일을 덮어쓰면 됩니다.

<p>
  <img src="docs/marketplace.png" alt="마켓플레이스" height="420">
  <img src="docs/my-avatars.png" alt="내 아바타" height="420">
</p>

![아바타 편집, 악세서리 조정, 레이어드 의류 순서, 애니메이션 창](docs/editor.webp)

## 기능

- **마켓플레이스** (크리에이터 스토어 스타일)
  - 카테고리, 검색, 정렬·가격·크리에이터 필터, 즐겨찾기, 최근 입어본 아이템
  - 아이템 페이지: 3D로 입혀보기(내 아바타 또는 회색 더미), 비슷한 아이템, 번들 구성품
  - Shift+클릭(또는 셔츠 버튼)으로 입기·벗기, 감정표현은 리그에서 재생
  - 크리에이터의 아이템을 카테고리별로, 판매 중지 아이템까지 (LocalRobloxRelay 사용)
  - 몸 파츠(머리, 몸통, 팔, 다리), 커뮤니티 전용 필터, 기어
- **아바타 편집**
  - 회전 미리보기, 착용·피부·체형 탭, 체형 수치 직접 입력, HSV 색상
  - R6 ↔ R15 변환 (커스텀 아이템, 스크립트, 속성, 안에 든 리그 유지)
  - 레이어드 의류 순서, 악세서리 미세 조정 (슬라이더 또는 Studio 이동·회전·크기 도구),
    커스텀 악세서리와 툴
  - 리그 여러 개 선택: 한 번에 입히기 (파란색 = 모두 착용, 보라색 = 일부만)
- **내 아바타**
  - 유저 이름(그 유저가 저장한 아웃핏 포함), 아웃핏 ID, 번들, 공유 코드, 파일로 가져오기
  - 이 PC 또는 플레이스에 저장(팀 크리에이트와 공유), 이름 검색
  - 공유 코드(`AVS1:…`)와 `.avatar` 파일, 표준이 아닌 리그는 모델 통째로 저장
- **애니메이션 창**: 감정표현, 애니메이션 팩, 즐겨찾기, 타임라인, 속도, 일시정지, 포즈 고정
- **뷰포트 패널**: 빠른 버튼, 착용 아이템 가격 합계와 구매 링크
- 한국어·영어 UI (Studio·Windows 언어 자동), 다크·라이트 테마
- **스크립트로 제어**: 명령 모음, 다른 플러그인, AI 도구에서 쓸 수 있는 `_G.AvatarStudio_akspp`
  API — [docs/API.md](docs/API.md) 참고

## 소스에서 빌드

[Rojo](https://rojo.space)로 직접 빌드할 수도 있습니다.

```
rojo build -o "%LOCALAPPDATA%\Roblox\Plugins\AvatarStudio.rbxm"
```

## Roblox 웹 API (선택)

몇몇 기능(크리에이터 판매 중지 검색, 그룹 찾기, 유저가 저장한 아웃핏)은 공개 `roblox.com` 웹
API가 필요한데, Studio의 `HttpService`는 여기에 직접 요청할 수 없습니다. 그래서 PC에서
[LocalRobloxRelay](https://github.com/RO-BURa/LocalRobloxRelay)가 실행 중이면 그걸 거치고,
아니면 프록시 사이트(기본 `roproxy.com`, 설정 → 고급에서 변경)를 거칩니다. 나머지 기능은
없어도 됩니다. 설정 → Roblox 웹 요청에서 끌 수도 있습니다.

## 저장되는 데이터

플러그인 설정(`%LOCALAPPDATA%\Roblox\<UserId>\InstalledPlugins\0\settings.json`, 다른
플러그인과 같이 쓰는 파일이라 모든 키에 접두사가 붙습니다):

| 키 | 내용 |
|---|---|
| `AvatarStudio_v1` | 설정, 즐겨찾기, 최근 아이템, 색상, 창 위치 |
| `AvatarStudio_outfits` | 이 PC에 저장한 아바타 ID 목록 |
| `AvatarStudio_outfit_<ID>` | 저장한 아바타 하나씩 |

플레이스 안: ServerStorage의 `AvatarStudio_OutfitPath` 속성(저장 위치를 바꾼 경우만), 아웃핏
폴더(기본 `ServerStorage/AvatarStudio_Outfits`), 커스텀 악세서리의 `AS_*` 속성. 설정 →
저장된 데이터에서 전부 볼 수 있습니다.

## 개발

```
src/                 플러그인 소스 (Rojo 프로젝트: default.project.json)
dev/serve.js         src/를 Studio에 제공 (핫 리로드)
dev/mount.luau       가짜 창으로 플러그인을 띄움 (재시작 필요 없음)
dev/check-lang.js    영어 번역이 없는 한국어 UI 문구 목록
dev/lang/en.json     한국어 → 영어 쌍; dev/lang/build.js가 src/Lang.luau로 만듦
.github/workflows/   vX.Y.Z 태그를 푸시하면 .rbxm을 빌드해서 릴리즈에 올림
```

1. `node dev/serve.js`
2. Studio 명령 모음에서:
   ```lua
   loadstring(game:GetService("HttpService"):GetAsync("http://127.0.0.1:34874/mount"))()
   ```
   다시 실행하면 새로 불러오고, `_G.AvatarStudioDev.destroy()`로 제거합니다.

UI 문구는 소스에 한국어로 쓰고, `src/Lang.luau`의 영어 표로 화면에서 번역합니다. 문구를
추가했으면 `node dev/check-lang.js`로 빠진 걸 찾아 `dev/lang/en.json`에 `[한국어, 영어]`
쌍을 넣고 `node dev/lang/build.js`를 실행합니다.

릴리즈: `src/Version.luau` 버전을 올리고 커밋한 뒤 `git tag vX.Y.Z`,
`git push origin vX.Y.Z` (워크플로가 태그와 버전이 같은지 확인합니다).

## 라이선스

[MIT](LICENSE). `src/LocalRobloxRelay.luau`는
[LocalRobloxRelay](https://github.com/RO-BURa/LocalRobloxRelay)이며 CC0 1.0(퍼블릭 도메인)입니다.
