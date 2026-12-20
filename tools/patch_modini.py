# Mod loader robustness (same as RSDKv3-iOSmodda ios-v1.3.0): resolve path never throws on a missing folder,
# case-insensitive mod.ini / modconfig.ini lookup (fcaseopen can't fix case for absolute sandbox paths).
import sys, re
p = sys.argv[1]; s = open(p).read()
name = 'resolvePath' if 'fs::path resolvePath(fs::path given)' in s else 'ResolvePath'
m = re.search(r'fs::path %s\(fs::path given\)\s*\{' % name, s)
i = s.index('{', m.start()); d = 0
for j in range(i, len(s)):
    if s[j] == '{': d += 1
    elif s[j] == '}':
        d -= 1
        if d == 0: end = j + 1; break
new = '''fs::path %s(fs::path given)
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
}''' % name
s = s[:m.start()] + new + s[end:]
s = s.replace('std::string mod_config = modPath.string() + "/modconfig.ini";',
              'std::string mod_config = %s(modPath.string() + "/modconfig.ini").string();' % name)
s = s.replace('const std::string mod_inifile = modDir + "/mod.ini";',
              'const std::string mod_inifile = %s(modDir + "/mod.ini").string();' % name)
s = s.replace('fOpen((modDir + "/mod.ini").c_str(), "r")', 'fOpen(%s(modDir + "/mod.ini").string().c_str(), "r")' % name)
s = s.replace('IniParser modSettings((modDir + "/mod.ini").c_str(), false)', 'IniParser modSettings(%s(modDir + "/mod.ini").string().c_str(), false)' % name)
s = s.replace('catch (fs::filesystem_error fe)', 'catch (fs::filesystem_error &fe)')
if '#include <algorithm>' not in s: s = '#include <algorithm>\n' + s
open(p, 'w').write(s); print(p, name)
