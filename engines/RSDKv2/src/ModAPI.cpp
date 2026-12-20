#include <cstdarg>
#include "RetroEngine.hpp"

#if RETRO_USE_MOD_LOADER
std::vector<ModInfo> modList;
int activeMod = -1;
char modsPath[0x100];

#include <filesystem>
#include <algorithm>

#if RETRO_PLATFORM == RETRO_ANDROID
namespace fs = std::__fs::filesystem;
#else
namespace fs = std::filesystem;
#endif

fs::path ResolvePath(fs::path given)
{
    // All-RSDK iOS: never throws (a folder listed in modconfig.ini may have been deleted), any-case match
    if (given.is_relative())
        given = fs::current_path() / given;
    std::error_code ec;
    if (!fs::is_directory(given.parent_path(), ec))
        return given;
    std::string gstr = given.filename().string();
    std::transform(gstr.begin(), gstr.end(), gstr.begin(), [](unsigned char c) { return (char)std::tolower(c); });
    for (auto it = fs::directory_iterator(given.parent_path(), ec); !ec && it != fs::directory_iterator(); it.increment(ec)) {
        std::string pstr = it->path().filename().string();
        std::transform(pstr.begin(), pstr.end(), pstr.begin(), [](unsigned char c) { return (char)std::tolower(c); });
        if (pstr == gstr)
            return it->path();
    }
    return given; // might work might not!
}

void InitMods() {
    modList.clear();

    char modBuf[0x100];
    sprintf(modBuf, "%smods", modsPath);
    fs::path modPath = ResolvePath(modBuf);

    if (fs::exists(modPath) && fs::is_directory(modPath)) {
        std::string mod_config = ResolvePath(modPath.string() + "/modconfig.ini").string();
        FileIO *configFile     = fOpen(mod_config.c_str(), "r");
        if (configFile) {
            fClose(configFile);
            IniParser modConfig(mod_config.c_str(), false);

            for (int m = 0; m < modConfig.items.size(); ++m) {
                bool active = false;
                ModInfo info;
                modConfig.GetBool("mods", modConfig.items[m].key, &active);
                if (LoadMod(&info, modPath.string(), modConfig.items[m].key, active))
                    modList.push_back(info);
            }
        }

        try {
            auto rdi = fs::directory_iterator(modPath);
            for (auto de : rdi) {
                if (de.is_directory()) {
                    fs::path modDirPath = de.path();

                    ModInfo info;

                    std::string modDir            = modDirPath.string().c_str();
                    const std::string mod_inifile = ResolvePath(modDir + "/mod.ini").string();
                    std::string folder            = modDirPath.filename().string();

                    bool flag = true;
                    for (int m = 0; m < modList.size(); ++m) {
                        if (modList[m].folder == folder) {
                            flag = false;
                            break;
                        }
                    }

                    if (flag) {
                        if (LoadMod(&info, modPath.string(), modDirPath.filename().string(), false))
                            modList.push_back(info);
                    }
                }
            }
        } catch (fs::filesystem_error &fe) {
            PrintLog("Mods Folder Scanning Error: ");
            PrintLog(fe.what());
        }
    }
}

bool LoadMod(ModInfo *info, std::string modsPath, std::string folder, bool active) {
    if (!info)
        return false;

    info->fileMap.clear();
    info->name    = "";
    info->desc    = "";
    info->author  = "";
    info->version = "";
    info->folder  = "";
    info->active  = false;

    const std::string modDir = modsPath + "/" + folder;

    FileIO *f = fOpen(ResolvePath(modDir + "/mod.ini").string().c_str(), "r");
    if (f) {
        fClose(f);
        IniParser modSettings(ResolvePath(modDir + "/mod.ini").string().c_str(), false);

        info->name    = "Unnamed Mod";
        info->desc    = "";
        info->author  = "Unknown Author";
        info->version = "1.0.0";
        info->folder  = folder;

        char infoBuf[0x100];
        // Name
        StrCopy(infoBuf, "");
        modSettings.GetString("", "Name", infoBuf);
        if (!StrComp(infoBuf, ""))
            info->name = infoBuf;
        // Desc
        StrCopy(infoBuf, "");
        modSettings.GetString("", "Description", infoBuf);
        if (!StrComp(infoBuf, ""))
            info->desc = infoBuf;
        // Author
        StrCopy(infoBuf, "");
        modSettings.GetString("", "Author", infoBuf);
        if (!StrComp(infoBuf, ""))
            info->author = infoBuf;
        // Version
        StrCopy(infoBuf, "");
        modSettings.GetString("", "Version", infoBuf);
        if (!StrComp(infoBuf, ""))
            info->version = infoBuf;

        info->active = active;

        ScanModFolder(info);

        return true;
    }
    return false;
}

