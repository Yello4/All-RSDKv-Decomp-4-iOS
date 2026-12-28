# All-RSDK iOS app: one game library + every Retro Engine decompilation, each linked in as a pre-linked object.
#
# 1. Build each engine with engines/CMakeLists.txt (tools/build-engine.sh) -> build-engines/out/<Engine>.o
# 2. Configure this project with the Xcode generator:
#      cmake -S . -B build-ios -G Xcode -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_ARCHITECTURES=arm64 \
#            -DSDL2_DIR=<sdl2>/lib/cmake/SDL2 -DALLRSDK_DEPS_DIR=<ogg/vorbis/theora sources> \
#            -DALLRSDK_ENGINE_DIR=build-engines/out -DALLRSDK_ENGINES="RSDKv3;RSDKv4;RSDKv4Plus"
#
# libogg, libvorbis and libtheora are built once here and shared by every engine (and the launcher music).
# No game data, scripts, videos or music are bundled.

cmake_minimum_required(VERSION 3.16)
project(AllRSDK C CXX OBJC OBJCXX)

set(ALLRSDK_ENGINES "RSDKv2;RSDKv3;RSDKv4;RSDKv4Plus;RSDKv5;RSDKv5U" CACHE STRING "Engines linked into the app")
set(ALLRSDK_ENGINE_DIR "${CMAKE_SOURCE_DIR}/build-engines/out" CACHE PATH "Folder with the pre-linked <Engine>.o files")
set(ALLRSDK_DEPS_DIR "${CMAKE_SOURCE_DIR}/build-deps" CACHE PATH "libogg/, libvorbis/, libtheora/ sources")
set(ALLRSDK_PORT_VERSION "dev" CACHE STRING "Version shown in the app")
set(ALLRSDK_BUNDLE_ID "io.github.yello4.allrsdk" CACHE STRING "Bundle identifier")

if(NOT CMAKE_OSX_DEPLOYMENT_TARGET)
    set(CMAKE_OSX_DEPLOYMENT_TARGET 13.0)
endif()

set(OGG ${ALLRSDK_DEPS_DIR}/libogg)
set(VORBIS ${ALLRSDK_DEPS_DIR}/libvorbis)
set(THEORA ${ALLRSDK_DEPS_DIR}/libtheora)

add_library(allrsdk_ogg STATIC ${OGG}/src/bitwise.c ${OGG}/src/framing.c)
target_include_directories(allrsdk_ogg PUBLIC ${OGG}/include)
target_compile_options(allrsdk_ogg PRIVATE -ffast-math -fsigned-char -O2 -w)

set(VORBIS_FILES analysis bitrate block codebook envelope floor0 floor1 info lookup lpc lsp mapping0 mdct psy registry res0
    sharedbook smallft synthesis vorbisenc vorbisfile window)
list(TRANSFORM VORBIS_FILES PREPEND ${VORBIS}/lib/)
list(TRANSFORM VORBIS_FILES APPEND .c)
add_library(allrsdk_vorbis STATIC ${VORBIS_FILES})
target_include_directories(allrsdk_vorbis PUBLIC ${VORBIS}/include PRIVATE ${VORBIS}/lib)
target_link_libraries(allrsdk_vorbis PUBLIC allrsdk_ogg)
target_compile_options(allrsdk_vorbis PRIVATE -ffast-math -fsigned-char -O2 -w)

set(THEORA_FILES analyze apiwrapper bitpack cpu decapiwrapper decinfo decode dequant encapiwrapper encfrag encinfo encode
    encoder_disabled enquant fdct fragment huffdec huffenc idct info internal mathops mcenc quant rate state tokenize)
list(TRANSFORM THEORA_FILES PREPEND ${THEORA}/lib/)
list(TRANSFORM THEORA_FILES APPEND .c)
add_library(allrsdk_theora STATIC ${THEORA_FILES})
target_include_directories(allrsdk_theora PUBLIC ${THEORA}/include)
target_link_libraries(allrsdk_theora PUBLIC allrsdk_ogg)
target_compile_options(allrsdk_theora PRIVATE -ffast-math -fsigned-char -O2 -w)

