# Builds ONE Retro Engine decompilation as a single pre-linked object file for the all-in-one iOS app.
#
#   cmake -S engines -B build-engine-RSDKv3 -DALLRSDK_ENGINE=RSDKv3 -DCMAKE_SYSTEM_NAME=iOS ... (see tools/build-engine.sh)
#
# Every RSDK decompilation uses the same global names (Engine, LoadFile, objectEntityList, ...), so several engines can't be
# linked into one binary as they are. Each engine is compiled here on its own, then `ld -r` merges all of its objects
# into one relocatable object and keeps exactly ONE symbol global: its entry point AllRSDK_Engine_<name>(argc, argv).
# Every other symbol of that engine becomes local to its object, so engines never see each other's symbols.
# Shared libraries (SDL2, libogg, libvorbis, libtheora, the C/C++ runtime, UIKit) stay undefined in the object and are
# linked once into the app. The game library calls AllRSDK_* functions in the app (launcher/AllRSDK.h) for paths.

cmake_minimum_required(VERSION 3.16)
project(AllRSDKEngine C CXX OBJC OBJCXX)

set(ALLRSDK_ENGINE "" CACHE STRING "RSDKv2, RSDKv3, RSDKv4, RSDKv4Plus, RSDKv5 or RSDKv5U")
set(ALLRSDK_DEPS_DIR "" CACHE PATH "Folder with libogg/, libvorbis/, libtheora/ sources (headers are used)")
set(SDL2_INCLUDE_DIR "" CACHE PATH "SDL2 install include folder (contains SDL2/SDL.h)")
set(ALLRSDK_OUT_DIR "${CMAKE_BINARY_DIR}/out" CACHE PATH "Where the pre-linked object is written")
set(ALLRSDK_PORT_VERSION "dev" CACHE STRING "Port version string")

if(NOT ALLRSDK_ENGINE)
    message(FATAL_ERROR "Set ALLRSDK_ENGINE")
endif()

set(ROOT ${CMAKE_CURRENT_SOURCE_DIR}/..)
set(DEPS ${ROOT}/dependencies)
set(ENG ${CMAKE_CURRENT_SOURCE_DIR}/${ALLRSDK_ENGINE})

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

set(COMMON_INCLUDES
    ${SDL2_INCLUDE_DIR}
    ${SDL2_INCLUDE_DIR}/SDL2
    ${ALLRSDK_DEPS_DIR}/libogg/include
    ${ALLRSDK_DEPS_DIR}/libvorbis/include
    ${ALLRSDK_DEPS_DIR}/libtheora/include
    ${ROOT}/launcher # AllRSDK.h (the app side of the paths)
)

# Plus DLC content stays disabled in every build (Sonic Mania / RSDKv5 decompilation licence): RETRO_DISABLE_PLUS=ON is
# what the upstream CMake turns into RSDK_AUTOBUILD=1 (see COMMON_DEFS).
option(RETRO_DISABLE_PLUS "Disable Sonic Mania Plus DLC content (required for public builds)" ON)
if(NOT RETRO_DISABLE_PLUS)
    message(FATAL_ERROR "RETRO_DISABLE_PLUS must stay ON for public All-RSDK builds")
endif()

# -Dmain=... only for the engine's main.cpp; SDL must not rename main to SDL_main inside engines (the app owns SDL_main)
set(COMMON_DEFS
    SDL_MAIN_HANDLED=1
    RSDK_IOS_PORT_VERSION="${ALLRSDK_PORT_VERSION}"
    ALLRSDK_BUILD=1
    GLES_SILENCE_DEPRECATION=1
    RSDK_AUTOBUILD=1 # = Plus disabled (RETRO_DISABLE_PLUS=ON), required for public builds
)

set(ENGINE_SOURCES)
set(ENGINE_INCLUDES)
set(ENGINE_DEFS)
set(ENGINE_MAIN)

