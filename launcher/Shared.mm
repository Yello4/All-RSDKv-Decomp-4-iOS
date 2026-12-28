// All-RSDK iOS: app entry (SDL_main), shared paths for the engines (AllRSDK.h), mod config, data detection and the
// HOW TO USE.txt file. One engine runs per app launch: the game library picks a game, the app changes into that game's
// folder and calls that engine's entry point. To switch games the app closes and is opened again (the pause menu,
// PauseMenu.mm, does that; every decompilation keeps its state in globals and none of them can be shut down and booted
// again safely). "Restart Game" leaves Launcher/relaunch.txt behind so the next start skips the library.
//
// No game data is bundled with the app.

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <CommonCrypto/CommonDigest.h>

#include "SDL.h"

#include <sys/utsname.h>
#include <sys/stat.h>
#include <unistd.h>
#include <string>
#include <vector>
#include <algorithm>
#include <cstdio>
#include <cstdarg>
#include <cstring>
#include <cstdlib>

#include "AllRSDK.h"
#include "Library.hpp"
#include "LauncherMusic.h"

#ifndef RSDK_IOS_PORT_VERSION
#define RSDK_IOS_PORT_VERSION "dev"
#endif

static std::string Lower(std::string s);

static std::string g_docs;
static std::string g_root;
static std::string g_saves;
static std::string g_name;
static int g_origins = -1;

const char *AllRSDK_DocumentsPath(void) { return g_docs.c_str(); }
const char *AllRSDK_GameRoot(void) { return g_root.empty() ? g_docs.c_str() : g_root.c_str(); }
const char *AllRSDK_SavesPath(void) { return g_saves.empty() ? AllRSDK_GameRoot() : g_saves.c_str(); }
const char *AllRSDK_GameName(void) { return g_name.c_str(); }
int AllRSDK_OriginsMode(void) { return g_origins; }
const char *AllRSDK_PortVersion(void) { return RSDK_IOS_PORT_VERSION; }

void AllRSDK_Log(const char *fmt, ...)
{
    std::string path = std::string(AllRSDK_GameRoot()) + "/log.txt";
    FILE *f          = fopen(path.c_str(), "a");
    if (!f)
        return;
    va_list args;
    va_start(args, fmt);
    vfprintf(f, fmt, args);
    va_end(args);
    fputc('\n', f);
    fclose(f);
}

// ---------------------------------------------------------------------------------------------
// engines
// ---------------------------------------------------------------------------------------------

const char *RL_EngineKey(RLEngine e)
{
    switch (e) {
        case RLEngineV2: return "RSDKv2";
        case RLEngineV3: return "RSDKv3";
        case RLEngineV4: return "RSDKv4";
        case RLEngineV4Plus: return "RSDKv4Plus";
        case RLEngineV5: return "RSDKv5";
        case RLEngineV5U: return "RSDKv5U";
        default: return "auto";
    }
}

const char *RL_EngineBadge(RLEngine e)
{
    switch (e) {
        case RLEngineV2: return "v2";
        case RLEngineV3: return "v3";
        case RLEngineV4: return "v4";
        case RLEngineV4Plus: return "v4+";
        case RLEngineV5: return "v5";
        case RLEngineV5U: return "v5U";
        default: return "?";
    }
}

const char *RL_EngineTitle(RLEngine e)
{
    switch (e) {
        case RLEngineV2: return "RSDKv2 (Sonic Nexus 2008 demo)";
        case RLEngineV3: return "RSDKv3 (Sonic CD)";
        case RLEngineV4: return "RSDKv4 (Sonic 1 & 2)";
        case RLEngineV4Plus: return "RSDKv4+ (fan games, Forever, Absolute)";
        case RLEngineV5: return "RSDKv5 + Sonic Mania";
        case RLEngineV5U: return "RSDKv5U + Sonic Mania";
        default: return "Unknown";
    }
}

RLEngine RL_EngineFromKey(const std::string &key)
{
    for (int e = RLEngineV2; e < RLEngineCount; ++e)
        if (Lower(key) == Lower(RL_EngineKey((RLEngine)e)))
            return (RLEngine)e;
    return RLEngineUnknown;
}

