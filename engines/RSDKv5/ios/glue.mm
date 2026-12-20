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
    AllRSDK_Log("[RSDKv5] starting engine (revision %d, Sonic Mania game code linked in)", RETRO_REVISION);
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

extern "C" int ALLRSDK_V5_ENTRY(int argc, char *argv[]) { return ALLRSDK_V5_MAIN(argc, argv); }
