# Mods compiled into the RSDKv5 / RSDKv5U engines

## ManiaTouchControls/
- Source: https://github.com/RSDKModding/RSDKv5-Example-Mods (folder `ManiaTouchControls/ManiaTouchControls`),
  commit 01789492409be959abf0b47fdf552bd066891bb8 (Oct 7 2025). Code unchanged.
- Author: Ducky (Rubberduckycooly) and RSDKModding contributors (`mod.ini` credits "Ducky").
- Compiling it into an iOS build (instead of loading a `.dylib`) follows WamWooWam's iOS fork of RSDKv5,
  https://github.com/WamWooWam/RSDKv5-Decompilation, release v1.3.2-ios ("Includes RSDKv5U, ManiaTouchControls &
  UltrawideMania"). There it is built as a framework; here it is pre-linked into the engine object
  (`engines/RSDKv5/engine.cmake`, `engines/RSDKv5/ios/glue.mm`, `Link.hpp`).

## GameAPI/C/GameAPI/
- Source: https://github.com/RSDKModding/RSDKv5-GameAPI (folder `C/GameAPI`), commit 929bc93. Unchanged.
- "RSDKv5 Modding API (C), by Rubberduckycooly & RMGRich".

## License status
Neither upstream repository carries a license file (checked Dec 27 2026). They are published by RSDKModding, the
same group as the RSDK decompilations in this repo, as examples for modding; they are included here for
non-commercial use with credit, under the same terms as the decompilations (`../LICENSE.md`). If RSDKModding asks
for removal or adds different terms, follow theirs.

The mod's sprite sheet (`build/Data/Sprites/Global/TouchControls.gif/.bin` upstream) is **not** included. The app
writes original replacement art made for All RSDK (`tools/mtc-art/make_art.py` -> `launcher/MTCArt.h`). Users who
want the original look can copy the upstream files into `Games/<game>/mods/ManiaTouchControls/Data/Sprites/Global/`.
