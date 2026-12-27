**New in this build – touch controls fixed (branch touch-fix, not released yet):**
- **Sonic Mania (RSDKv5 and RSDKv5U) now has on-screen touch controls:** the **Mania Touch Controls** mod by Ducky ([RSDKModding/RSDKv5-Example-Mods](https://github.com/RSDKModding/RSDKv5-Example-Mods)) is compiled into both engines, the way [WamWooWam's iOS fork](https://github.com/WamWooWam/RSDKv5-Decompilation) ships it. Its folder `mods/ManiaTouchControls` is added and switched on the first time a Mania game starts (turn it off in ••• > Mods). The button art is new art drawn for All RSDK (the mod's own sprite sheet has no license, so it isn't included); to use the mod's original art, copy its `Data/Sprites/Global/TouchControls.bin` and `.gif` into `mods/ManiaTouchControls/Data/Sprites/Global/`.
- **RSDKv2 (Sonic Nexus):** the controls are always drawn (before, they only showed after a touch was seen), fingers are also read from SDL's touch events like RSDKv3/v4 do, the d-pad answers anywhere on the left half and jump anywhere on the right half, START is the top-right corner. `log.txt` now notes the first touch.
- The game library's window is taken out of the way of the game's window (no touches, below normal level).

**New in ios-v1.1.0 – Retro Sonic look:** the library is now wide banner rows with the game's logo on the left and a round arrow on the right, round black + / gear / music buttons and a see-through top bar. **Sonic Origins** gets its own card: put all its `.rsdk` files in one `Games/Sonic Origins` folder, tap the card and pick a game (each gets its own sub folder, saves and settings). Optional theme art (background, banners, logos) is read from `Launcher/background.jpg` and `Launcher/Art/<game>/banner.jpg + logo.png` in Files – none is bundled.

Unsigned iOS build of **All RSDK**: one game library with every Retro Engine decompilation inside one app. **No game data, mods, scripts, videos or music included.**

**Engines in this build:** RSDKv2 (Sonic Nexus 2008 demo, `Data.bin`) · RSDKv3 (Sonic CD) · RSDKv4 (Sonic 1/2) · RSDKv4+ (v4 fan games) · RSDKv5 + Sonic Mania · RSDKv5U + Sonic Mania

1. Install **AllRSDK.ipa** with SideStore, AltStore, Sideloadly or TrollStore.
2. Open it, tap **+ > Import Data File…** and pick your `Data.rsdk` / `Data.bin` in Files. The engine is picked from the data (badge on each game); change it in ••• > Engine (RSDKv4 vs RSDKv4+, RSDKv5 vs RSDKv5U).
3. ••• (or long-press) on a game: rename, Engine, Origins Data, icon/banner/logo from Photos or Files, Mods (on/off, Edit to drag the order, + to add a mod folder from Files), **Delete Game** (red confirmation; deletes the game's whole folder incl. data, saves, mods and art).
4. Each game has its own folder in Files > On My iPhone > All RSDK > Games/<name>: data, `saves/`, `mods/` (`modconfig.ini`, `modlog.txt`), settings and `log.txt`. Read `HOW TO USE.txt` at the top.
5. ♪ in the library: your own launcher music from `Launcher/` (Choose Music, on/off, volume, Remove). It stops before a game starts.
6. To switch games, close the app from the app switcher and reopen it.

**Sonic Origins data:** Sonic 1/2 → RSDKv4 or RSDKv4+ (the engine detects Origins data itself). Sonic CD → RSDKv3 with ••• > Origins Data = Origins (GameType=1; files named "…origins…" are guessed). **Sonic 3 & Knuckles from Origins can't be played** – its game code has never been decompiled; the library recognises an RSDKv5 pack that isn't Sonic Mania and explains this instead of booting. DLC (Origins Plus / Mania Plus) stays disabled, as the decomp licenses require.

**RSDKv2** is a new iOS port: on-screen touch controls (d-pad left, A/B right, START top right) appear when you touch the screen; game controllers work too.
**Mods:** mod files are matched relative to the mod folder in every engine (the old "first Data/ in the path" bug never matched on iOS). Sonic Mania code mods (.dll/.so) can't run on iOS; data mods can.

Built and checked in GitHub Actions only (compiles, links, no game data in the IPA); **not tested on a device yet**.
