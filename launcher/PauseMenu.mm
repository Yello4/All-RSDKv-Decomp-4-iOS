// All-RSDK iOS: the app's pause menu, the same in every engine.
//
// A small see-through pause button sits at the top centre of the game's screen (top left is the HUD, top right is where
// the games' own pause / START buttons are, the bottom corners are the d-pad and jump). It is a UIKit button added on
// top of SDL's view, so a tap on it never reaches the game and touches everywhere else still go to SDL as before.
//
// Every engine calls AllRSDK_FrameHook() once per frame, between frames (engines/<engine>/src/RetroEngine.cpp). When
// the button was tapped, the hook opens the menu and blocks right there (the engine is frozen between two frames)
// while UIKit keeps running, with every playing SDL audio device paused:
//   Resume          closes the menu and resumes the audio
//   Restart Game    writes Launcher/relaunch.txt and closes the app; the next start launches the same game directly
//   Back to Library closes the app; the next start shows the library
// The engines can't be torn down and booted again in one process (all state is in globals), and iOS can't reopen an
// app by itself, so Restart / Back to Library send the app to the Home Screen and end the process; the user taps the
// icon again. Both need a second tap to confirm (unsaved progress is lost).

#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>

#include "SDL.h"

#include <unistd.h>
#include <cstdio>
#include <string>
#include <vector>

#include "AllRSDK.h"
#include "Library.hpp"

static UIButton *g_pauseButton  = nil;
static UIView *g_menuView       = nil;
static UILabel *g_menuNote      = nil;
static bool g_pauseRequested    = false;
static bool g_menuOpen          = false;
static int g_menuChoice         = 0; // 1 resume, 2 restart, 3 library
static int g_armed              = 0; // Restart / Library wait for a second tap
static CFTimeInterval g_lastCheck = 0;

enum { PMResume = 1, PMRestart = 2, PMLibrary = 3 };

static NSString *const kRestartNote = @"Tap Restart Game again to confirm. All RSDK closes; open it again from the Home Screen and "
                                      @"this game starts right away. Unsaved progress is lost.";
static NSString *const kLibraryNote = @"Tap Back to Library again to confirm. All RSDK closes; open it again from the Home Screen "
                                      @"to pick a game. Unsaved progress is lost.";
static NSString *const kIdleNote    = @"Restart Game and Back to Library close the app (iOS can't switch engines while one runs). "
                                      @"Open All RSDK again afterwards.";

@interface RLPauseTarget : NSObject
+ (void)pauseTapped:(id)sender;
+ (void)menuTapped:(UIButton *)sender;
@end

@implementation RLPauseTarget
+ (void)pauseTapped:(id)sender
{
    if (!g_menuOpen)
        g_pauseRequested = true;
}

+ (void)menuTapped:(UIButton *)sender
{
    int tag = (int)sender.tag;
    if (tag == PMResume || g_armed == tag) {
        g_menuChoice = tag;
        return;
    }
    g_armed = tag;
    for (UIView *v in sender.superview.subviews) {
        if (![v isKindOfClass:[UIButton class]])
            continue;
        UIButton *b = (UIButton *)v;
        NSString *t = b.tag == PMRestart ? @"Restart Game" : (b.tag == PMLibrary ? @"Back to Library" : @"Resume");
        if (b.tag == tag)
            t = [@"Confirm: " stringByAppendingString:t];
        [b setTitle:t forState:UIControlStateNormal];
    }
    g_menuNote.text = tag == PMRestart ? kRestartNote : kLibraryNote;
}
@end

// The engine's window: SDL's view controller is the root of a visible window (SDL_uikitviewcontroller).
static UIView *PM_GameView(void)
{
    for (UIWindow *w in [UIApplication sharedApplication].windows) {
        if (w.hidden)
            continue;
        UIViewController *vc = w.rootViewController;
        if (vc && [NSStringFromClass([vc class]) hasPrefix:@"SDL"] && vc.view)
            return vc.view;
    }
    return nil;
}

static void PM_LayoutButton(UIView *host)
{
    UIEdgeInsets safe = host.safeAreaInsets;
    CGSize s          = CGSizeMake(46, 28);
    g_pauseButton.frame = CGRectMake(floor((host.bounds.size.width - s.width) / 2), MAX(4, safe.top + 4), s.width, s.height);
}