bool RL_EngineIncluded(RLEngine e)
{
    switch (e) {
#if ALLRSDK_HAS_RSDKv2
        case RLEngineV2: return true;
#endif
#if ALLRSDK_HAS_RSDKv3
        case RLEngineV3: return true;
#endif
#if ALLRSDK_HAS_RSDKv4
        case RLEngineV4: return true;
#endif
#if ALLRSDK_HAS_RSDKv4Plus
        case RLEngineV4Plus: return true;
#endif
#if ALLRSDK_HAS_RSDKv5
        case RLEngineV5: return true;
#endif
#if ALLRSDK_HAS_RSDKv5U
        case RLEngineV5U: return true;
#endif
        default: return false;
    }
}

// ---------------------------------------------------------------------------------------------
// small helpers
// ---------------------------------------------------------------------------------------------

static std::string Lower(std::string s)
{
    std::transform(s.begin(), s.end(), s.begin(), [](unsigned char c) { return (char)std::tolower(c); });
    return s;
}

static std::string Trim(std::string s)
{
    size_t a = s.find_first_not_of(" \t\r\n");
    if (a == std::string::npos)
        return "";
    size_t b = s.find_last_not_of(" \t\r\n");
    return s.substr(a, b - a + 1);
}

static bool EndsWithNoCase(const std::string &s, const std::string &suffix)
{
    if (suffix.size() > s.size())
        return false;
    return Lower(s.substr(s.size() - suffix.size())) == Lower(suffix);
}


static bool FileExists(const std::string &path)
{
    FILE *f = fopen(path.c_str(), "rb");
    if (f) {
        fclose(f);
        return true;
    }
    return false;
}

static bool IsDir(const std::string &path)
{
    BOOL dir = NO;
    @autoreleasepool {
        if (![[NSFileManager defaultManager] fileExistsAtPath:[NSString stringWithUTF8String:path.c_str()] isDirectory:&dir])
            return false;
    }
    return dir == YES;
}

static long long FileSize(const std::string &path)
{
    FILE *f = fopen(path.c_str(), "rb");
    if (!f)
        return -1;
    fseek(f, 0, SEEK_END);
    long long size = ftell(f);
    fclose(f);
    return size;
}


static std::vector<std::string> ListDir(const std::string &dirPath)
{
    std::vector<std::string> names;
    @autoreleasepool {
        NSString *dir  = [NSString stringWithUTF8String:dirPath.c_str()];
        NSArray *items = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:nil];
        for (NSString *item in items) names.push_back([item UTF8String]);
    }
    std::sort(names.begin(), names.end(), [](const std::string &a, const std::string &b) { return Lower(a) < Lower(b); });
    return names;
}

static void MakeDir(const std::string &path)
{
    @autoreleasepool {
        [[NSFileManager defaultManager] createDirectoryAtPath:[NSString stringWithUTF8String:path.c_str()]
                                  withIntermediateDirectories:YES
                                                   attributes:nil
                                                        error:nil];
    }
}

std::string iOS_FindNoCase(const std::string &dir, const std::string &name)
{
    for (const std::string &entry : ListDir(dir))
        if (Lower(entry) == Lower(name))
            return entry;
    return "";
}

// ---------------------------------------------------------------------------------------------
// mods (per game: <game folder>/mods)
// ---------------------------------------------------------------------------------------------

// Reads "key=value" pairs from a simple ini; section "" means top level (before any [section])
static std::vector<std::pair<std::string, std::string>> ReadIniSection(const std::string &path, const std::string &section)
{
    std::vector<std::pair<std::string, std::string>> out;
    FILE *f = fopen(path.c_str(), "r");
    if (!f)
        return out;
    std::string current;
    char buf[0x400];
    while (fgets(buf, sizeof(buf), f)) {
        std::string line = Trim(buf);
        if (line.empty() || line[0] == ';' || line[0] == '#')
            continue;
        if (line[0] == '[') {
            size_t end = line.find(']');
            current    = Lower(Trim(line.substr(1, end == std::string::npos ? std::string::npos : end - 1)));
            continue;
        }
        if (current != Lower(section))
            continue;
        size_t eq = line.find('=');
        if (eq == std::string::npos)
            continue;
        out.push_back({ Trim(line.substr(0, eq)), Trim(line.substr(eq + 1)) });
    }
    fclose(f);
    return out;
}

static bool IniTrue(const std::string &v)
{
    std::string l = Lower(v);
    return l == "true" || l == "1" || l == "y" || l == "yes";
}

