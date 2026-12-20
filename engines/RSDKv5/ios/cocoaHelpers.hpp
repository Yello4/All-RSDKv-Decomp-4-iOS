#ifndef COCOA_HELPERS_H
#define COCOA_HELPERS_H
// RSDKv5 / RSDKv5U inside the All-RSDK iOS app (see glue.mm). Based on the iOS layer of Yello4/rsdkv5u-ios.
const char *getResourcesPath(void); // the chosen game's folder (data pack, Settings.ini, saves, mods, log.txt)
bool iOS_PrepareLaunch(void);       // the shared library already picked the game
void iOS_KeepScreenAwake(void);
#endif
