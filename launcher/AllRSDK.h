#ifndef ALLRSDK_H
#define ALLRSDK_H

// The app side of the All-RSDK iOS launcher, called by every engine's iOS glue (engines/<engine>/ios/glue.mm).
// Engines are linked as pre-linked objects that export only AllRSDK_Engine_<name>; these plain C functions are the
// only way they talk to the app. They are valid once the game library has returned a game (before the engine starts).

#ifdef __cplusplus
extern "C" {
#endif

// Documents (no trailing slash). The Files app shows it as On My iPhone > All RSDK.
const char *AllRSDK_DocumentsPath(void);
// The chosen game's folder: Documents/Games/<folder> (no trailing slash). The app has chdir()ed into it.
const char *AllRSDK_GameRoot(void);
// That game's saves folder: <game>/saves (no trailing slash, created before the engine starts).
const char *AllRSDK_SavesPath(void);
// Name shown in the library.
const char *AllRSDK_GameName(void);
// The launcher's Origins setting for this game: -1 = auto (engine decides), 0 = original/standalone, 1 = Origins data.
int AllRSDK_OriginsMode(void);
// App/port version string.
const char *AllRSDK_PortVersion(void);
// Appends one line to <game>/log.txt (the launcher's own notes, before and around the engine's log).
void AllRSDK_Log(const char *fmt, ...);

// Called by every engine once per frame, between frames (launcher/PauseMenu.mm): keeps the pause button on screen and
// runs the pause menu, blocking while it is open.
void AllRSDK_FrameHook(void);

// Engine entry points (each one lives in its own pre-linked object, see tools/prelink.sh)
int AllRSDK_Engine_RSDKv2(int argc, char *argv[]);
int AllRSDK_Engine_RSDKv3(int argc, char *argv[]);
int AllRSDK_Engine_RSDKv4(int argc, char *argv[]);
int AllRSDK_Engine_RSDKv4Plus(int argc, char *argv[]);
int AllRSDK_Engine_RSDKv5(int argc, char *argv[]);
int AllRSDK_Engine_RSDKv5U(int argc, char *argv[]);

#ifdef __cplusplus
}
#endif

#endif
