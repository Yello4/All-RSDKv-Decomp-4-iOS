// RSDKv4 (Sonic 1/2 2013) glue for the All-RSDK iOS app; private to the RSDKv4 pre-linked object.
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#include "SDL.h"
#if RETRO_USING_OPENGL
#include <OpenGLES/ES1/gl.h>
#include <OpenGLES/ES1/glext.h>
#endif
#include "cocoaHelpers.hpp"
#include "AllRSDK.h"

int AllRSDK_RSDKv4_main(int argc, char *argv[]);

const char *iOS_GetGamePath(void) { return AllRSDK_GameRoot(); }
const char *getDocumentsPath(void) { return AllRSDK_SavesPath(); }

#if RETRO_USING_OPENGL
static GLuint g_defaultFramebuffer = 0;
void iOS_CaptureDefaultFramebuffer(void)
{
    GLint fb = 0;
    glGetIntegerv(GL_FRAMEBUFFER_BINDING_OES, &fb);
    g_defaultFramebuffer = (GLuint)fb;
}
GLuint iOS_DefaultFramebuffer(void) { return g_defaultFramebuffer; }
#endif

bool iOS_PrepareLaunch(void)
{
    SDL_SetHint(SDL_HINT_ORIENTATIONS, "LandscapeLeft LandscapeRight");
    SDL_SetHint(SDL_HINT_TOUCH_MOUSE_EVENTS, "0");
    SDL_SetHint(SDL_HINT_IOS_HIDE_HOME_INDICATOR, "2");
    SDL_SetHint(SDL_HINT_VIDEO_ALLOW_SCREENSAVER, "0");
    AllRSDK_Log("[RSDKv4] starting engine (Origins data is detected by the engine itself)");
    return true;
}

extern "C" int AllRSDK_Engine_RSDKv4(int argc, char *argv[]) { return AllRSDK_RSDKv4_main(argc, argv); }
