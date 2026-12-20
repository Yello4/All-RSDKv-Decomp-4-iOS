# RSDKv3/v4 DECOMPILATION SOURCE CODE LICENSE v2

The code in this repository is a decompilation of RSDK (Retro-Engine) version 3 or 4.
There is original code in this repo, but most of the code is to be functionally the same as the version of RSDK this repo specifies.

This code is provided as-is, that is to say, without liability or warranty. 
Original authors of RSDK and authors of the decompilation are not held responsible for any damages or other claims said.

You may copy, modify, contribute, and distribute, for public or private use, **as long as the following are followed:**
- All pre-built executables provided TO ANYONE *PRIVATE OR OTHERWISE* **must be built with DLC disabled by __default.__**
  - A define, `RSDK_AUTOBUILD`, and a CMake flag, `RETRO_DISABLE_PLUS`, are already provided for you to force DLC off.
  - Creating a configuration setting *is allowed,* so long as it is set to off by default.
    - *No such configuration will be pushed to the master repository.*
  - This is to ensure an extra layer of legal protection for Sonic Origins Plus.
- You may not use the decompilation for commercial (any sort of profit) use.
- You must clearly specify that the decompilation and original code are not yours: the developers of both must be credited.
- You may not distribute assets used to run the game not directly provided by the repository (other than unique, modded assets).
- This license must be in all modified copies of source code, and all forks must follow this license.

Original RSDK author: Christian "Taxman" Whitehead

Decompilation authors: Rubberduckycooly and st×tic

---

This repository combines several RSDK decompilations. Each engine folder keeps its own license, which applies to that code:

- `engines/RSDKv2/LICENSE.md` - RSDKv2 decompilation (RSDKModding/RSDKv2-Decompilation)
- `engines/RSDKv3/LICENSE.md` - RSDKv3 decompilation (RSDKModding/RSDKv3-Decompilation, via Yello4/RSDKv3-iOSmodda)
- `engines/RSDKv4/LICENSE.md` - RSDKv4 decompilation (RSDKModding/RSDKv4-Decompilation, via Yello4/RSDKv4ios)
- `engines/RSDKv4Plus/LICENSE.md` - RSDKv4+ (via Yello4/rsdkv4-plusios)
- `engines/RSDKv5/LICENSE.md` - RSDKv5(U) decompilation (RSDKModding/RSDKv5-Decompilation)
- `engines/RSDKv5/Mania-LICENSE.md` - Sonic Mania decompilation (RSDKModding/Sonic-Mania-Decompilation)

Every build of this app is made with RETRO_DISABLE_PLUS / RSDK_AUTOBUILD on (DLC disabled), it is not for commercial use,
and it ships no game assets.
