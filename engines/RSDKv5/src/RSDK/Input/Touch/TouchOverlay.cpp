// On-screen touch controls (see TouchOverlay.hpp). Included from Input.cpp.
// Plain shapes only (circles, arrows, bars); no game art is used.

#if RETRO_TOUCH_OVERLAY

#include <math.h>
#include <stdlib.h>

namespace RSDK
{
namespace TouchOverlay
{

// last known output size in pixels (updated by Draw); start with an iPhone 12 in landscape
static int32 outW = 2532;
static int32 outH = 1170;

static bool32 heldUp, heldDown, heldLeft, heldRight, heldJump, heldPause;
static int32 framesSinceTouch = 100000;

struct Layout {
    float padX, padY, padR;
    float jumpX, jumpY, jumpR;
    float pauseX, pauseY, pauseR;
};

static Layout GetLayout(float w, float h)
{
    Layout l;
    float u    = h;
    float side = w * 0.05f; // keep clear of the notch / rounded corners in landscape

    l.padR = u * 0.17f;
    l.padX = side + u * 0.22f;
    l.padY = h - u * 0.25f;

    l.jumpR = u * 0.12f;
    l.jumpX = w - side - u * 0.17f;
    l.jumpY = h - u * 0.26f;

    l.pauseR = u * 0.055f;
    l.pauseX = w - side - u * 0.06f;
    l.pauseY = u * 0.09f;
    return l;
}

#if RETRO_TOUCH_OVERLAY_TEST
// test hook for desktop builds: RSDK_FAKE_TOUCH="x,y;x,y" (normalised 0..1 window coordinates)
static void InjectFakeTouches()
{
    const char *env = getenv("RSDK_FAKE_TOUCH");
    if (!env || !*env)
        return;
    touchInfo.count = 0;
    const char *p   = env;
    while (*p && touchInfo.count < 0x10) {
        float x = 0, y = 0;
        if (sscanf(p, "%f,%f", &x, &y) != 2)
            break;
        touchInfo.x[touchInfo.count]    = x;
        touchInfo.y[touchInfo.count]    = y;
        touchInfo.down[touchInfo.count] = true;
        touchInfo.count++;
        const char *next = strchr(p, ';');
        if (!next)
            break;
        p = next + 1;
    }
}
#endif

void ApplyToControllers()
{
#if RETRO_TOUCH_OVERLAY_TEST
    InjectFakeTouches();
#endif

    heldUp = heldDown = heldLeft = heldRight = heldJump = heldPause = false;

    float w        = (float)outW;
    float h        = (float)outH;
    Layout l       = GetLayout(w, h);
    bool32 anyDown = false;

    for (int32 t = 0; t < touchInfo.count; ++t) {
        if (!touchInfo.down[t])
            continue;
        anyDown = true;

        float x = touchInfo.x[t] * w;
        float y = touchInfo.y[t] * h;

        // pause (checked first, it sits in the top right corner)
        float pdx = x - l.pauseX, pdy = y - l.pauseY;
        if (sqrtf(pdx * pdx + pdy * pdy) <= l.pauseR * 1.8f) {
            heldPause = true;
            continue;
        }

        // d-pad: anywhere in the lower left part of the screen, direction measured from the pad centre
        if (x < w * 0.42f && y > h * 0.25f) {
            float dx = x - l.padX, dy = y - l.padY;
            float d  = sqrtf(dx * dx + dy * dy);
            if (d > l.padR * 0.18f) {
                float cx = dx / d, cy = dy / d;
                // 0.38 ~ cos(67.5 deg): 8-way with diagonals
                if (cx > 0.38f)
                    heldRight = true;
                if (cx < -0.38f)
                    heldLeft = true;
                if (cy > 0.38f)
                    heldDown = true;
                if (cy < -0.38f)
                    heldUp = true;
            }
            continue;
        }

        // jump: anywhere in the lower right part of the screen
        if (x > w * 0.58f && y > h * 0.25f) {
            heldJump = true;
            continue;
        }
    }

    if (anyDown)
        framesSinceTouch = 0;
    else if (framesSinceTouch < 100000)
        ++framesSinceTouch;

    int32 ids[] = { CONT_ANY, CONT_P1 };
    for (int32 i = 0; i < 2; ++i) {
        ControllerState *c = &controller[ids[i]];
        c->keyUp.press |= heldUp;
        c->keyDown.press |= heldDown;
        c->keyLeft.press |= heldLeft;
        c->keyRight.press |= heldRight;
        c->keyA.press |= heldJump;
        c->keyStart.press |= heldPause;
    }

#if RETRO_REV02
    // the engine's own "dim after 5 minutes" is not wanted on a phone you are holding
    videoSettings.dimTimer = 0;
#endif
}

#if RETRO_RENDERDEVICE_SDL2

static void FillCircle(SDL_Renderer *r, float cx, float cy, float rad, SDL_Color col)
{
    const int32 segs = 40;
    SDL_Vertex v[segs * 3];
    for (int32 i = 0; i < segs; ++i) {
        float a0 = (float)i / segs * 6.2831853f;
        float a1 = (float)(i + 1) / segs * 6.2831853f;
        v[i * 3 + 0] = { { cx, cy }, col, { 0, 0 } };
        v[i * 3 + 1] = { { cx + cosf(a0) * rad, cy + sinf(a0) * rad }, col, { 0, 0 } };
        v[i * 3 + 2] = { { cx + cosf(a1) * rad, cy + sinf(a1) * rad }, col, { 0, 0 } };
    }
    SDL_RenderGeometry(r, NULL, v, segs * 3, NULL, 0);
}

static void Ring(SDL_Renderer *r, float cx, float cy, float rad, float thick, SDL_Color col)
{
    const int32 segs = 48;
    SDL_Vertex v[segs * 6];
    float inner = rad - thick;
    for (int32 i = 0; i < segs; ++i) {
        float a0 = (float)i / segs * 6.2831853f;
        float a1 = (float)(i + 1) / segs * 6.2831853f;
        SDL_FPoint o0 = { cx + cosf(a0) * rad, cy + sinf(a0) * rad };
        SDL_FPoint o1 = { cx + cosf(a1) * rad, cy + sinf(a1) * rad };
        SDL_FPoint i0 = { cx + cosf(a0) * inner, cy + sinf(a0) * inner };
        SDL_FPoint i1 = { cx + cosf(a1) * inner, cy + sinf(a1) * inner };
        v[i * 6 + 0]  = { o0, col, { 0, 0 } };
        v[i * 6 + 1]  = { o1, col, { 0, 0 } };
        v[i * 6 + 2]  = { i0, col, { 0, 0 } };
        v[i * 6 + 3]  = { i0, col, { 0, 0 } };
        v[i * 6 + 4]  = { o1, col, { 0, 0 } };
        v[i * 6 + 5]  = { i1, col, { 0, 0 } };
    }
    SDL_RenderGeometry(r, NULL, v, segs * 6, NULL, 0);
}

// triangle pointing in direction (dx, dy) with its tip at distance 'dist' from the centre
static void Arrow(SDL_Renderer *r, float cx, float cy, float dx, float dy, float dist, float size, SDL_Color col)
{
    float px = -dy, py = dx; // perpendicular
    SDL_FPoint tip  = { cx + dx * dist, cy + dy * dist };
    SDL_FPoint base = { cx + dx * (dist - size), cy + dy * (dist - size) };
    SDL_Vertex v[3] = {
        { tip, col, { 0, 0 } },
        { { base.x + px * size * 0.8f, base.y + py * size * 0.8f }, col, { 0, 0 } },
        { { base.x - px * size * 0.8f, base.y - py * size * 0.8f }, col, { 0, 0 } },
    };
    SDL_RenderGeometry(r, NULL, v, 3, NULL, 0);
}

static void Bar(SDL_Renderer *r, float x, float y, float w, float h, SDL_Color col)
{
    SDL_Vertex v[6] = {
        { { x, y }, col, { 0, 0 } },     { { x + w, y }, col, { 0, 0 } }, { { x, y + h }, col, { 0, 0 } },
        { { x, y + h }, col, { 0, 0 } }, { { x + w, y }, col, { 0, 0 } }, { { x + w, y + h }, col, { 0, 0 } },
    };
    SDL_RenderGeometry(r, NULL, v, 6, NULL, 0);
}

void Draw(SDL_Renderer *renderer)
{
    // with a game controller connected, hide the controls until the screen is touched again
    if (SDL_NumJoysticks() > 0 && framesSinceTouch > 600)
        return;

    int32 lw = 0, lh = 0;
    SDL_RenderGetLogicalSize(renderer, &lw, &lh);
    SDL_RenderSetLogicalSize(renderer, 0, 0); // draw in real pixels, over the whole screen (pillarboxes included)
    SDL_RenderSetViewport(renderer, NULL);
    SDL_RenderSetScale(renderer, 1.0f, 1.0f);

    int32 w = 0, h = 0;
    SDL_GetRendererOutputSize(renderer, &w, &h);
    if (w > 0 && h > 0) {
        outW = w;
        outH = h;
    }

    Layout l = GetLayout((float)outW, (float)outH);
    SDL_SetRenderDrawBlendMode(renderer, SDL_BLENDMODE_BLEND);

    SDL_Color base   = { 0xFF, 0xFF, 0xFF, 0x30 };
    SDL_Color line   = { 0xFF, 0xFF, 0xFF, 0x70 };
    SDL_Color idle   = { 0xFF, 0xFF, 0xFF, 0x80 };
    SDL_Color active = { 0xFF, 0xFF, 0xFF, 0xE0 };
    float thick      = l.padR * 0.06f;

    // d-pad
    FillCircle(renderer, l.padX, l.padY, l.padR, base);
    Ring(renderer, l.padX, l.padY, l.padR, thick, line);
    float ad = l.padR * 0.85f, as = l.padR * 0.28f;
    Arrow(renderer, l.padX, l.padY, 0, -1, ad, as, heldUp ? active : idle);
    Arrow(renderer, l.padX, l.padY, 0, 1, ad, as, heldDown ? active : idle);
    Arrow(renderer, l.padX, l.padY, -1, 0, ad, as, heldLeft ? active : idle);
    Arrow(renderer, l.padX, l.padY, 1, 0, ad, as, heldRight ? active : idle);

    // jump
    SDL_Color jumpFill = heldJump ? SDL_Color{ 0xFF, 0xFF, 0xFF, 0x70 } : base;
    FillCircle(renderer, l.jumpX, l.jumpY, l.jumpR, jumpFill);
    Ring(renderer, l.jumpX, l.jumpY, l.jumpR, thick, line);
    Arrow(renderer, l.jumpX, l.jumpY + l.jumpR * 0.2f, 0, -1, l.jumpR * 0.55f, l.jumpR * 0.45f, heldJump ? active : idle);

    // pause
    FillCircle(renderer, l.pauseX, l.pauseY, l.pauseR, heldPause ? SDL_Color{ 0xFF, 0xFF, 0xFF, 0x70 } : base);
    Ring(renderer, l.pauseX, l.pauseY, l.pauseR, thick * 0.6f, line);
    float bw = l.pauseR * 0.22f, bh = l.pauseR * 0.9f;
    Bar(renderer, l.pauseX - bw * 1.6f, l.pauseY - bh * 0.5f, bw, bh, heldPause ? active : idle);
    Bar(renderer, l.pauseX + bw * 0.6f, l.pauseY - bh * 0.5f, bw, bh, heldPause ? active : idle);

    // back to the engine's own scaling
    if (lw > 0 && lh > 0)
        SDL_RenderSetLogicalSize(renderer, lw, lh);
}
#endif

} // namespace TouchOverlay
} // namespace RSDK

#endif