static bool LoadModInfo(const std::string &modsDir, const std::string &folder, bool active, IOSMod *mod)
{
    std::string dir = modsDir + "/" + folder;
    if (!IsDir(dir))
        return false;
    std::string ini = iOS_FindNoCase(dir, "mod.ini");
    if (ini.empty())
        return false;

    mod->folder = folder;
    mod->name   = folder;
    mod->active = active;
    for (auto &kv : ReadIniSection(dir + "/" + ini, "")) {
        std::string key = Lower(kv.first);
        if (key == "name" && !kv.second.empty())
            mod->name = kv.second;
        else if (key == "txtscripts")
            mod->txtScripts = IniTrue(kv.second);
    }
    return true;
}

static bool IsJunkName(const std::string &n) { return n.empty() || n[0] == '.' || n == "__MACOSX"; }

static bool OnlyJunkLeft(const std::string &dir)
{
    for (const std::string &left : ListDir(dir))
        if (!IsJunkName(left))
            return false;
    return true;
}

static void RemoveTree(const std::string &path)
{
    @autoreleasepool {
        [[NSFileManager defaultManager] removeItemAtPath:[NSString stringWithUTF8String:path.c_str()] error:nil];
    }
}

// Unzipping in the Files app often leaves a mod one folder too deep: mods/megamisadditions_65bc4/MegAmisAdditions/mod.ini.
// The engine only looks at mods/<folder>/mod.ini, so move such mods up one level (also handles packs of several mods).
static void FixNestedMods(const std::string &modsDir)
{
    for (const std::string &entry : ListDir(modsDir)) {
        if (IsJunkName(entry))
            continue;
        std::string dir = modsDir + "/" + entry;
        if (!IsDir(dir) || !iOS_FindNoCase(dir, "mod.ini").empty())
            continue;

        std::vector<std::string> inner;
        for (const std::string &sub : ListDir(dir))
            if (!IsJunkName(sub) && IsDir(dir + "/" + sub) && !iOS_FindNoCase(dir + "/" + sub, "mod.ini").empty())
                inner.push_back(sub);
        if (inner.empty())
            continue;

        // mods/X/X/mod.ini: move the wrapper out of the way first
        std::string from = dir;
        bool sameName    = false;
        for (auto &sub : inner)
            if (Lower(sub) == Lower(entry))
                sameName = true;
        if (sameName) {
            from = modsDir + "/.unpacking-" + entry;
            if (rename(dir.c_str(), from.c_str()) != 0)
                continue;
        }
        for (auto &sub : inner) {
            std::string target = modsDir + "/" + sub;
            if (!iOS_FindNoCase(modsDir, sub).empty()) {
                NSLog(@"[All RSDK] mods/%s/%s: mods/%s already exists, left in place", entry.c_str(), sub.c_str(), sub.c_str());
                continue;
            }
            if (rename((from + "/" + sub).c_str(), target.c_str()) == 0)
                NSLog(@"[All RSDK] moved nested mod mods/%s/%s up to mods/%s", entry.c_str(), sub.c_str(), sub.c_str());
        }
        if (OnlyJunkLeft(from))
            RemoveTree(from);
        else if (sameName)
            rename(from.c_str(), dir.c_str());
    }
}

std::string iOS_FindScriptsFolder(const std::string &root)
{
    // a usable decompiled Scripts folder has Global/ in it (the game's own Data/Scripts holds only ByteCode/)
    auto usable = [](const std::string &dir) { return IsDir(dir) && !iOS_FindNoCase(dir, "Global").empty(); };

    std::string top = iOS_FindNoCase(root, "Scripts");
    if (!top.empty() && usable(root + "/" + top))
        return top;
    for (const std::string &entry : ListDir(root)) {
        std::string l = Lower(entry);
        if (IsJunkName(entry) || l == "mods" || l == "saves" || !IsDir(root + "/" + entry))
            continue;
        std::string sub = iOS_FindNoCase(root + "/" + entry, "Scripts");
        if (!sub.empty() && usable(root + "/" + entry + "/" + sub))
            return entry + "/" + sub;
    }
    return "";
}

std::string iOS_LastModRun(const std::string &modsDir)
{
    std::string name = iOS_FindNoCase(modsDir, "modlog.txt");
    if (name.empty())
        return "";
    FILE *f = fopen((modsDir + "/" + name).c_str(), "r");
    if (!f)
        return "";
    std::string summary;
    int modFiles = 0, scripts = 0, missing = 0;
    char buf[0x400];
    while (fgets(buf, sizeof(buf), f)) {
        std::string line = buf;
        if (line.rfind("SUMMARY: ", 0) == 0)
            summary = Trim(line.substr(9));
        else if (line.rfind("mod ", 0) == 0)
            ++modFiles;
        else if (line.rfind("script ", 0) == 0)
            ++scripts;
        else if (line.rfind("MISSING ", 0) == 0)
            ++missing;
    }
    fclose(f);
    if (summary.empty())
        return "";
    char tail[0x100];
    snprintf(tail, sizeof(tail), "; used %d mod files and %d loose scripts", modFiles, scripts);
    std::string out = summary + tail;
    if (missing) {
        snprintf(tail, sizeof(tail), "; %d files MISSING", missing);
        out += tail;
    }
    return out;
}

