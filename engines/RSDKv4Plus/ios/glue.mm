// RSDKv4+ glue for the All-RSDK iOS app; private to the RSDKv4Plus pre-linked object.
// RSDKv4+'s own main.cpp keeps its iOS log/crash handling; only its game picker is replaced by the shared library.
#include <stdio.h>
#include <string.h>
#include "AllRSDK.h"

int AllRSDK_RSDKv4Plus_main(int argc, char *argv[]);

bool iOSRunGameLauncher(char *outFolder, size_t folderSize, char *outName, size_t nameSize)
{
    snprintf(outFolder, folderSize, "%s", AllRSDK_GameRoot());
    snprintf(outName, nameSize, "%s", AllRSDK_GameName());
    return true;
}

extern "C" int AllRSDK_Engine_RSDKv4Plus(int argc, char *argv[]) { return AllRSDK_RSDKv4Plus_main(argc, argv); }
