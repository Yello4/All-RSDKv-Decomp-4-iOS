**New in this build (branch pause-menu, not released yet):**
- **Pause menu in every game:** a small pause button at the top centre of the screen opens Resume / Restart Game / Back to Library; the game and its sound stop while it is open. Restart Game and Back to Library close the app (iOS can't swap engines while one runs) – open All RSDK again from the Home Screen; after Restart Game the same game starts right away.
- **Sonic Origins is a group:** its card opens a screen with one card per game (Sonic 1, Sonic 2, Sonic CD, Sonic 3 & Knuckles), each with its own art from `Launcher/Art/sonic1`, `sonic2`, `soniccd`, `sonic3k` (`banner.jpg` + `logo.png`) and a back button.
- **Sonic Mania:** the built-in Mania Touch Controls mod and its generated art are gone – install the mod yourself in the game's `mods` folder. Its code has to be an iOS build (`ManiaTouchControls.dylib` or `.framework`) signed with the app, e.g. injected with ESign; Windows `.dll` files can't run on iOS. Touches reach the engine for such mods (all fingers, mapped onto the game area). `log.txt` says whether the mod's code loaded and why not.
- RSDKv2 (Sonic Nexus) touch controls stay as in the touch fix.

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