std::vector<IOSMod> iOS_ScanMods(const std::string &modsDir)
{
    std::vector<IOSMod> mods;
    if (!IsDir(modsDir))
        return mods;

    FixNestedMods(modsDir);

    std::string cfgName = iOS_FindNoCase(modsDir, "modconfig.ini");
    if (!cfgName.empty()) {
        for (auto &kv : ReadIniSection(modsDir + "/" + cfgName, "mods")) {
            IOSMod mod;
            if (LoadModInfo(modsDir, kv.first, IniTrue(kv.second), &mod))
                mods.push_back(mod);
        }
    }

    for (const std::string &entry : ListDir(modsDir)) {
        bool known = false;
        for (auto &m : mods)
            if (m.folder == entry)
                known = true;
        if (known || IsJunkName(entry))
            continue;
        IOSMod mod;
        if (LoadModInfo(modsDir, entry, false, &mod))
            mods.push_back(mod);
    }
    return mods;
}
void iOS_SaveModConfig(const std::string &modsDir, const std::vector<IOSMod> &mods, RLEngine engine)
{
    MakeDir(modsDir);
    std::string cfgName = iOS_FindNoCase(modsDir, "modconfig.ini");
    if (!cfgName.empty() && cfgName != "modconfig.ini")
        remove((modsDir + "/" + cfgName).c_str());

    FILE *f = fopen((modsDir + "/modconfig.ini").c_str(), "w");
    if (!f) {
        NSLog(@"[All RSDK] could not write %s/modconfig.ini", modsDir.c_str());
        return;
    }
    bool v5 = engine == RLEngineV5 || engine == RLEngineV5U;
    // RSDKv5's iniparser reads section "Mods" and y/n; v2-v4's IniParser reads "mods" and true/false. List order = load order.
    fprintf(f, v5 ? "[Mods]\n" : "[mods]\n");
    for (auto &m : mods) fprintf(f, "%s=%s\n", m.folder.c_str(), v5 ? (m.active ? "y" : "n") : (m.active ? "true" : "false"));
    fclose(f);
}

// ---------------------------------------------------------------------------------------------
// data detection
// ---------------------------------------------------------------------------------------------

static bool ReadBytes(const std::string &path, long offset, void *buf, size_t n)
{
    FILE *f = fopen(path.c_str(), "rb");
    if (!f)
        return false;
    bool ok = fseek(f, offset, SEEK_SET) == 0 && fread(buf, 1, n, f) == n;
    fclose(f);
    return ok;
}

// RSDKv5 packs list their files by the MD5 of the lowercase path. Sonic Mania has Press Garden (PSZ1), Sonic 3 & Knuckles
// (Origins) doesn't, so a v5 pack that has a GameConfig but no PSZ1 scene is not Mania.
static bool V5PackHas(const std::string &path, const char *file, bool *readable)
{
    unsigned char md5[16];
    CC_MD5(file, (CC_LONG)strlen(file), md5);
    FILE *f = fopen(path.c_str(), "rb");
    if (!f)
        return false;
    unsigned char head[8];
    bool found = false;
    if (fread(head, 1, 8, f) == 8) {
        unsigned count = head[6] | (head[7] << 8);
        if (readable)
            *readable = count > 0;
        std::vector<unsigned char> table((size_t)count * 24);
        if (count && fread(table.data(), 1, table.size(), f) == table.size()) {
            for (unsigned i = 0; i < count && !found; ++i) {
                const unsigned char *h = &table[(size_t)i * 24];
                if (memcmp(h, md5, 16) == 0)
                    found = true;
                else { // also accept the four 32-bit words byte-swapped
                    bool same = true;
                    for (int w = 0; w < 4 && same; ++w)
                        for (int b = 0; b < 4 && same; ++b)
                            if (h[w * 4 + b] != md5[w * 4 + 3 - b])
                                same = false;
                    found = same;
                }
            }
        }
    }
    fclose(f);
    return found;
}

