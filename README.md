# All RSDK for iOS

**A BIG launcher with every single version of the Retro Engine for only one device.**

One unsigned iOS app (sideload with SideStore, AltStore, Sideloadly or TrollStore) that contains the Retro Engine
(RSDK) decompilations behind one shared game library:

| Engine | Games | Source |
|---|---|---|
| RSDKv2 | Sonic Nexus (2008 demo), `Data.bin` | RSDKModding/RSDKv2-Decompilation (first iOS port, in this repo) |
| RSDKv3 | Sonic CD (incl. Sonic Origins data) | RSDKModding/RSDKv3-Decompilation via Yello4/RSDKv3-iOSmodda |
| RSDKv4 | Sonic 1 / Sonic 2 (2013 remasters, incl. Origins data) | RSDKModding/RSDKv4-Decompilation via Yello4/RSDKv4ios |
| RSDKv4+ | v4 fan games (Sonic Forever, Sonic 2 Absolute, ...) | via Yello4/rsdkv4-plusios |
| RSDKv5 / RSDKv5U | Sonic Mania (game code linked in) | RSDKModding/RSDKv5-Decompilation + RSDKModding/Sonic-Mania-Decompilation |

Which engines are in a given build is listed in that release's notes and in `HOW TO USE.txt` inside the app's folder.

**No game data is included.** Use the data files of games you own (or free fan games). DLC (Origins Plus / Mania Plus)
stays disabled, as the decomp licenses require for public builds.

## Using it

1. Install `AllRSDK.ipa`, open it once.
2. Tap **+ > Import Data File** and pick a `Data.rsdk` / `Data.bin` in Files. The app makes `Games/<name>/`, copies the
   file in and picks the engine (badge on the tile). Or copy data into `Files > On My iPhone > All RSDK > Games/<name>/`.
3. Tap a game to play. `•••` (or long-press) on a game: rename, engine override (v4 vs v4+, v5 vs v5U), Origins data,
   icon / banner / logo from Photos or Files, mods (on/off, drag to reorder, add a mod folder), Delete Game.
4. Each game keeps its own `saves/`, `mods/` (+ `modconfig.ini`, `modlog.txt`), `settings.ini` and `log.txt`.
5. Music button: loop your own track in the library (`Launcher/`); it stops before a game starts. Nothing is bundled.
6. To switch games, close the app from the app switcher and reopen it.

### Sonic Origins data
- Sonic 1 / Sonic 2 from Origins: RSDKv4 or RSDKv4+ (the engine recognises Origins data itself).
- Sonic CD from Origins: RSDKv3 with *Origins Data = Origins* (sets `GameType=1`; files named "...origins..." are
  guessed automatically).
- Sonic 3 & Knuckles from Origins is **not playable**: its game code has never been decompiled. The library recognises
  an RSDKv5 pack that isn't Sonic Mania and explains this instead of booting.

## How several engines live in one binary
Every decompilation uses the same global names (`Engine`, `LoadFile`, ...). Each engine is compiled on its own
(`engines/CMakeLists.txt`) and merged with `ld -r` into one object that exports a single symbol,
`AllRSDK_Engine_<name>`; everything else becomes local (`tools/prelink.sh`). The app links SDL2, libogg, libvorbis and
libtheora once. The launcher (`launcher/`) picks a game, changes into its folder and calls that engine's entry point.

## Changes to the engines
- Mod loader (v2, v4, v4+): mod files are matched by their path relative to the mod folder (upstream searched the
  absolute path for `Data/`, which on iOS hits `/Containers/Data/Application/...` or overflows 0x100 buffers), values
  are stored relative to the game folder; case-insensitive `mod.ini` / `modconfig.ini`; no crash on a missing folder;
  `mods/modlog.txt`. RSDKv3 has the same fixes from RSDKv3-iOSmodda ios-v1.3.0. RSDKv5 already scans relative paths.
- `Ini.cpp` (v2, v3, v4, v4+): 1 KB path/line buffers, bounded line reads.
- RSDKv2: on-screen touch controls (`engines/RSDKv2/ios/TouchControls.hpp`, `glue.cpp`), always drawn; fingers come from
  SDL's touch state, polled each frame and from the `SDL_FINGER*` events.
- RSDKv5 / RSDKv5U: the **Mania Touch Controls** mod (by Ducky, RSDKModding/RSDKv5-Example-Mods) and the C
  RSDKv5-GameAPI it is written against are compiled in (`engines/RSDKv5/mods/`), following WamWooWam's iOS fork of
  RSDKv5. The mod is pre-linked on its own (its globals share Sonic Mania's names) and `Link::Open()` hands
  `LogicFile=ManiaTouchControls` to it instead of a `.dylib`. The launcher writes the mod folder
  (`mods/ManiaTouchControls`: `mod.ini` + sprites) on a Mania game's first start. The sprites are original All RSDK
  art (`tools/mtc-art/make_art.py`); the mod's own sheet is not included because it has no license.
- RSDKv3: the launcher's Origins setting overrides `GameType`.
- Each engine's `ios/glue.mm` maps its old iOS hooks to the shared launcher.

## Building
GitHub Actions (`.github/workflows/build-ios.yml`) builds everything on macOS and uploads `AllRSDK.ipa`; tags `ios-v*`
publish a pre-release. Locally on a Mac: see the workflow steps (`tools/build-engine.sh <Engine>` then the Xcode build).

## Credits & licenses
- Retro Engine (RSDK) by Christian "Taxman" Whitehead / Evening Star.
- RSDKv2 decompilation: Rubberduckycooly and RMGRich. RSDKv3/v4 decompilations: Rubberduckycooly and st×tic (and
  contributors). RSDKv5(U) decompilation: Rubberduckycooly and chuliRMG. Sonic Mania decompilation: Rubberduckycooly,
  chuliRMG and contributors. All from https://github.com/RSDKModding.
- Mania Touch Controls mod: Ducky (Rubberduckycooly) and RSDKModding contributors,
  https://github.com/RSDKModding/RSDKv5-Example-Mods (C GameAPI: https://github.com/RSDKModding/RSDKv5-GameAPI).
  Building it into the iOS app follows WamWooWam's iOS fork, https://github.com/WamWooWam/RSDKv5-Decompilation
  (v1.3.2-ios). Touch control art in this app: original, made for All RSDK.
- RSDKv4+ and the earlier iOS ports (RSDKv3-iOSmodda, RSDKv4ios, rsdkv4-plusios, rsdkv5u-ios) are the bases used here.
- SDL2, libogg/libvorbis/libtheora (Xiph.org), tinyxml2, stb, asio, theoraplay, iniparser, miniz: their own licenses.
- Sonic the Hedgehog is a trademark of SEGA. This project is not affiliated with SEGA and contains no SEGA assets.

The decompilations' licenses (see `LICENSE.md` and each `engines/*/LICENSE.md`) apply: no commercial use, credit the
authors, no distribution of game assets, DLC off by default.
