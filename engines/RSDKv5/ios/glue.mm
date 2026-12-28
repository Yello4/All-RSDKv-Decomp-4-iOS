// RSDKv5 / RSDKv5U + Sonic Mania glue for the All-RSDK iOS app; private to that engine's pre-linked object.
// One file serves both: ALLRSDK_V5_ENTRY is AllRSDK_Engine_RSDKv5 or AllRSDK_Engine_RSDKv5U.
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#include "cocoaHelpers.hpp"
#include "AllRSDK.h"

int ALLRSDK_V5_MAIN(int argc, char *argv[]);

const char *getResourcesPath(void) { return AllRSDK_GameRoot(); }

bool iOS_PrepareLaunch(void)
{
    AllRSDK_Log("[RSDKv5] starting engine (revision %d, Sonic Mania game code linked in, code mods: iOS .dylib/.framework)", RETRO_REVISION);
    return true;
}

void iOS_KeepScreenAwake(void)
{
    dispatch_block_t keep = ^{ [UIApplication sharedApplication].idleTimerDisabled = YES; };
    if ([NSThread isMainThread])
        keep();
    else
        dispatch_async(dispatch_get_main_queue(), keep);
}

// From Infinite-fx/mania-decomp-ios-touch (patch 2): light haptics for the touch controls' action / pause buttons
static UISelectionFeedbackGenerator *hapticSelection = nil;
static UIImpactFeedbackGenerator *hapticLight        = nil;
static UIImpactFeedbackGenerator *hapticMedium       = nil;
void iosHapticTap(int strength)
{
    dispatch_block_t tap = ^{
        UISelectionFeedbackGenerator *selection = hapticSelection;
        if (!selection) {
            selection = hapticSelection = [[UISelectionFeedbackGenerator alloc] init];
            hapticLight  = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
            hapticMedium = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
        }
        switch (strength) {
            case 0: [selection selectionChanged]; break;
            case 1: [hapticLight impactOccurred]; break;
            default: [hapticMedium impactOccurred]; break;
        }
    };
    if ([NSThread isMainThread])
        tap();
    else
        dispatch_async(dispatch_get_main_queue(), tap);
}

// ---------------------------------------------------------------------------------------------
// Code mods (mod.ini LogicFile=<name>) on iOS. The engine's own search only tries lib<name>.so, which no iOS mod is.
// Tried in order, first match wins (each failure's dlerror goes to log.txt, which shows code-signing refusals):
//   1. the mod folder:  <mod>/<name>.dylib, <mod>/lib<name>.dylib, <mod>/<name>.framework/<name>, <mod>/<name>
//   2. the app bundle:  Frameworks/<name>.dylib, Frameworks/lib<name>.dylib, Frameworks/<name>.framework/<name>,
//                       <app>/<name>.dylib (where ESign & co. put an injected dylib / framework, signed with the app)
// iOS only maps code whose signature it trusts: an unsigned .dylib copied into Documents is refused by the kernel;
// one signed with the same certificate as the app (or injected into the IPA by the signing tool) can load.
// ---------------------------------------------------------------------------------------------
#include <dlfcn.h>
#include <string.h>
#include <unistd.h>
#include <string>
#include <sys/stat.h>

static bool V5_FileExists(const std::string &p)
{
    struct stat st;
    return stat(p.c_str(), &st) == 0 && S_ISREG(st.st_mode);
}

extern "C" void *AllRSDK_V5_OpenModLogic(const char *cpath)
{
    if (!cpath || !*cpath)
        return NULL;
    std::string path = cpath;
    if (path[0] != '/') { // relative to the game folder (the app chdir()s there)
        char cwd[1024];
        if (getcwd(cwd, sizeof(cwd)))
            path = std::string(cwd) + "/" + path;
    }
    std::string dir  = path.substr(0, path.find_last_of('/') + 1);
    std::string name = path.substr(path.find_last_of('/') + 1);
    for (const char *ext : { ".dylib", ".so", ".dll" }) { // LogicFile may name its extension
        size_t n = strlen(ext);
        if (name.size() > n && name.compare(name.size() - n, n, ext) == 0) {
            name = name.substr(0, name.size() - n);
            break;
        }
    }
    std::string bundle, frameworks;
    @autoreleasepool {
        bundle     = [NSBundle mainBundle].bundlePath.fileSystemRepresentation;
        frameworks = [NSBundle mainBundle].privateFrameworksPath.fileSystemRepresentation;
    }
    std::string candidates[] = {
        dir + name + ".dylib",
        dir + "lib" + name + ".dylib",
        dir + name + ".framework/" + name,
        dir + name,
        frameworks + "/" + name + ".dylib",
        frameworks + "/lib" + name + ".dylib",
        frameworks + "/" + name + ".framework/" + name,
        bundle + "/" + name + ".dylib",
        bundle + "/lib" + name + ".dylib",
    };
    bool any = false;
    for (const std::string &c : candidates) {
        if (!V5_FileExists(c))
            continue;
        any     = true;
        void *h = dlopen(c.c_str(), RTLD_LOCAL | RTLD_LAZY);
        if (h) {
            AllRSDK_Log("[RSDKv5] mod logic '%s' loaded from %s", name.c_str(), c.c_str());
            return h;
        }
        const char *err = dlerror();
        AllRSDK_Log("[RSDKv5] mod logic '%s': %s can't be loaded: %s", name.c_str(), c.c_str(), err ? err : "?");
    }
    if (!any)
        AllRSDK_Log("[RSDKv5] mod logic '%s': no iOS build found (looked for %s.dylib / lib%s.dylib / %s.framework in the mod "
                    "folder and in the app's Frameworks). Windows .dll / Linux .so files can't run on iOS.",
                    name.c_str(), name.c_str(), name.c_str(), name.c_str());
    return NULL;
}

extern "C" int ALLRSDK_V5_ENTRY(int argc, char *argv[]) { return ALLRSDK_V5_MAIN(argc, argv); }