// (Re)attaches the button: SDL swaps its view controller's view when the engine creates its GL / Metal view.
static void PM_EnsureButton(void)
{
    UIView *host = PM_GameView();
    if (!host)
        return;
    if (!g_pauseButton) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightBold];
        [b setImage:[UIImage systemImageNamed:@"pause.fill" withConfiguration:cfg] forState:UIControlStateNormal];
        b.tintColor          = [UIColor colorWithWhite:1 alpha:0.85];
        b.backgroundColor    = [UIColor colorWithWhite:0 alpha:0.35];
        b.layer.cornerRadius = 14;
        b.layer.borderWidth  = 1;
        b.layer.borderColor  = [UIColor colorWithWhite:1 alpha:0.25].CGColor;
        b.alpha              = 0.8;
        b.exclusiveTouch     = YES;
        b.accessibilityLabel = @"Pause";
        b.autoresizingMask   = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
        [b addTarget:[RLPauseTarget class] action:@selector(pauseTapped:) forControlEvents:UIControlEventTouchUpInside];
        g_pauseButton = b;
        AllRSDK_Log("[pause] pause button added (top centre)");
    }
    if (g_pauseButton.superview != host) {
        [g_pauseButton removeFromSuperview];
        [host addSubview:g_pauseButton];
    }
    else if (host.subviews.lastObject != g_pauseButton) {
        [host bringSubviewToFront:g_pauseButton];
    }
    PM_LayoutButton(host);
}

static UIButton *PM_MenuButton(NSString *title, int tag, BOOL primary)
{
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:title forState:UIControlStateNormal];
    b.titleLabel.font    = [UIFont systemFontOfSize:19 weight:UIFontWeightHeavy];
    b.tintColor          = primary ? [UIColor blackColor] : [UIColor whiteColor];
    [b setTitleColor:b.tintColor forState:UIControlStateNormal];
    b.backgroundColor    = primary ? [UIColor colorWithWhite:1 alpha:0.95] : [UIColor colorWithWhite:0.08 alpha:0.9];
    b.layer.cornerRadius = 22;
    b.layer.borderWidth  = primary ? 0 : 1.5;
    b.layer.borderColor  = [UIColor colorWithWhite:1 alpha:0.6].CGColor;
    b.tag                = tag;
    [b addTarget:[RLPauseTarget class] action:@selector(menuTapped:) forControlEvents:UIControlEventTouchUpInside];
    [b.heightAnchor constraintEqualToConstant:44].active = YES;
    return b;
}

static UIView *PM_BuildMenu(UIView *host)
{
    UIView *menu          = [[UIView alloc] initWithFrame:host.bounds];
    menu.backgroundColor  = [UIColor colorWithRed:0.0 green:0.05 blue:0.25 alpha:0.62]; // blue tint over the frozen frame
    menu.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;

    UILabel *title  = [[UILabel alloc] init];
    title.text      = @"PAUSED";
    title.font      = [UIFont systemFontOfSize:30 weight:UIFontWeightBlack];
    title.textColor = [UIColor whiteColor];
    title.textAlignment       = NSTextAlignmentCenter;
    title.layer.shadowColor   = [UIColor blackColor].CGColor;
    title.layer.shadowOpacity = 0.6;
    title.layer.shadowRadius  = 3;
    title.layer.shadowOffset  = CGSizeMake(0, 2);

    UILabel *game      = [[UILabel alloc] init];
    game.text          = [NSString stringWithUTF8String:AllRSDK_GameName()] ?: @"";
    game.font          = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    game.textColor     = [UIColor colorWithWhite:1 alpha:0.8];
    game.textAlignment = NSTextAlignmentCenter;

    UIStackView *buttons = [[UIStackView alloc] initWithArrangedSubviews:@[
        PM_MenuButton(@"Resume", PMResume, YES), PM_MenuButton(@"Restart Game", PMRestart, NO), PM_MenuButton(@"Back to Library", PMLibrary, NO)
    ]];
    buttons.axis    = UILayoutConstraintAxisVertical;
    buttons.spacing = 10;

    UILabel *note      = [[UILabel alloc] init];
    note.text          = kIdleNote;
    note.numberOfLines = 0;
    note.font          = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    note.textColor     = [UIColor colorWithWhite:1 alpha:0.75];
    note.textAlignment = NSTextAlignmentCenter;
    g_menuNote         = note;

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[ title, game, buttons, note ]];
    stack.axis         = UILayoutConstraintAxisVertical;
    stack.spacing      = 8;
    [stack setCustomSpacing:16 afterView:game];
    [stack setCustomSpacing:12 afterView:buttons];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [menu addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.centerXAnchor constraintEqualToAnchor:menu.centerXAnchor],
        [stack.centerYAnchor constraintEqualToAnchor:menu.centerYAnchor],
        [stack.widthAnchor constraintEqualToConstant:300],
    ]];
    return menu;
}