// iOS-safe mod file scan (All-RSDK iOS port): keys are "<folder>/<path inside it>" in lowercase, built from the path
// relative to the mod folder, never by searching the absolute path for a "Data/" token.
static std::string AllRSDK_ModFileValue(const fs::path &p)
{
    std::string full = p.generic_string();
    std::string root = modsPath;
    while (root.size() > 1 && root.back() == '/') root.pop_back();
    if (!root.empty() && full.size() > root.size() + 1 && full.compare(0, root.size(), root) == 0 && full[root.size()] == '/')
        return full.substr(root.size() + 1);
    return full;
}

// mods/modlog.txt (the app empties it before every start): what each mod folder provides
static void AllRSDK_ModLog(const char *fmt, ...)
{
    char path[0x500];
    snprintf(path, sizeof(path), "%smods/modlog.txt", modsPath);
    FILE *f = fopen(path, "a");
    if (!f)
        return;
    va_list args;
    va_start(args, fmt);
    vfprintf(f, fmt, args);
    va_end(args);
    fputc('\n', f);
    fclose(f);
}

static int AllRSDK_AddModFiles(ModInfo *info, const fs::path &folderPath, const std::string &keyPrefix)
{
    int count = 0;
    std::error_code ec;
    if (!fs::is_directory(folderPath, ec))
        return 0;
    try {
        for (auto &de : fs::recursive_directory_iterator(folderPath)) {
            if (!de.is_regular_file())
                continue;
            std::string fname = de.path().filename().string();
            if (!fname.empty() && fname[0] == '.')
                continue; // macOS zip junk (._file, .DS_Store)
            std::string rel = de.path().lexically_relative(folderPath).generic_string();
            if (rel.empty() || rel.rfind("..", 0) == 0)
                continue;
            std::string key = keyPrefix + rel;
            std::transform(key.begin(), key.end(), key.begin(), [](unsigned char c) { return (char)(c == '\\' ? '/' : std::tolower(c)); });
            if (info->fileMap.insert(std::pair<std::string, std::string>(key, AllRSDK_ModFileValue(de.path()))).second)
                ++count;
        }
    } catch (fs::filesystem_error &fe) {
        PrintLog("Mod Folder Scanning Error: ");
        PrintLog(fe.what());
        AllRSDK_ModLog("  ERROR scanning %s: %s", folderPath.string().c_str(), fe.what());
    }
    return count;
}

void ScanModFolder(ModInfo *info)
{
    if (!info)
        return;

    char modBuf[0x400];
    snprintf(modBuf, sizeof(modBuf), "%smods", modsPath);
    fs::path modPath         = ResolvePath(modBuf);
    const std::string modDir = modPath.string() + "/" + info->folder;
    int n = 0, total = 0;

    n = AllRSDK_AddModFiles(info, ResolvePath(modDir + "/Data"), "data/");
    if (n)
        AllRSDK_ModLog("[%s] Data/: %d files", info->folder.c_str(), n);
    total += n;
    n = AllRSDK_AddModFiles(info, ResolvePath(modDir + "/Scripts"), "scripts/");
    if (n)
        AllRSDK_ModLog("[%s] Scripts/: %d files", info->folder.c_str(), n);
    total += n;
    if (!total)
        AllRSDK_ModLog("[%s] WARNING: no files in Data/, Scripts/ or Bytecode/ - mod.ini must sit next to the Data folder", info->folder.c_str());
}

void SaveMods() {
    char modBuf[0x100];
    sprintf(modBuf, "%smods", modsPath);
    fs::path modPath = ResolvePath(modBuf);

    if (fs::exists(modPath) && fs::is_directory(modPath)) {
        std::string mod_config = ResolvePath(modPath.string() + "/modconfig.ini").string();
        IniParser modConfig;

        for (int m = 0; m < modList.size(); ++m) {
            ModInfo *info = &modList[m];

            modConfig.SetBool("mods", info->folder.c_str(), info->active);
        }

        modConfig.Write(mod_config.c_str(), false);
    }
}

void RefreshEngine() {
    // Reload entire engine
    Engine.LoadGameConfig("Data/Game/GameConfig.bin");
#if RETRO_USING_SDL2
    if (Engine.window) {
        char gameTitle[0x40];
        sprintf(gameTitle, "%s%s", Engine.GameWindowText, Engine.UseBinFile ? "" : " (Using Data Folder)");
        SDL_SetWindowTitle(Engine.window, gameTitle);
    }
#elif RETRO_USING_SDL1
    char gameTitle[0x40];
    sprintf(gameTitle, "%s%s", Engine.GameWindowText, Engine.UseBinFile ? "" : " (Using Data Folder)");
    SDL_WM_SetCaption(gameTitle, NULL);
#endif

    ReleaseGlobalSfx();
    LoadGlobalSfx();

    SaveMods();
}

#endif