RLEngine RL_DetectFile(const std::string &path, bool *notMania)
{
    if (notMania)
        *notMania = false;
    if (EndsWithNoCase(path, ".bin"))
        return RLEngineV2; // Data.bin: RSDKv2 (Sonic Nexus); Data.rsdk is v3 and later
    unsigned char sig[6] = { 0 };
    if (!ReadBytes(path, 0, sig, 6))
        return RLEngineUnknown;
    if (memcmp(sig, "RSDK", 4) == 0) {
        switch (sig[5]) {
            case '5': {
                bool readable = false;
                bool hasConfig = V5PackHas(path, "data/game/gameconfig.bin", &readable);
                bool mania     = V5PackHas(path, "data/stages/psz1/scene1.bin", nullptr);
                if (notMania && hasConfig && !mania)
                    *notMania = true;
                return RLEngineV5U;
            }
            case '3': return RLEngineV3;
            case '4':
            case 'B': return RLEngineV4;
            default: return RLEngineV4;
        }
    }
    return RLEngineV3; // RSDKv3 (Sonic CD) packs have no "RSDK" signature
}

static RLEngine DetectDataFolder(const std::string &dataDir)
{
    std::string game = iOS_FindNoCase(dataDir, "Game");
    if (game.empty())
        return RLEngineUnknown;
    std::string cfgName = iOS_FindNoCase(dataDir + "/" + game, "GameConfig.bin");
    if (cfgName.empty())
        return RLEngineUnknown;
    std::string cfg = dataDir + "/" + game + "/" + cfgName;
    unsigned char head[0x50] = { 0 };
    FILE *f = fopen(cfg.c_str(), "rb");
    if (!f)
        return RLEngineUnknown;
    size_t n = fread(head, 1, sizeof(head), f);
    fclose(f);
    if (n >= 4 && head[0] == 'C' && head[1] == 'F' && head[2] == 'G')
        return RLEngineV5U;
    // v3/v4 GameConfig: <len><game name> then v3 has the string "Data" (len 4) where v4 has its description
    if (n > 1) {
        size_t p = 1 + head[0];
        if (p + 5 <= n && head[p] == 4 && memcmp(&head[p + 1], "Data", 4) == 0)
            return RLEngineV3;
    }
    return RLEngineV4;
}

RLDataInfo RL_DetectData(const std::string &gameDir)
{
    RLDataInfo info;
    std::string bin = iOS_FindNoCase(gameDir, "Data.bin");
    std::string pack = iOS_FindNoCase(gameDir, "Data.rsdk");
    if (pack.empty()) {
        std::vector<std::string> packs;
        for (const std::string &name : ListDir(gameDir))
            if (EndsWithNoCase(name, ".rsdk"))
                packs.push_back(name);
        if (packs.size() == 1)
            pack = packs[0];
    }
    if (!pack.empty()) {
        info.file   = pack;
        info.engine = RL_DetectFile(gameDir + "/" + pack, &info.notMania);
        info.note   = info.engine == RLEngineV3 ? "RSDKv3 data pack" : info.engine == RLEngineV4 ? "RSDKv4 data pack" : "RSDKv5 data pack";
    }
    else if (!bin.empty()) {
        info.file   = bin;
        info.engine = RLEngineV2;
        info.note   = "RSDKv2 Data.bin";
    }
    else {
        std::string folder = iOS_FindNoCase(gameDir, "Data");
        if (!folder.empty() && IsDir(gameDir + "/" + folder)) {
            info.file   = folder;
            info.folder = true;
            info.engine = DetectDataFolder(gameDir + "/" + folder);
            info.note   = "Data folder";
        }
    }
    std::string l = Lower(gameDir.substr(gameDir.find_last_of('/') + 1) + " " + info.file);
    info.originsGuess = l.find("origins") != std::string::npos;
    return info;
}

// ---------------------------------------------------------------------------------------------

