#ifndef ALLRSDK_LIBRARY_HPP
#define ALLRSDK_LIBRARY_HPP

// Shared between Shared.mm (paths, mods, data detection, app entry) and GameLibrary.mm (the UIKit library).

#include <string>
#include <vector>

enum RLEngine {
    RLEngineUnknown = 0,
    RLEngineV2,
    RLEngineV3,
    RLEngineV4,
    RLEngineV4Plus,
    RLEngineV5,
    RLEngineV5U,
    RLEngineCount,
};

// "RSDKv4" etc. (the key stored in game.json), the short badge ("v4+"), a long name ("RSDKv4 (Sonic 1 & 2)")
const char *RL_EngineKey(RLEngine e);
const char *RL_EngineBadge(RLEngine e);
const char *RL_EngineTitle(RLEngine e);
RLEngine RL_EngineFromKey(const std::string &key);
// Whether this IPA was built with that engine (the CI may ship a subset while an engine is being ported).
bool RL_EngineIncluded(RLEngine e);

// What the data in a game folder looks like
struct RLDataInfo {
    RLEngine engine   = RLEngineUnknown; // best guess from the data file
    std::string file;                    // Data.rsdk / Data.bin / some.rsdk / Data (folder), relative to the game folder
    bool folder       = false;           // loose Data folder
    bool originsGuess = false;           // the file/folder name says Origins
    bool notMania     = false;           // an RSDKv5 pack without Sonic Mania's stages (e.g. Sonic 3 & Knuckles from Origins)
    std::string note;                    // human readable detail ("RSDKv5 data pack", ...)
};
RLDataInfo RL_DetectData(const std::string &gameDir);
// Detect from one file (used when importing)
RLEngine RL_DetectFile(const std::string &path, bool *notMania);

struct IOSMod {
    std::string folder;
    std::string name;
    bool active     = false;
    bool txtScripts = false;
};

// Mods inside one game's mods folder, in the engine's order (modconfig.ini first, new folders after, off).
std::vector<IOSMod> iOS_ScanMods(const std::string &modsDir);
// Writes <modsDir>/modconfig.ini the way that engine reads it ([mods] x=true for v2-v4, [Mods] x=y for v5).
void iOS_SaveModConfig(const std::string &modsDir, const std::vector<IOSMod> &mods, RLEngine engine);
std::string iOS_FindNoCase(const std::string &dir, const std::string &name);
// Decompiled Scripts folder for text-script mods relative to the game folder, or "".
std::string iOS_FindScriptsFolder(const std::string &root);
// One-line summary from <modsDir>/modlog.txt, or "".
std::string iOS_LastModRun(const std::string &modsDir);

struct IOSGameChoice {
    std::string root;
    std::string saves;
    std::string name;
    RLEngine engine = RLEngineUnknown;
    int origins     = -1; // -1 auto, 0 original release, 1 Origins
    bool legacyRoot = false;
};

// Restart Game from the pause menu: remember the running game so the next app start launches it without the library.
void AllRSDK_SetCurrentChoice(const IOSGameChoice &choice);
bool iOS_WriteRelaunchChoice(const std::string &docs);
void iOS_ClearRelaunchChoice(const std::string &docs);
bool iOS_TakeRelaunchChoice(const std::string &docs, IOSGameChoice *choice); // reads and deletes it

// Shows the library and blocks (spinning the main run loop) until a game is picked.
bool iOS_RunGameLibrary(const std::string &docs, IOSGameChoice *choice);

#endif
