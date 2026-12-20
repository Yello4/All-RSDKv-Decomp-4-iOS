# Rewrites ScanModFolder() of an RSDK v2/v4 ModAPI.cpp so mod files are matched by their path relative to the mod's
# own folder (Data/, Scripts/, Bytecode/ ...). Upstream searched the absolute path for a "Data/" token, which on iOS
# matches /var/mobile/Containers/Data/Application/... (first token) and overflows 0x100 buffers with sandbox paths.
# Values are stored relative to the game folder (the app chdir()s into it), so they fit the engine's path buffers.
import re, sys
path = sys.argv[1]
src = open(path).read()
m = re.search(r'\nvoid ScanModFolder\(ModInfo \*info\)\s*\{', src)
assert m, 'ScanModFolder not found'
start = m.start() + 1
i = src.index('{', m.start()); depth = 0
for j in range(i, len(src)):
    if src[j] == '{': depth += 1
    elif src[j] == '}':
        depth -= 1
        if depth == 0: end = j + 1; break
body = src[start:end]
folders = re.findall(r'modDir \+ "/(\w+)"', body)
resolve = 'resolvePath' if 'resolvePath(' in body else 'ResolvePath'
clear = 'info->fileMap.clear();' in body
assert folders, 'no folders'
new = '''// iOS-safe mod file scan (All-RSDK iOS port): keys are "<folder>/<path inside it>" in lowercase, built from the path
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

static void AllRSDK_AddModFiles(ModInfo *info, const fs::path &folderPath, const std::string &keyPrefix)
{
    std::error_code ec;
    if (!fs::is_directory(folderPath, ec))
        return;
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
            std::transform(key.begin(), key.end(), key.begin(), [](unsigned char c) { return (char)(c == '\\\\' ? '/' : std::tolower(c)); });
            info->fileMap.insert(std::pair<std::string, std::string>(key, AllRSDK_ModFileValue(de.path())));
        }
    } catch (fs::filesystem_error &fe) {
        PrintLog("Mod Folder Scanning Error: ");
        PrintLog(fe.what());
    }
}

void ScanModFolder(ModInfo *info)
{
    if (!info)
        return;

    char modBuf[0x400];
    snprintf(modBuf, sizeof(modBuf), "%smods", modsPath);
    fs::path modPath         = RESOLVE(modBuf);
    const std::string modDir = modPath.string() + "/" + info->folder;
CLEAR
FOLDERS}'''.replace('RESOLVE', resolve).replace('CLEAR', '    info->fileMap.clear();\n' if clear else '')
fl = ''.join('    AllRSDK_AddModFiles(info, %s(modDir + "/%s"), "%s/");\n' % (resolve, f, f.lower()) for f in folders)
new = new.replace('FOLDERS', fl)
src = src[:start] + new + src[end:]
if '#include <algorithm>' not in src:
    src = '#include <algorithm>\n' + src
open(path, 'w').write(src)
print(path, 'folders:', folders, 'resolve:', resolve)