static void WriteHelpFile(const std::string &docs)
{
    FILE *f = fopen((docs + "/HOW TO USE.txt").c_str(), "w");
    if (!f)
        return;
    fprintf(f, "All RSDK for iOS - every Retro Engine decompilation in one app (port %s)\n", RSDK_IOS_PORT_VERSION);
    fprintf(f, "Files app > On My iPhone > All RSDK\n\n");
    fprintf(f, "ENGINES IN THIS BUILD\n");
    for (int e = RLEngineV2; e < RLEngineCount; ++e)
        fprintf(f, "  %-12s %s%s\n", RL_EngineKey((RLEngine)e), RL_EngineTitle((RLEngine)e), RL_EngineIncluded((RLEngine)e) ? "" : "  (NOT in this build)");
    fprintf(f, "\nNO GAME DATA COMES WITH THE APP. Use the data files of games you own (or free fan games).\n\n");
    fprintf(f, "ADDING A GAME\n");
    fprintf(f, "  Tap + in the library > Import Data File and pick the game's data file in Files:\n");
    fprintf(f, "    Data.bin   -> RSDKv2 (Sonic Nexus 2008 demo)\n");
    fprintf(f, "    Data.rsdk  -> RSDKv3 (Sonic CD), RSDKv4 (Sonic 1/2, fan games) or RSDKv5 (Sonic Mania): detected by itself\n");
    fprintf(f, "  The app makes Games/<name>/ and copies the file in as Data.rsdk / Data.bin.\n");
    fprintf(f, "  Or make the folder yourself: Games/<Game Name>/Data.rsdk (a loose Data folder works too).\n\n");
    fprintf(f, "CHOOSING THE ENGINE\n");
    fprintf(f, "  The engine is picked from the data file (badge on each game). Change it in ... > Engine, e.g.\n");
    fprintf(f, "  RSDKv4 vs RSDKv4+ (fan games made for v4+) or RSDKv5 vs RSDKv5U.\n\n");
    fprintf(f, "SONIC ORIGINS DATA\n");
    fprintf(f, "  Sonic 1 and Sonic 2 from Sonic Origins: RSDKv4 / RSDKv4+ (the engine detects Origins data itself).\n");
    fprintf(f, "  Sonic CD from Sonic Origins: RSDKv3 with ... > Origins Data = Origins (sets GameType=1). Named '...Origins...'\n");
    fprintf(f, "  files are guessed automatically. Rename the pack to Data.rsdk or import it with +.\n");
    fprintf(f, "  Sonic 3 & Knuckles from Sonic Origins does NOT work: its game code has not been decompiled, and the\n");
    fprintf(f, "  RSDKv5 engines here only contain Sonic Mania's game code. The library warns if it finds such data.\n");
    fprintf(f, "  Origins Plus / Mania Plus DLC content stays disabled, as in every public decomp build.\n\n");
    fprintf(f, "EACH GAME FOLDER (Games/<name>/)\n");
    fprintf(f, "  Data.rsdk or Data.bin, mods/, saves/, settings.ini, log.txt, game.json, icon.png, banner.png, logo.png\n\n");
    fprintf(f, "MODS\n");
    fprintf(f, "  ... > Mods: switch mods on/off, drag to reorder (top wins), Add Mod Folder from Files.\n");
    fprintf(f, "  A mod is a folder with mod.ini next to its Data folder: Games/<game>/mods/<Mod>/mod.ini + Data/...\n");
    fprintf(f, "  Text-script mods (TxtScripts=true) also need the decompiled Scripts folder in the game folder\n");
    fprintf(f, "  (Scripts/Global/... from RSDKModding/RSDKv3- or RSDKv4-Script-Decompilation).\n");
    fprintf(f, "  Every start writes mods/modlog.txt. Data mods work in every engine.\n");
    fprintf(f, "  Sonic Mania code mods (mod.ini LogicFile=...): Windows .dll / Linux .so files can't run on iOS. An iOS arm64\n");
    fprintf(f, "  build of the mod (<name>.dylib or <name>.framework) is looked for in the mod's folder and inside the app\n");
    fprintf(f, "  (Frameworks). iOS only runs signed code: inject the .dylib with your signer (e.g. ESign) so it is signed with\n");
    fprintf(f, "  the app; an unsigned file in Files is refused. log.txt says what happened (e.g. Mania Touch Controls).\n");
    fprintf(f, "  RSDKv2 (Sonic Nexus) has simple built-in controls: d-pad left, jump right, START top right.\n\n");
    fprintf(f, "PAUSE MENU\n");
    fprintf(f, "  Every game has a small pause button at the top centre of the screen: Resume, Restart Game, Back to Library.\n");
    fprintf(f, "  Restart and Back to Library close All RSDK (iOS can't swap engines while one runs); open it again from the\n");
    fprintf(f, "  Home Screen. After Restart Game the same game starts right away. Unsaved progress is lost.\n\n");
    fprintf(f, "DELETING A GAME\n");
    fprintf(f, "  Long-press a game (or ... > Delete Game) and confirm. Deletes the whole Games/<name> folder: data, saves,\n");
    fprintf(f, "  mods, settings and art. It can't be undone.\n\n");
    fprintf(f, "LAUNCHER MUSIC\n");
    fprintf(f, "  Music button in the library: Choose Music, on/off, volume, Remove. Or put one audio file in Launcher/\n");
    fprintf(f, "  (.ogg, .mp3, .m4a, .wav). Nothing is bundled. It stops when a game starts.\n\n");
    fprintf(f, "SWITCHING GAMES\n");
    fprintf(f, "  Pause button (top centre) > Back to Library, then open the app again. Closing it from the app switcher\n");
    fprintf(f, "  works too; the library shows at every start.\n\n");
    fprintf(f, "Send log.txt (and mods/modlog.txt) from the game's folder if something goes wrong.\n");
    fclose(f);
}