if(ALLRSDK_ENGINE STREQUAL "RSDKv3")
    set(S ${ENG}/src)
    set(ENGINE_SOURCES
        ${DEPS}/tinyxml2/tinyxml2.cpp
        ${CMAKE_CURRENT_SOURCE_DIR}/common/theoraplay/theoraplay.c
        ${S}/Animation.cpp ${S}/Audio.cpp ${S}/Collision.cpp ${S}/Debug.cpp ${S}/Drawing.cpp ${S}/Ini.cpp ${S}/Input.cpp
        ${S}/fcaseopen.c ${S}/main.cpp ${S}/Math.cpp ${S}/ModAPI.cpp ${S}/Object.cpp ${S}/Palette.cpp ${S}/Player.cpp
        ${S}/Reader.cpp ${S}/RetroEngine.cpp ${S}/Scene.cpp ${S}/Scene3D.cpp ${S}/Script.cpp ${S}/Sprite.cpp ${S}/String.cpp
        ${S}/Text.cpp ${S}/Userdata.cpp ${S}/Video.cpp
        ${ENG}/ios/glue.mm
    )
    set(ENGINE_MAIN ${S}/main.cpp)
    set(ENGINE_INCLUDES ${S} ${ENG}/ios ${CMAKE_CURRENT_SOURCE_DIR}/common/theoraplay ${DEPS}/tinyxml2)
    set(ENGINE_DEFS
        RETRO_USE_MOD_LOADER=1 RETRO_USING_OPENGL=0 RETRO_USE_SDL2=1 FORCE_CASE_INSENSITIVE=1 RETRO_USE_ORIGINAL_CODE=0
        RETRO_DEV_EXTRA="iOS - Clang" DECOMP_VERSION="1.3.3")

