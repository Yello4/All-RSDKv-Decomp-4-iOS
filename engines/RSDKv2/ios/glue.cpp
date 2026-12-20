// RSDKv2 (Sonic Nexus 2008 demo) glue for the All-RSDK iOS app; private to the RSDKv2 pre-linked object.
// RSDKv2 had no iOS port: this adds the app paths, SDL hints and on-screen touch controls (see TouchControls.hpp).
#include "RetroEngine.hpp"
#include "AllRSDK.h"

int AllRSDK_RSDKv2_main(int argc, char *argv[]);

const char *getResourcesPath(void) { return AllRSDK_GameRoot(); }
const char *getDocumentsPath(void) { return AllRSDK_GameRoot(); }

// ---------------------------------------------------------------------------------------------
// touch controls
// ---------------------------------------------------------------------------------------------
bool v2TouchHeld[8] = { false };
bool v2TouchActive  = false;
static Uint32 lastTouchTicks = 0;

static float WindowAspect(void)
{
    int w = 0, h = 0;
    if (Engine.window)
        SDL_GetWindowSize(Engine.window, &w, &h);
    return (w > 0 && h > 0) ? (float)w / (float)h : 16.0f / 9.0f;
}

void ReadTouchControls(void)
{
    for (int i = 0; i < 8; ++i) v2TouchHeld[i] = false;
    float aspect = WindowAspect();
    int devices  = SDL_GetNumTouchDevices();
    bool any     = false;
    for (int d = 0; d < devices; ++d) {
        SDL_TouchID id = SDL_GetTouchDevice(d);
        int fingers    = SDL_GetNumTouchFingers(id);
        for (int f = 0; f < fingers; ++f) {
            SDL_Finger *finger = SDL_GetTouchFinger(id, f);
            if (!finger)
                continue;
            any     = true;
            float x = finger->x, y = finger->y;
            if (x < 0.45f) {
                // d-pad: direction from the pad's centre, x scaled to the same units as y
                float dx = (x - V2T_DPAD_X) * aspect;
                float dy = y - V2T_DPAD_Y;
                if (dx < -V2T_DEAD)
                    v2TouchHeld[2] = true;
                if (dx > V2T_DEAD)
                    v2TouchHeld[3] = true;
                if (dy < -V2T_DEAD * 2)
                    v2TouchHeld[0] = true;
                if (dy > V2T_DEAD * 2)
                    v2TouchHeld[1] = true;
            }
            else if (x > 0.80f && y < 0.22f) {
                v2TouchHeld[7] = true; // START
            }
            else if (x > 0.5f) {
                float bx = (x - V2T_B_X) * aspect, by = y - V2T_B_Y;
                float ax = (x - V2T_A_X) * aspect, ay = y - V2T_A_Y;
                if (bx * bx + by * by < ax * ax + ay * ay)
                    v2TouchHeld[5] = true; // B
                else
                    v2TouchHeld[4] = true; // A (jump)
            }
        }
    }
    if (any)
        lastTouchTicks = SDL_GetTicks();
    v2TouchActive = lastTouchTicks && SDL_GetTicks() - lastTouchTicks < 8000;
}

static void FillCircle(SDL_Renderer *r, float cx, float cy, float radius)
{
    for (int dy = (int)-radius; dy <= (int)radius; dy += 2) {
        float w = sqrtf(radius * radius - (float)(dy * dy));
        SDL_Rect row = { (int)(cx - w), (int)(cy + dy), (int)(w * 2), 2 };
        SDL_RenderFillRect(r, &row);
    }
}

void DrawTouchControls(SDL_Renderer *renderer)
{
    if (!v2TouchActive || !renderer)
        return;
    int lw = 0, lh = 0, ow = 0, oh = 0;
    SDL_RenderGetLogicalSize(renderer, &lw, &lh);
    SDL_GetRendererOutputSize(renderer, &ow, &oh);
    if (ow <= 0 || oh <= 0)
        return;
    SDL_RenderSetLogicalSize(renderer, 0, 0); // draw in real screen pixels, outside the letterboxed game area too
    SDL_RenderSetScale(renderer, 1.0f, 1.0f);
    SDL_RenderSetViewport(renderer, NULL);
    SDL_SetRenderDrawBlendMode(renderer, SDL_BLENDMODE_BLEND);

    float H = (float)oh, W = (float)ow;
    float pr = V2T_DPAD_R * H, br = V2T_BTN_R * H;
    float px = V2T_DPAD_X * W, py = V2T_DPAD_Y * H;
    SDL_SetRenderDrawColor(renderer, 255, 255, 255, 40);
    FillCircle(renderer, px, py, pr);
    SDL_SetRenderDrawColor(renderer, 255, 255, 255, 90);
    const bool *t = v2TouchHeld;
    float arm = pr * 0.62f, thick = pr * 0.34f;
    SDL_Rect up = { (int)(px - thick / 2), (int)(py - arm - thick / 2), (int)thick, (int)thick };
    SDL_Rect dn = { (int)(px - thick / 2), (int)(py + arm - thick / 2), (int)thick, (int)thick };
    SDL_Rect lf = { (int)(px - arm - thick / 2), (int)(py - thick / 2), (int)thick, (int)thick };
    SDL_Rect rt = { (int)(px + arm - thick / 2), (int)(py - thick / 2), (int)thick, (int)thick };
    SDL_Rect *arms[4] = { &up, &dn, &lf, &rt };
    for (int i = 0; i < 4; ++i) {
        SDL_SetRenderDrawColor(renderer, 255, 255, 255, t[i] ? 180 : 90);
        SDL_RenderFillRect(renderer, arms[i]);
    }
    SDL_SetRenderDrawColor(renderer, 255, 255, 255, t[4] ? 150 : 60);
    FillCircle(renderer, V2T_A_X * W, V2T_A_Y * H, br);
    SDL_SetRenderDrawColor(renderer, 255, 255, 255, t[5] ? 150 : 45);
    FillCircle(renderer, V2T_B_X * W, V2T_B_Y * H, br * 0.7f);
    SDL_SetRenderDrawColor(renderer, 255, 255, 255, t[7] ? 150 : 45);
    SDL_Rect st = { (int)(V2T_START_X * W - br * 0.8f), (int)(V2T_START_Y * H - br * 0.3f), (int)(br * 1.6f), (int)(br * 0.6f) };
    SDL_RenderFillRect(renderer, &st);

    SDL_RenderSetLogicalSize(renderer, lw, lh);
}

extern "C" int AllRSDK_Engine_RSDKv2(int argc, char *argv[])
{
    SDL_SetHint(SDL_HINT_ORIENTATIONS, "LandscapeLeft LandscapeRight");
    SDL_SetHint(SDL_HINT_TOUCH_MOUSE_EVENTS, "0");
    SDL_SetHint(SDL_HINT_IOS_HIDE_HOME_INDICATOR, "2");
    SDL_SetHint(SDL_HINT_VIDEO_ALLOW_SCREENSAVER, "0");
    SDL_SetHint(SDL_HINT_ACCELEROMETER_AS_JOYSTICK, "0");
    AllRSDK_Log("[RSDKv2] starting engine (touch controls: d-pad left, A/B right, START top right)");
    return AllRSDK_RSDKv2_main(argc, argv);
}
