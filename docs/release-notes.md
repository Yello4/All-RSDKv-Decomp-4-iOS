Unsigned iOS build of **All RSDK**: one game library with the Retro Engine decompilations inside one app. **No game data included.**

1. Install **AllRSDK.ipa** with SideStore, AltStore, Sideloadly or TrollStore.
2. Open it, tap **+ > Import Data File**, pick your Data.rsdk / Data.bin from Files. The engine is picked from the data (badge on each game); change it in ••• > Engine.
3. ••• on a game: rename, Engine, Origins Data, icon/banner/logo, Mods (on/off, drag to reorder, add a mod folder), Delete Game.
4. Each game has its own saves, mods, settings and log in Files > On My iPhone > All RSDK > Games/<name>. Read HOW TO USE.txt there.
5. To switch games, close the app from the app switcher and reopen it.

Sonic Origins: Sonic 1/2 → RSDKv4/v4+, Sonic CD → RSDKv3 (Origins Data = Origins). Sonic 3 & Knuckles from Origins can't be played (its code isn't decompiled); the library tells you so.
DLC (Origins Plus / Mania Plus) is disabled, as the decomp licenses require. Built and checked in CI only; not tested on a device yet.

Engines in this build: see the "Engines linked in" step of the CI run and HOW TO USE.txt in the app's folder.
