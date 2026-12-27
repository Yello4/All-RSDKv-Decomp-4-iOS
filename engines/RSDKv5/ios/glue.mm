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
    AllRSDK_Log("[RSDKv5] starting engine (revision %d, Sonic Mania game code linked in, Mania Touch Controls built in)", RETRO_REVISION);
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

// ---------------------------------------------------------------------------------------------
// Mania Touch Controls (RSDKModding/RSDKv5-Example-Mods, by Ducky / Rubberduckycooly), compiled into this engine
// the way WamWooWam's iOS fork ships it, because iOS apps can't load a mod's .dylib from Documents. The mod's own
// objects are pre-linked on their own (engine.cmake) and export only these two symbols. The mod folder
// Games/<game>/mods/ManiaTouchControls (mod.ini + sprites) is written by the launcher; its mod.ini says
// LogicFile=ManiaTouchControls, which Link::Open() hands to AllRSDK_StaticModOpen() below.
// ---------------------------------------------------------------------------------------------
#if ALLRSDK_STATIC_MODS
#include <string.h>
extern "C" int MTC_LinkModLogic(void *info, const char *id);
extern "C" char MTC_modInfo;
static int g_staticModMTC = 0;

extern "C" void *AllRSDK_StaticModOpen(const char *path)
{
    if (!path)
        return NULL;
    const char *base = strrchr(path, '/');
    base             = base ? base + 1 : path;
    if (strstr(base, "ManiaTouchControls")) {
        AllRSDK_Log("[RSDKv5] mod logic '%s' -> built-in Mania Touch Controls", base);
        return &g_staticModMTC;
    }
    return NULL;
}

extern "C" int AllRSDK_StaticModIs(void *handle) { return handle && handle == (void *)&g_staticModMTC; }

extern "C" void *AllRSDK_StaticModSymbol(void *handle, const char *symbol)
{
    if (handle != (void *)&g_staticModMTC || !symbol)
        return NULL;
    if (!strcmp(symbol, "LinkModLogic"))
        return (void *)&MTC_LinkModLogic;
    if (!strcmp(symbol, "modInfo"))
        return (void *)&MTC_modInfo;
    return NULL; // no UnloadMod
}
#endif

extern "C" int ALLRSDK_V5_ENTRY(int argc, char *argv[]) { return ALLRSDK_V5_MAIN(argc, argv); }
