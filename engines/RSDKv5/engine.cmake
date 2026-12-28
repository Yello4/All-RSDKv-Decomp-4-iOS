# RSDKv5 (revision 2) or RSDKv5U (revision 3) with the Sonic Mania decompilation's game code linked in statically.
# Included by engines/CMakeLists.txt. GAME_STATIC: the engine calls LinkGameLogicDLL() directly (no Game.dylib on iOS).
set(S ${ENG}/src)
set(M ${CMAKE_CURRENT_SOURCE_DIR}/RSDKv5/Mania)
set(D ${CMAKE_CURRENT_SOURCE_DIR}/RSDKv5/deps)
if(ALLRSDK_ENGINE STREQUAL "RSDKv5U")
    set(V5_REV 3)
else()
    set(V5_REV 2)
endif()
set(ENG ${CMAKE_CURRENT_SOURCE_DIR}/RSDKv5)
set(S ${ENG}/src)

set(ENGINE_SOURCES
    ${S}/main.cpp
    ${S}/RSDK/Core/RetroEngine.cpp
    ${S}/RSDK/Core/Math.cpp
    ${S}/RSDK/Core/Reader.cpp
    ${S}/RSDK/Core/Link.cpp
    ${S}/RSDK/Core/ModAPI.cpp
    ${S}/RSDK/Dev/Debug.cpp
    ${S}/RSDK/Storage/Storage.cpp
    ${S}/RSDK/Storage/Text.cpp
    ${S}/RSDK/Graphics/Drawing.cpp
    ${S}/RSDK/Graphics/Scene3D.cpp
    ${S}/RSDK/Graphics/Animation.cpp
    ${S}/RSDK/Graphics/Sprite.cpp
    ${S}/RSDK/Graphics/Palette.cpp
    ${S}/RSDK/Graphics/Video.cpp
    ${S}/RSDK/Audio/Audio.cpp
    ${S}/RSDK/Input/Input.cpp
    ${S}/RSDK/Scene/Scene.cpp
    ${S}/RSDK/Scene/Collision.cpp
    ${S}/RSDK/Scene/Object.cpp
    ${S}/RSDK/Scene/Objects/DefaultObject.cpp
    ${S}/RSDK/Scene/Objects/DevOutput.cpp
    ${S}/RSDK/User/Core/UserAchievements.cpp
    ${S}/RSDK/User/Core/UserCore.cpp
    ${S}/RSDK/User/Core/UserLeaderboards.cpp
    ${S}/RSDK/User/Core/UserPresence.cpp
    ${S}/RSDK/User/Core/UserStats.cpp
    ${S}/RSDK/User/Core/UserStorage.cpp
    ${DEPS}/tinyxml2/tinyxml2.cpp
    ${D}/iniparser/iniparser.cpp
    ${D}/iniparser/dictionary.cpp
    ${D}/miniz/miniz.c
    ${ENG}/ios/glue.mm
)
set(ENGINE_MAIN ${S}/main.cpp)
set(ENGINE_INCLUDES ${S} ${D} ${DEPS}/tinyxml2 ${D}/iniparser ${ENG}/ios ${M})
set(ENGINE_DEFS
    RETRO_REVISION=${V5_REV}
    RSDK_USE_SDL2=1
    RETRO_USE_MOD_LOADER=1
    RETRO_MOD_LOADER_VER=2
    RETRO_STANDALONE=0
    RETRO_DISABLE_LOG=0
    MANIA_MOBILE_TOUCH=1 # context-aware touch controls (mania-decomp-ios-touch): engine side
    RETRO_DEV_EXTRA="iOS SDL2 - 1.1.1")

# Sonic Mania game logic (C), compiled as its own object library with its own defines and merged into the same object
set(ENGINE_EXTRA_SOURCES $<TARGET_OBJECTS:mania>)
function(allrsdk_engine_extra)
    add_library(mania OBJECT ${M}/Game.c ${M}/Objects/All.c)
    target_include_directories(mania PRIVATE ${M} ${M}/Objects)
    target_compile_definitions(mania PRIVATE
        RETRO_REVISION=${V5_REV}
        RETRO_USE_MOD_LOADER=1
        RETRO_MOD_LOADER_VER=2
        GAME_INCLUDE_EDITOR=0
        MANIA_PREPLUS=0
        MANIA_FIRST_RELEASE=0
        GAME_VERSION=6
        MANIA_MOBILE_TOUCH=1) # touch-control hints (MobileTouchHints.h)
    target_compile_options(mania PRIVATE -w -fno-common)
    add_dependencies(engine mania)
endfunction()
