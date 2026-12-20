// RSDKv3 (Sonic CD) glue for the All-RSDK iOS app. Compiled into the RSDKv3 pre-linked object, so these
// functions are private to this engine. The shared game library has already picked the game and chdir()ed into it.
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#include "SDL.h"
#include <unistd.h>
#include <string>
#include "cocoaHelpers.hpp"
#include "AllRSDK.h"

int AllRSDK_RSDKv3_main(int argc, char *argv[]);

const char *getDocumentsPath(void) { return AllRSDK_DocumentsPath(); }
const char *getGameRootPath(void) { return AllRSDK_GameRoot(); }
const char *getGameSavePath(void) { return AllRSDK_SavesPath(); }

bool iOS_PrepareLaunch(void)
{
    SDL_SetHint(SDL_HINT_ORIENTATIONS, "LandscapeLeft LandscapeRight");
    SDL_SetHint(SDL_HINT_TOUCH_MOUSE_EVENTS, "0"); // the engine reads fingers directly
    SDL_SetHint(SDL_HINT_IOS_HIDE_HOME_INDICATOR, "2");
    SDL_SetHint(SDL_HINT_VIDEO_ALLOW_SCREENSAVER, "0");
    SDL_InitSubSystem(SDL_INIT_VIDEO | SDL_INIT_EVENTS);
    AllRSDK_Log("[RSDKv3] starting engine (Origins setting: %d)", AllRSDK_OriginsMode());
    return true;
}

extern "C" int AllRSDK_Engine_RSDKv3(int argc, char *argv[]) { return AllRSDK_RSDKv3_main(argc, argv); }
