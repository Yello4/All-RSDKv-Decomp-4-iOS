#ifndef COCOA_HELPERS_H
#define COCOA_HELPERS_H
// RSDKv3 inside the All-RSDK iOS app: paths come from the shared game library (launcher/AllRSDK.h), see glue.mm.
const char *getDocumentsPath(void); // Documents
const char *getGameRootPath(void);  // Documents/Games/<game>
const char *getGameSavePath(void);  // Documents/Games/<game>/saves
bool iOS_PrepareLaunch(void);       // the library already ran; per-engine preparation only
#endif