static void RotateLog(const std::string &root)
{
    std::string log = root + "/log.txt", prev = root + "/log-previous.txt";
    if (FileExists(log)) {
        remove(prev.c_str());
        rename(log.c_str(), prev.c_str());
    }
}

// Each engine opens Data.rsdk (v3-v5) or Data.bin (v2) by that exact name: fix the case / rename a lone pack.
static void FixDataFile(const std::string &root, RLEngine engine)
{
    RLDataInfo info = RL_DetectData(root);
    if (info.folder || info.file.empty()) {
        AllRSDK_Log("[launcher] data: %s", info.file.empty() ? "NONE FOUND" : "Data folder");
        return;
    }
    std::string want = engine == RLEngineV2 ? "Data.bin" : "Data.rsdk";
    bool isBin       = EndsWithNoCase(info.file, ".bin");
    if ((engine == RLEngineV2) != isBin) {
        AllRSDK_Log("[launcher] WARNING: %s is %s data but this game is set to %s", info.file.c_str(), isBin ? "RSDKv2" : "RSDKv3-v5",
                    RL_EngineKey(engine));
        return;
    }
    if (info.file != want) {
        rename((root + "/" + info.file).c_str(), (root + "/" + want).c_str());
        AllRSDK_Log("[launcher] renamed %s to %s", info.file.c_str(), want.c_str());
    }
    AllRSDK_Log("[launcher] %s: %lld bytes (%s)", want.c_str(), FileSize(root + "/" + want), info.note.c_str());
}

static void KeepAwake()
{
    @autoreleasepool {
        [UIApplication sharedApplication].idleTimerDisabled = YES;
    }
}

// ---------------------------------------------------------------------------------------------
// Restart Game (pause menu): the game is written to Documents/Launcher/relaunch.txt before the app closes; the next start
// reads it once (and deletes it straight away, so a game that crashes on boot can't lock the app out of the library).
// ---------------------------------------------------------------------------------------------
static IOSGameChoice g_current;

void AllRSDK_SetCurrentChoice(const IOSGameChoice &choice) { g_current = choice; }

static std::string RelaunchPath(const std::string &docs) { return docs + "/Launcher/relaunch.txt"; }

bool iOS_WriteRelaunchChoice(const std::string &docs)
{
    if (g_current.root.empty())
        return false;
    FILE *f = fopen(RelaunchPath(docs).c_str(), "w");
    if (!f)
        return false;
    fprintf(f, "%s\n%s\n%s\n%s\n%d\n%d\n", g_current.root.c_str(), g_current.saves.c_str(), g_current.name.c_str(),
            RL_EngineKey(g_current.engine), g_current.origins, g_current.legacyRoot ? 1 : 0);
    fclose(f);
    return true;
}

void iOS_ClearRelaunchChoice(const std::string &docs) { remove(RelaunchPath(docs).c_str()); }

bool iOS_TakeRelaunchChoice(const std::string &docs, IOSGameChoice *choice)
{
    std::string path = RelaunchPath(docs);
    FILE *f          = fopen(path.c_str(), "r");
    if (!f)
        return false;
    std::vector<std::string> lines;
    char buf[2048];
    while (fgets(buf, sizeof(buf), f)) {
        std::string l = buf;
        while (!l.empty() && (l.back() == '\n' || l.back() == '\r'))
            l.pop_back();
        lines.push_back(l);
    }
    fclose(f);
    remove(path.c_str());
    if (lines.size() < 6 || !IsDir(lines[0]))
        return false;
    RLEngine e = RL_EngineFromKey(lines[3]);
    if (e == RLEngineUnknown || !RL_EngineIncluded(e))
        return false;
    choice->root       = lines[0];
    choice->saves      = lines[1].empty() ? lines[0] : lines[1];
    choice->name       = lines[2];
    choice->engine     = e;
    choice->origins    = atoi(lines[4].c_str());
    choice->legacyRoot = atoi(lines[5].c_str()) != 0;
    return true;
}

