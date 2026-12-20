#pragma once

// On-screen touch controls for the iOS port (d-pad, jump, pause).
//
// They work at engine level, so every mode gets them, including the legacy v4 (Sonic 1/2) and v3 (Sonic CD) modes
// used by the Sonic Origins data packs: touches are turned into presses on controller[CONT_ANY] and
// controller[CONT_P1] before the engine updates its button states, and the controls are drawn by the SDL2
// render device on top of the finished frame (they are not part of the game's framebuffer).
//
// Enabled with RETRO_TOUCH_OVERLAY=1 (on by default for iOS).

#ifndef RETRO_TOUCH_OVERLAY
#if RETRO_PLATFORM == RETRO_iOS
#define RETRO_TOUCH_OVERLAY (1)
#else
#define RETRO_TOUCH_OVERLAY (0)
#endif
#endif

#if RETRO_TOUCH_OVERLAY
namespace RSDK
{
namespace TouchOverlay
{

// call after the input devices have been updated and before press/down states are worked out
void ApplyToControllers();

#if RETRO_RENDERDEVICE_SDL2
// call at the end of FlipScreen, right before SDL_RenderPresent
void Draw(SDL_Renderer *renderer);
#endif

} // namespace TouchOverlay
} // namespace RSDK
#endif