// Sends the app to the Home Screen (as if the user swiped up), then ends the process. No engine is shut down: the
// engine is frozen between frames, so no save file is being written.
static void PM_CloseApp(void)
{
    g_menuNote.text = @"Closing…";
    UIApplication *app = [UIApplication sharedApplication];
    SEL suspend        = NSSelectorFromString(@"suspend");
    if ([app respondsToSelector:suspend]) {
        IMP imp = [app methodForSelector:suspend];
        ((void (*)(id, SEL))imp)(app, suspend);
    }
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow:0.8];
    while ([until timeIntervalSinceNow] > 0) {
        @autoreleasepool {
            [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        }
    }
    fflush(NULL);
    _exit(0);
}

static void PM_RunMenu(void)
{
    UIView *host = PM_GameView();
    if (!host)
        return;

    // freeze the sound: every SDL audio device that is playing (engines open one with SDL_OpenAudioDevice or SDL_OpenAudio)
    std::vector<SDL_AudioDeviceID> paused;
    for (SDL_AudioDeviceID id = 1; id <= 32; ++id) {
        if (SDL_GetAudioDeviceStatus(id) == SDL_AUDIO_PLAYING) {
            SDL_PauseAudioDevice(id, 1);
            paused.push_back(id);
        }
    }
    AllRSDK_Log("[pause] menu opened (%d audio device(s) paused)", (int)paused.size());

    g_menuChoice = 0;
    g_armed      = 0;
    g_menuOpen   = true;
    g_menuView   = PM_BuildMenu(host);
    [host addSubview:g_menuView];
    g_pauseButton.hidden = YES;

    // block the engine between two frames, letting UIKit run (same as the library and SDL's message boxes)
    while (!g_menuChoice) {
        @autoreleasepool {
            [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        }
    }

    switch (g_menuChoice) {
        case PMRestart:
            AllRSDK_Log("[pause] Restart Game: closing, the next start launches this game again");
            iOS_WriteRelaunchChoice(AllRSDK_DocumentsPath());
            PM_CloseApp();
            break;
        case PMLibrary:
            AllRSDK_Log("[pause] Back to Library: closing, the next start shows the library");
            iOS_ClearRelaunchChoice(AllRSDK_DocumentsPath());
            PM_CloseApp();
            break;
        default: break;
    }

    [g_menuView removeFromSuperview];
    g_menuView           = nil;
    g_menuNote           = nil;
    g_menuOpen           = false;
    g_pauseButton.hidden = NO;
    // SDL's queue is left alone: a finger that was held when the menu opened sends its SDL_FINGERUP now, and the engines
    // need it (touches on the menu itself never reached SDL)
    for (SDL_AudioDeviceID id : paused)
        SDL_PauseAudioDevice(id, 0);
    AllRSDK_Log("[pause] resumed");
}

extern "C" void AllRSDK_FrameHook(void)
{
    CFTimeInterval now = CACurrentMediaTime();
    if (now - g_lastCheck > 0.5) {
        g_lastCheck = now;
        @autoreleasepool {
            PM_EnsureButton();
        }
    }
    if (g_pauseRequested) {
        g_pauseRequested = false;
        @autoreleasepool {
            PM_RunMenu();
        }
    }
}
