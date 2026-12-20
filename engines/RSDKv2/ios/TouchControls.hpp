#ifndef ALLRSDK_V2_TOUCH_H
#define ALLRSDK_V2_TOUCH_H
// On-screen touch controls for RSDKv2 on iOS (the 2008-era engine only knew keyboards and pads).
// Positions are fractions of the window (0..1), so they sit on the phone's screen, not inside the letterboxed game.
//   left side : d-pad around (DPAD_X, DPAD_Y); touch anywhere in the left 45% and slide the thumb
//   right side: A (jump) big button, B small one above it
//   top right : START (pause / menus)
// A connected game controller or keyboard keeps working; touches are added on top.
#define V2T_DPAD_X     (0.14f)
#define V2T_DPAD_Y     (0.70f)
#define V2T_DPAD_R     (0.13f) // drawn radius (fraction of window height)
#define V2T_DEAD       (0.035f)
#define V2T_A_X        (0.86f)
#define V2T_A_Y        (0.74f)
#define V2T_B_X        (0.74f)
#define V2T_B_Y        (0.56f)
#define V2T_BTN_R      (0.09f)
#define V2T_START_X    (0.92f)
#define V2T_START_Y    (0.10f)

// filled by ReadTouchControls() every frame: up, down, left, right, A, B, C, start
extern bool v2TouchHeld[8];
extern bool v2TouchActive; // a finger was down in the last few seconds: draw the controls
void ReadTouchControls(void);
#if RETRO_USING_SDL2
void DrawTouchControls(SDL_Renderer *renderer);
#endif
#endif