elseif(ALLRSDK_ENGINE STREQUAL "RSDKv4" OR ALLRSDK_ENGINE STREQUAL "RSDKv4Plus")
    set(S ${ENG}/src)
    set(ENGINE_SOURCES
        ${DEPS}/tinyxml2/tinyxml2.cpp
        ${S}/Animation.cpp ${S}/Audio.cpp ${S}/Collision.cpp ${S}/Debug.cpp ${S}/Drawing.cpp ${S}/Ini.cpp ${S}/Input.cpp
        ${S}/fcaseopen.c ${S}/main.cpp ${S}/Math.cpp ${S}/ModAPI.cpp ${S}/Networking.cpp ${S}/Object.cpp ${S}/Palette.cpp
        ${S}/Reader.cpp ${S}/Renderer.cpp ${S}/RetroEngine.cpp ${S}/Scene.cpp ${S}/Scene3D.cpp ${S}/Script.cpp ${S}/Sprite.cpp
        ${S}/String.cpp ${S}/Text.cpp ${S}/Userdata.cpp
        ${ENG}/ios/glue.mm
    )
    file(GLOB NATIVE_OBJECTS ${S}/NativeObjects/*.cpp)
    list(FILTER NATIVE_OBJECTS EXCLUDE REGEX "/All\\.cpp$") # All.cpp is a unity file of the others
    list(APPEND ENGINE_SOURCES ${NATIVE_OBJECTS})
    set(ENGINE_MAIN ${S}/main.cpp)
    set(ENGINE_INCLUDES ${S} ${S}/NativeObjects ${ENG}/ios ${DEPS}/stb-image ${DEPS}/tinyxml2 ${DEPS}/asio/asio/include)
    set(ENGINE_DEFS
        RSDK_REVISION=3 RETRO_USE_MOD_LOADER=1 RETRO_USE_NETWORKING=1 RETRO_USING_OPENGL=1 RETRO_USE_SDL2=1
        FORCE_CASE_INSENSITIVE=1 RETRO_USE_ORIGINAL_CODE=0 RETRO_DEV_EXTRA="iOS - Clang" DECOMP_VERSION="1.3.3")
    if(ALLRSDK_ENGINE STREQUAL "RSDKv4Plus")
        list(APPEND ENGINE_SOURCES
            ${CMAKE_CURRENT_SOURCE_DIR}/common/theoraplay/theoraplay.c
            ${S}/API.cpp ${S}/Video.cpp)
        list(APPEND ENGINE_INCLUDES ${CMAKE_CURRENT_SOURCE_DIR}/common/theoraplay)
        list(APPEND ENGINE_DEFS
            RETRO_USE_STEAMWORKS=0 RETRO_USE_DISCORD_SDK=0 RETRO_CHECKUPDATE=0 RETRO_ACCEPT_OLD_SYNTAX=1 RETRO_VANILLA_LIKE=0
            RETRO_ICON_NAME="" RETRO_OUTPUT_NAME="RSDKv4+")
    endif()

elseif(ALLRSDK_ENGINE STREQUAL "RSDKv2")
    set(S ${ENG}/src)
    file(GLOB V2_SOURCES ${S}/*.cpp ${S}/*.c)
    set(ENGINE_SOURCES ${V2_SOURCES} ${ENG}/ios/glue.cpp)
    set(ENGINE_MAIN ${S}/main.cpp)
    set(ENGINE_INCLUDES ${S} ${ENG}/ios)
    set(ENGINE_DEFS RETRO_USE_MOD_LOADER=1 RETRO_USE_SDL2=1 FORCE_CASE_INSENSITIVE=1 RETRO_USE_ORIGINAL_CODE=0)

elseif(ALLRSDK_ENGINE STREQUAL "RSDKv5" OR ALLRSDK_ENGINE STREQUAL "RSDKv5U")
    include(${CMAKE_CURRENT_SOURCE_DIR}/RSDKv5/engine.cmake)
    list(APPEND ENGINE_DEFS ALLRSDK_V5_ENTRY=AllRSDK_Engine_${ALLRSDK_ENGINE} ALLRSDK_V5_MAIN=AllRSDK_${ALLRSDK_ENGINE}_main)

else()
    message(FATAL_ERROR "Unknown engine ${ALLRSDK_ENGINE}")
endif()

set(ENGINE_EXTRA_SOURCES_LATE ${ENGINE_EXTRA_SOURCES})
add_library(engine OBJECT ${ENGINE_SOURCES})
target_include_directories(engine PRIVATE ${ENGINE_INCLUDES} ${COMMON_INCLUDES})
target_compile_definitions(engine PRIVATE ${COMMON_DEFS} ${ENGINE_DEFS})
target_compile_options(engine PRIVATE
    -w
    -fno-common
    $<$<COMPILE_LANGUAGE:C,CXX>:-ffast-math>
    $<$<COMPILE_LANGUAGE:OBJC,OBJCXX>:-fobjc-arc>)
set_source_files_properties(${ENGINE_MAIN} PROPERTIES COMPILE_DEFINITIONS "main=AllRSDK_${ALLRSDK_ENGINE}_main")
if(COMMAND allrsdk_engine_extra)
    allrsdk_engine_extra()
endif()

set(ENTRY _AllRSDK_Engine_${ALLRSDK_ENGINE})
set(OBJ_LIST ${CMAKE_BINARY_DIR}/objects.txt)
if(TARGET mania)
    file(GENERATE OUTPUT ${OBJ_LIST} CONTENT "$<JOIN:$<TARGET_OBJECTS:engine>,\n>\n$<JOIN:$<TARGET_OBJECTS:mania>,\n>\n")
    set(EXTRA_DEPS mania $<TARGET_OBJECTS:mania>)
else()
    file(GENERATE OUTPUT ${OBJ_LIST} CONTENT "$<JOIN:$<TARGET_OBJECTS:engine>,\n>\n")
    set(EXTRA_DEPS)
endif()
set(OUT_OBJ ${ALLRSDK_OUT_DIR}/${ALLRSDK_ENGINE}.o)

add_custom_command(
    OUTPUT ${OUT_OBJ}
    COMMAND ${CMAKE_COMMAND} -E make_directory ${ALLRSDK_OUT_DIR}
    COMMAND sh ${ROOT}/tools/prelink.sh ${OBJ_LIST} ${ENTRY} ${OUT_OBJ} ${CMAKE_OSX_DEPLOYMENT_TARGET}
    DEPENDS engine $<TARGET_OBJECTS:engine> ${EXTRA_DEPS} ${ROOT}/tools/prelink.sh
    COMMAND_EXPAND_LISTS
    VERBATIM)
add_custom_target(prelinked ALL DEPENDS ${OUT_OBJ})