// SDL2main's UIKit app delegate calls this (SDL_main) on the main thread.
int main(int argc, char *argv[])
{
    @autoreleasepool {
        NSArray *urls = [[NSFileManager defaultManager] URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask];
        g_docs        = urls.count ? [(NSURL *)urls[0] fileSystemRepresentation] : NSTemporaryDirectory().fileSystemRepresentation;
    }
    MakeDir(g_docs);
    MakeDir(g_docs + "/Games");
    MakeDir(g_docs + "/Launcher");
    WriteHelpFile(g_docs);

    IOSGameChoice choice;
    if (!iOS_TakeRelaunchChoice(g_docs, &choice) && !iOS_RunGameLibrary(g_docs, &choice))
        return 0;
    AllRSDK_SetCurrentChoice(choice);

    g_root    = choice.root;
    g_saves   = choice.saves;
    g_name    = choice.name;
    g_origins = choice.origins;
    MakeDir(g_root);
    MakeDir(g_saves);
    MakeDir(g_root + "/mods");
    chdir(g_root.c_str());
    RotateLog(g_root);

    {
        struct utsname sys;
        uname(&sys);
        NSString *osVersion = [[UIDevice currentDevice] systemVersion];
        AllRSDK_Log("==== All RSDK iOS %s | %s | iOS %s ====", RSDK_IOS_PORT_VERSION, sys.machine, osVersion.UTF8String);
        AllRSDK_Log("[launcher] game: %s | engine: %s | Origins setting: %s", g_name.c_str(), RL_EngineKey(choice.engine),
                    g_origins < 0 ? "auto" : (g_origins ? "Origins" : "original release"));
        AllRSDK_Log("[launcher] folder: %s", g_root.c_str());
        AllRSDK_Log("[launcher] saves: %s", g_saves.c_str());
    }

    FixDataFile(g_root, choice.engine);

    // keep new mod folders listed (in this engine's modconfig.ini format) so the engine and the library agree
    std::string modsDir = g_root + "/mods";
    std::vector<IOSMod> mods = iOS_ScanMods(modsDir);
    if (!mods.empty())
        iOS_SaveModConfig(modsDir, mods, choice.engine);
    for (auto &m : mods)
        if (m.active)
            AllRSDK_Log("[launcher] active mod: %s (%s)%s", m.name.c_str(), m.folder.c_str(), m.txtScripts ? " [TxtScripts]" : "");
    if (choice.engine != RLEngineV3) { // RSDKv3 writes its own detailed modlog.txt
        FILE *ml = fopen((modsDir + "/modlog.txt").c_str(), "w");
        if (ml) {
            fprintf(ml, "%s mod loader log (rewritten every start)\n", RL_EngineKey(choice.engine));
            int on = 0;
            for (auto &m : mods) {
                fprintf(ml, "[%s] %s | \"%s\"%s\n", m.active ? "ON " : "off", m.folder.c_str(), m.name.c_str(), m.txtScripts ? " | TxtScripts" : "");
                on += m.active;
            }
            fprintf(ml, "SUMMARY: %d of %d mods on\n", on, (int)mods.size());
            fclose(ml);
        }
    }

    KeepAwake();
    AllRSDK_Log("[launcher] starting %s", RL_EngineKey(choice.engine));

    switch (choice.engine) {
#if ALLRSDK_HAS_RSDKv2
        case RLEngineV2: return AllRSDK_Engine_RSDKv2(argc, argv);
#endif
#if ALLRSDK_HAS_RSDKv3
        case RLEngineV3: return AllRSDK_Engine_RSDKv3(argc, argv);
#endif
#if ALLRSDK_HAS_RSDKv4
        case RLEngineV4: return AllRSDK_Engine_RSDKv4(argc, argv);
#endif
#if ALLRSDK_HAS_RSDKv4Plus
        case RLEngineV4Plus: return AllRSDK_Engine_RSDKv4Plus(argc, argv);
#endif
#if ALLRSDK_HAS_RSDKv5
        case RLEngineV5: return AllRSDK_Engine_RSDKv5(argc, argv);
#endif
#if ALLRSDK_HAS_RSDKv5U
        case RLEngineV5U: return AllRSDK_Engine_RSDKv5U(argc, argv);
#endif
        default: break;
    }
    AllRSDK_Log("[launcher] engine %s is not part of this build", RL_EngineKey(choice.engine));
    return 0;
}