set(RESOURCES
    ${CMAKE_SOURCE_DIR}/ios/Base.lproj/LaunchScreen.storyboard
    ${CMAKE_SOURCE_DIR}/ios/Assets.xcassets
)

set(ENGINE_OBJECTS)
set(ENGINE_DEFS)
foreach(E ${ALLRSDK_ENGINES})
    set(O ${ALLRSDK_ENGINE_DIR}/${E}.o)
    if(NOT EXISTS ${O})
        message(FATAL_ERROR "Missing pre-linked engine ${O} (build it with tools/build-engine.sh ${E})")
    endif()
    list(APPEND ENGINE_OBJECTS ${O})
    list(APPEND ENGINE_DEFS ALLRSDK_HAS_${E}=1)
endforeach()

add_executable(AllRSDK MACOSX_BUNDLE
    launcher/Shared.mm
    launcher/GameLibrary.mm
    launcher/LauncherMusic.mm
    launcher/PauseMenu.mm
    ${RESOURCES}
)

target_include_directories(AllRSDK PRIVATE launcher)
target_compile_definitions(AllRSDK PRIVATE RSDK_IOS_PORT_VERSION="${ALLRSDK_PORT_VERSION}" ${ENGINE_DEFS})
target_compile_options(AllRSDK PRIVATE -fobjc-arc -Wno-deprecated-declarations)

find_package(SDL2 CONFIG REQUIRED)
if(TARGET SDL2::SDL2main)
    target_link_libraries(AllRSDK SDL2::SDL2main)
endif()
if(TARGET SDL2::SDL2-static)
    target_link_libraries(AllRSDK SDL2::SDL2-static)
else()
    target_link_libraries(AllRSDK SDL2::SDL2)
endif()

# the pre-linked engines (full paths go straight to the linker)
target_link_libraries(AllRSDK ${ENGINE_OBJECTS})

target_link_libraries(AllRSDK
    allrsdk_vorbis allrsdk_theora allrsdk_ogg
    "-framework Foundation"
    "-framework UIKit"
    "-framework CoreGraphics"
    "-framework QuartzCore"
    "-framework OpenGLES"
    "-framework Metal"
    "-framework CoreVideo"
    "-framework CoreAudio"
    "-framework AudioToolbox"
    "-framework AVFoundation"
    "-framework CoreMotion"
    "-framework CoreHaptics"
    "-framework CoreBluetooth"
    "-framework GameController"
    "-framework Photos"
    "-weak_framework PhotosUI"
    iconv
    z
    c++
)

set_target_properties(AllRSDK PROPERTIES
    OUTPUT_NAME "AllRSDK"
    CXX_STANDARD 17
    CXX_STANDARD_REQUIRED ON
    MACOSX_BUNDLE TRUE
    MACOSX_BUNDLE_INFO_PLIST ${CMAKE_SOURCE_DIR}/ios/Info.plist
    MACOSX_BUNDLE_GUI_IDENTIFIER ${ALLRSDK_BUNDLE_ID}
    MACOSX_BUNDLE_BUNDLE_VERSION ${ALLRSDK_PORT_VERSION}
    MACOSX_BUNDLE_SHORT_VERSION_STRING ${ALLRSDK_PORT_VERSION}
    RESOURCE "${RESOURCES}"
    XCODE_ATTRIBUTE_PRODUCT_BUNDLE_IDENTIFIER ${ALLRSDK_BUNDLE_ID}
    XCODE_ATTRIBUTE_TARGETED_DEVICE_FAMILY "1,2"
    XCODE_ATTRIBUTE_IPHONEOS_DEPLOYMENT_TARGET ${CMAKE_OSX_DEPLOYMENT_TARGET}
    XCODE_ATTRIBUTE_ENABLE_BITCODE NO
    XCODE_ATTRIBUTE_CLANG_CXX_LANGUAGE_STANDARD "c++17"
    XCODE_ATTRIBUTE_ASSETCATALOG_COMPILER_APPICON_NAME AppIcon
    XCODE_ATTRIBUTE_CODE_SIGNING_ALLOWED NO
    XCODE_ATTRIBUTE_CODE_SIGNING_REQUIRED NO
    XCODE_ATTRIBUTE_CODE_SIGN_IDENTITY ""
)
