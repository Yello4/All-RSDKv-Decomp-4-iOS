// On-screen touch controls for touch-only devices (iOS build).
// The device reads raw fingers from SDL, turns touches on the controls into controller buttons,
// forwards all other touches to the game (menus use TouchInfo), and draws the overlay on top of the frame.

namespace SKU
{

struct InputDeviceTouch : InputDevice {
    void UpdateInput();
    void ProcessInput(int32 controllerID);
    void CloseDevice();

    uint8 stateUp;
    uint8 stateDown;
    uint8 stateLeft;
    uint8 stateRight;
    uint8 stateA;
    uint8 stateB;
    uint8 stateX;
    uint8 stateY;
    uint8 stateStart;
};

void InitTouchInputAPI();

// All-RSDK: true while RSDKv5U runs legacy v4/v3 data (Sonic Origins). These controls are for Sonic Mania (v5 mode);
// legacy modes keep the plain TouchOverlay and the engine's own touch handling.
bool32 TouchLegacyMode();

#if RETRO_RENDERDEVICE_SDL2
// called right before the frame is presented
void DrawTouchOverlay(SDL_Renderer *renderer);
#endif

} // namespace SKU
