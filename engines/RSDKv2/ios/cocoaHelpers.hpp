#ifndef COCOA_HELPERS_H
#define COCOA_HELPERS_H
// RSDKv2 inside the All-RSDK iOS app (first iOS port of RSDKv2; see glue.mm).
// The app has chdir()ed into the game's folder, so the engine's relative paths (Data.bin, settings.ini, mods/) land there.
const char *getResourcesPath(void); // the game's folder
const char *getDocumentsPath(void); // the game's folder (settings.ini)
#include "TouchControls.hpp"
#endif
