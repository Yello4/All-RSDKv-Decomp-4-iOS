#ifndef COCOA_HELPERS_H
#define COCOA_HELPERS_H
// RSDKv4 inside the All-RSDK iOS app (see glue.mm). Paths come from the shared game library (launcher/AllRSDK.h).
#if RETRO_USING_OPENGL
#include <OpenGLES/ES1/gl.h>
#endif
bool iOS_PrepareLaunch(void);
const char *iOS_GetGamePath(void);  // Documents/Games/<game>
const char *getDocumentsPath(void); // where saves go: Documents/Games/<game>/saves
#if RETRO_USING_OPENGL
void iOS_CaptureDefaultFramebuffer(void);
GLuint iOS_DefaultFramebuffer(void);
#endif
#endif
