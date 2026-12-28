// Game library of the All-RSDK iOS app: one launcher for every Retro Engine decompilation (v2, v3, v4, v4+, v5, v5U),
// shown before an engine starts. Started from the RSDKv3-iOSmodda library (ios-v1.3.0).
//
// Each game's engine is detected from its data (Data.bin = v2; Data.rsdk without a signature = v3, "RSDKvB" = v4,
// "RSDKv5" = v5/v5U) and can be overridden per game (game.json "engine"), e.g. RSDKv4 vs RSDKv4+ or RSDKv5 vs RSDKv5U.
// game.json "origins": "auto" | "on" | "off" tells RSDKv3 to run Sonic Origins data (GameType=1).
//
// Games live in Documents/Games/<Game Name>/, each with its own Data.rsdk (or Data folder), mods/ and saves/.
// A Data.rsdk at the top of Documents (setups from before the launcher) shows up as a game too.
//
// Per game, stored inside its folder:
//   game.json    {"name": "...", "settings": {"lastPlayed": <unix time>, "playCount": n}}  (unknown keys are kept)
//   icon.png     square icon       \
//   banner.png   wide card art      > optional; picked in the app from Photos or Files. Generated art is used when missing.
//   logo.png     logo over banner  /
//
// The UI is plain UIKit in its own UIWindow. iOS_RunGameLibrary() blocks SDL_main by spinning the main run loop
// (exactly what SDL's own UIKit message boxes do) until a game is picked, then hides the window and returns, and the
// engine boots with that game's folder. Going back to the library mid-game is not supported (the engine keeps global
// state for one data pack per process): close the app from the app switcher and open it again.
//
// Optional background music (LauncherMusic.mm) loops the audio file in Documents/Launcher while the library is up and is
// stopped and released before the engine starts.

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#if __has_include(<PhotosUI/PhotosUI.h>)
#import <PhotosUI/PhotosUI.h>
#define RL_HAS_PHPICKER 1
#else
#define RL_HAS_PHPICKER 0
#endif

#include <string>
#include <vector>

#include "Library.hpp"
#include "LauncherMusic.h"

#pragma clang diagnostic ignored "-Wdeprecated-declarations"

static NSString *const RLGamesFolder = @"Games";

typedef NS_ENUM(NSInteger, RLDataKind) {
    RLDataNone = 0,
    RLDataPack,      // Data.rsdk (any case)
    RLDataOtherPack, // a single other *.rsdk (renamed to Data.rsdk at launch)
    RLDataFolder,    // a loose Data folder
};

typedef NS_ENUM(NSInteger, RLArtKind) {
    RLArtIcon = 0,
    RLArtBanner,
    RLArtLogo,
};

static NSString *RLArtFile(RLArtKind kind)
{
    switch (kind) {
        case RLArtIcon: return @"icon.png";
        case RLArtBanner: return @"banner.png";
        default: return @"logo.png";
    }
}

static NSString *RLArtTitle(RLArtKind kind)
{
    switch (kind) {
        case RLArtIcon: return @"Icon";
        case RLArtBanner: return @"Banner";
        default: return @"Logo";
    }
}

static std::string RLStd(NSString *s) { return s ? std::string(s.UTF8String) : std::string(); }
static NSString *RLNS(const std::string &s) { return [NSString stringWithUTF8String:s.c_str()] ?: @""; }

static NSString *RLFindNoCase(NSString *dir, NSString *name) { return RLNS(iOS_FindNoCase(RLStd(dir), RLStd(name))); }

static BOOL RLIsDir(NSString *path)
{
    BOOL dir = NO;
    return [[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&dir] && dir;
}

static long long RLFileSize(NSString *path)
{
    NSDictionary *attr = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:nil];
    return attr ? [attr fileSize] : -1;
}

static NSString *RLByteString(long long bytes)
{
    if (bytes < 0)
        return @"";
    return [NSByteCountFormatter stringFromByteCount:bytes countStyle:NSByteCountFormatterCountStyleFile];
}

// ---------------------------------------------------------------------------------------------
// Retro theme: optional art from Documents/Launcher (nothing from SEGA is bundled in the app)
//   Launcher/background.jpg|png   library background
//   Launcher/title.png            title logo in the top bar
//   Launcher/Art/<key>/banner.jpg|png + logo.png   default card art, matched to games by name / engine
//     keys: origins retrosonic sonic1 sonic2 soniccd sonic3k nexus forever absolute mania
// A game's own banner.png / logo.png (picked in its settings) always wins.
// ---------------------------------------------------------------------------------------------

static NSString *RLDocsDir = nil;

static NSString *RLLauncherFile(NSString *sub, NSArray<NSString *> *names)
{
    if (!RLDocsDir.length)
        return nil;
    NSString *dir = [RLDocsDir stringByAppendingPathComponent:@"Launcher"];
    if (sub.length)
        dir = [dir stringByAppendingPathComponent:sub];
    for (NSString *n in names) {
        NSString *found = RLFindNoCase(dir, n);
        if (found.length)
            return [dir stringByAppendingPathComponent:found];
    }
    return nil;
}

static UIImage *RLLauncherImage(NSString *sub, NSString *base)
{
    static NSMutableDictionary<NSString *, id> *cache = nil;
    if (!cache)
        cache = [NSMutableDictionary dictionary];
    NSString *key = [NSString stringWithFormat:@"%@/%@", sub ?: @"", base];
    id hit        = cache[key];
    if (hit)
        return hit == [NSNull null] ? nil : hit;
    NSArray *names = @[ [base stringByAppendingString:@".png"], [base stringByAppendingString:@".jpg"], [base stringByAppendingString:@".jpeg"] ];
    NSString *path = RLLauncherFile(sub, names);
    UIImage *img   = path ? [UIImage imageWithContentsOfFile:path] : nil;
    cache[key]     = img ?: (id)[NSNull null];
    return img;
}

static BOOL RLHasWord(NSString *hay, NSString *word)
{
    NSString *pattern = [NSString stringWithFormat:@"(^|[^a-z0-9])%@($|[^a-z0-9])", word];
    return [hay rangeOfString:pattern options:NSRegularExpressionSearch].location != NSNotFound;
}

// Which theme art a game gets when it has none of its own
static NSString *RLThemeKey(NSString *name, NSString *dataName, NSString *folder, RLEngine engine, BOOL notMania)
{
    NSString *h = [[NSString stringWithFormat:@"%@ %@ %@", name ?: @"", folder ?: @"", dataName ?: @""] lowercaseString];
    if ([h containsString:@"origins"])
        return @"origins";
    if ([h containsString:@"retro sonic"] || [h containsString:@"retro-sonic"] || [h containsString:@"retrosonic"])
        return @"retrosonic";
    if ([h containsString:@"nexus"] || engine == RLEngineV2)
        return @"nexus";
    if ([h containsString:@"forever"])
        return @"forever";
    if ([h containsString:@"absolute"])
        return @"absolute";
    if ([h containsString:@"mania"] || ((engine == RLEngineV5 || engine == RLEngineV5U) && !notMania))
        return @"mania";
    if ((engine == RLEngineV5 || engine == RLEngineV5U) && notMania)
        return @"sonic3k"; // RSDKv5 data that isn't Mania: Sonic 3 & Knuckles from Sonic Origins
    if (RLHasWord(h, @"cd") || [h containsString:@"soniccd"] || engine == RLEngineV3)
        return @"soniccd";
    if ([h containsString:@"knuckles"] || [h containsString:@"s3k"] || [h containsString:@"s3&k"] || RLHasWord(h, @"3")
        || [h containsString:@"sonic3"] || [h containsString:@"sonic 3"])
        return @"sonic3k";
    if (RLHasWord(h, @"2") || [h containsString:@"sonic2"] || RLHasWord(h, @"s2"))
        return @"sonic2";
    if (engine == RLEngineV4 || engine == RLEngineV4Plus || [h containsString:@"sonic"])
        return @"sonic1";
    return nil;
}

// A game inside a group (e.g. Sonic Origins): its own key from its folder / pack name, without the group's "origins"
static NSString *RLStripOrigins(NSString *s)
{
    if (!s.length)
        return s ?: @"";
    NSString *out = [s stringByReplacingOccurrencesOfString:@"sonic origins" withString:@" " options:NSCaseInsensitiveSearch range:NSMakeRange(0, s.length)];
    return [out stringByReplacingOccurrencesOfString:@"origins" withString:@" " options:NSCaseInsensitiveSearch range:NSMakeRange(0, out.length)];
}

static NSString *RLGroupTitleForKey(NSString *key)
{
    if ([key isEqualToString:@"sonic1"])
        return @"Sonic the Hedgehog";
    if ([key isEqualToString:@"sonic2"])
        return @"Sonic the Hedgehog 2";
    if ([key isEqualToString:@"soniccd"])
        return @"Sonic CD";
    if ([key isEqualToString:@"sonic3k"])
        return @"Sonic 3 & Knuckles";
    return nil;
}

static NSInteger RLGroupOrder(NSString *key)
{
    NSArray *order = @[ @"sonic1", @"sonic2", @"soniccd", @"sonic3k" ];
    NSUInteger i   = key ? [order indexOfObject:key] : NSNotFound;
    return i == NSNotFound ? 100 : (NSInteger)i;
}

// ---------------------------------------------------------------------------------------------
// generated default art
// ---------------------------------------------------------------------------------------------

static uint32_t RLHash(NSString *s)
{
    uint32_t h = 2166136261u;
    for (NSUInteger i = 0; i < s.length; ++i) {
        h ^= [s characterAtIndex:i];
        h *= 16777619u;
    }
    return h;
}

static UIColor *RLColor(NSString *seed, CGFloat shift, CGFloat sat, CGFloat bri)
{
    CGFloat hue = (CGFloat)(RLHash(seed) % 360) / 360.0 + shift;
    hue -= floor(hue);
    return [UIColor colorWithHue:hue saturation:sat brightness:bri alpha:1.0];
}

static NSString *RLInitials(NSString *name)
{
    NSMutableString *out = [NSMutableString string];
    for (NSString *word in [name componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]) {
        if (!word.length)
            continue;
        NSRange r = [word rangeOfComposedCharacterSequenceAtIndex:0];
        [out appendString:[[word substringWithRange:r] uppercaseString]];
        if (out.length >= 2)
            break;
    }
    return out.length ? out : @"?";
}

static void RLFillGradient(CGContextRef ctx, CGRect rect, UIColor *a, UIColor *b, CGPoint from, CGPoint to)
{
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    NSArray *colors       = @[ (__bridge id)a.CGColor, (__bridge id)b.CGColor ];
    CGFloat locs[]        = { 0.0, 1.0 };
    CGGradientRef grad    = CGGradientCreateWithColors(space, (__bridge CFArrayRef)colors, locs);
    CGContextSaveGState(ctx);
    CGContextClipToRect(ctx, rect);
    CGContextDrawLinearGradient(ctx, grad, from, to, kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
    CGContextRestoreGState(ctx);
    CGGradientRelease(grad);
    CGColorSpaceRelease(space);
}

static UIImage *RLDefaultBanner(NSString *seed)
{
    CGSize size                           = CGSizeMake(640, 360);
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale                          = 1;
    UIGraphicsImageRenderer *r            = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    return [r imageWithActions:^(UIGraphicsImageRendererContext *c) {
        CGContextRef ctx = c.CGContext;
        CGRect rect      = CGRectMake(0, 0, size.width, size.height);
        RLFillGradient(ctx, rect, RLColor(seed, 0.0, 0.75, 0.55), RLColor(seed, 0.12, 0.85, 0.22), CGPointZero,
                       CGPointMake(size.width, size.height));
        // rings and speed stripes, seeded by the name so every game looks different
        uint32_t h = RLHash(seed);
        CGContextSetLineWidth(ctx, 18);
        for (int i = 0; i < 4; ++i) {
            CGFloat radius = 60 + ((h >> (i * 5)) % 140);
            CGFloat x      = (CGFloat)((h >> (i * 3)) % 640);
            CGFloat y      = (CGFloat)((h >> (i * 4 + 2)) % 360);
            CGContextSetStrokeColorWithColor(ctx, [[UIColor whiteColor] colorWithAlphaComponent:0.06 + 0.03 * i].CGColor);
            CGContextStrokeEllipseInRect(ctx, CGRectMake(x - radius, y - radius, radius * 2, radius * 2));
        }
        CGContextSetFillColorWithColor(ctx, [[UIColor whiteColor] colorWithAlphaComponent:0.07].CGColor);
        for (int i = 0; i < 6; ++i) {
            CGFloat y = 40 + i * 52 + (h % 20);
            CGFloat w = 140 + ((h >> i) % 260);
            CGContextFillRect(ctx, CGRectMake(size.width - w - (i * 37 % 90), y, w, 6));
        }
    }];
}

static UIImage *RLDefaultIcon(NSString *seed, NSString *name)
{
    CGSize size                           = CGSizeMake(256, 256);
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale                          = 1;
    UIGraphicsImageRenderer *r            = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    return [r imageWithActions:^(UIGraphicsImageRendererContext *c) {
        CGRect rect = CGRectMake(0, 0, size.width, size.height);
        RLFillGradient(c.CGContext, rect, RLColor(seed, 0.05, 0.8, 0.85), RLColor(seed, -0.08, 0.9, 0.45), CGPointMake(0, 0),
                       CGPointMake(0, size.height));
        NSString *text           = RLInitials(name);
        NSMutableParagraphStyle *p = [[NSMutableParagraphStyle alloc] init];
        p.alignment              = NSTextAlignmentCenter;
        NSDictionary *attrs      = @{
            NSFontAttributeName : [UIFont systemFontOfSize:(text.length > 1 ? 108 : 140) weight:UIFontWeightHeavy],
            NSForegroundColorAttributeName : [UIColor whiteColor],
            NSParagraphStyleAttributeName : p,
        };
        CGSize ts = [text sizeWithAttributes:attrs];
        [text drawInRect:CGRectMake(0, (size.height - ts.height) / 2, size.width, ts.height) withAttributes:attrs];
    }];
}

// Resizes (and for icons, center-crops to a square) a picked image, baking in its orientation.
static UIImage *RLPrepareImage(UIImage *img, RLArtKind kind)
{
    if (!img)
        return nil;
    CGSize src    = img.size;
    CGFloat maxSide = kind == RLArtIcon ? 512 : (kind == RLArtBanner ? 1280 : 1024);
    CGRect crop   = CGRectMake(0, 0, src.width, src.height);
    if (kind == RLArtIcon) {
        CGFloat side = MIN(src.width, src.height);
        crop         = CGRectMake((src.width - side) / 2, (src.height - side) / 2, side, side);
    }
    CGFloat scale = MIN(1.0, maxSide / MAX(crop.size.width, crop.size.height));
    CGSize out    = CGSizeMake(floor(crop.size.width * scale), floor(crop.size.height * scale));
    if (out.width < 1 || out.height < 1)
        return nil;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale                          = 1;
    format.opaque                         = kind != RLArtLogo;
    UIGraphicsImageRenderer *r            = [[UIGraphicsImageRenderer alloc] initWithSize:out format:format];
    return [r imageWithActions:^(UIGraphicsImageRendererContext *c) {
        [img drawInRect:CGRectMake(-crop.origin.x * scale, -crop.origin.y * scale, src.width * scale, src.height * scale)];
    }];
}

// ---------------------------------------------------------------------------------------------
// game model
// ---------------------------------------------------------------------------------------------

@interface RLGame : NSObject
@property (nonatomic, copy) NSString *dir;
@property (nonatomic, copy) NSString *folderName;
@property (nonatomic) BOOL isRoot;
@property (nonatomic, strong) NSMutableDictionary *json;
@property (nonatomic) RLDataKind dataKind;
@property (nonatomic, copy) NSString *dataName;
@property (nonatomic) long long dataSize;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, UIImage *> *artCache;
@property (nonatomic, copy) NSString *name; // game.json name, or the default name
@property (nonatomic, readonly) NSString *defaultName;
@property (nonatomic, readonly) NSMutableDictionary *settings;
@property (nonatomic, readonly) double lastPlayed;
@property (nonatomic, readonly) NSInteger playCount;
@property (nonatomic, readonly) NSString *modsDir;
@property (nonatomic, readonly) NSString *savesDir;
@property (nonatomic, readonly) NSString *relativeDir;
@property (nonatomic, readonly) NSString *dataDescription;
@property (nonatomic) RLDataInfo detected;
// one game of a group (a sub folder of e.g. Games/Sonic Origins): art and default name come from its own folder / pack
@property (nonatomic) BOOL groupMember;
@property (nonatomic, readonly) NSString *themeKey;
// engine: game.json "engine" override, else the detected one
@property (nonatomic, readonly) RLEngine engine;
@property (nonatomic, readonly) BOOL engineOverridden;
- (void)setEngineOverride:(RLEngine)engine; // RLEngineUnknown = automatic
// -1 auto, 0 original release, 1 Origins data
@property (nonatomic, readonly) int originsMode;
@property (nonatomic, readonly) int originsEffective;
- (void)setOriginsMode:(int)mode;
+ (instancetype)gameAt:(NSString *)dir root:(BOOL)isRoot;
- (void)saveJSON;
- (void)markPlayed;
- (void)refreshData;
- (std::vector<IOSMod>)mods;
- (BOOL)hasCustomArt:(RLArtKind)kind;
- (UIImage *)art:(RLArtKind)kind;
- (UIImage *)shownLogo;
// A collection (e.g. Sonic Origins): no Data.rsdk of its own, but several .rsdk packs and/or sub folders that hold one.
// Each item: @{ @"title": ..., @"pack": file name at the top (or nil), @"dir": sub folder name (or nil) }
- (NSArray<NSDictionary *> *)collectionItems;
- (RLGame *)gameForCollectionItem:(NSDictionary *)item error:(NSString **)error;
// Every game of the group as its own RLGame (top-level packs are moved into their own sub folders first), in the order
// Sonic 1, Sonic 2, Sonic CD, Sonic 3 & K, then the rest by name. *error gets the first item that couldn't be set up.
- (NSArray<RLGame *> *)groupGames:(NSString **)error;
- (BOOL)setArt:(UIImage *)image kind:(RLArtKind)kind;
// Delete Game. A Games/<name> game: removes that whole folder (data, saves, mods, settings, art).
// The top-level Documents game: removes only its data pack (Data.rsdk / the lone .rsdk / Data folder); its saves,
// settings and mods at the top of Documents stay. Returns NO with a reason when nothing was deleted.
- (BOOL)deleteFromDisk:(NSString **)error;
- (NSString *)deleteWarning;
- (NSString *)engineDescription;
@end

@implementation RLGame

+ (instancetype)gameAt:(NSString *)dir root:(BOOL)isRoot
{
    RLGame *g    = [[RLGame alloc] init];
    g.dir        = dir;
    g.isRoot     = isRoot;
    g.folderName = isRoot ? @"" : dir.lastPathComponent;
    g.artCache   = [NSMutableDictionary dictionary];
    [g loadJSON];
    [g refreshData];
    return g;
}

- (NSString *)jsonPath { return [self.dir stringByAppendingPathComponent:@"game.json"]; }

- (void)loadJSON
{
    NSData *data = [NSData dataWithContentsOfFile:self.jsonPath];
    id obj       = data ? [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:nil] : nil;
    self.json    = [obj isKindOfClass:[NSMutableDictionary class]] ? obj : [NSMutableDictionary dictionary];
    if (![self.json[@"settings"] isKindOfClass:[NSMutableDictionary class]])
        self.json[@"settings"] = [NSMutableDictionary dictionary];
}

- (void)saveJSON
{
    NSData *data = [NSJSONSerialization dataWithJSONObject:self.json options:NSJSONWritingPrettyPrinted error:nil];
    [data writeToFile:self.jsonPath atomically:YES];
}

- (NSMutableDictionary *)settings { return self.json[@"settings"]; }

- (NSString *)defaultName { return self.isRoot ? @"Top-level game" : self.folderName; }

- (NSString *)name
{
    NSString *n = self.json[@"name"];
    if ([n isKindOfClass:[NSString class]]) {
        n = [n stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (n.length)
            return n;
    }
    return self.defaultName;
}

- (void)setName:(NSString *)name
{
    name = [name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (name.length)
        self.json[@"name"] = name;
    else
        [self.json removeObjectForKey:@"name"];
    [self.artCache removeAllObjects]; // default art follows the name
    [self saveJSON];
}

- (double)lastPlayed
{
    id v = self.settings[@"lastPlayed"];
    return [v respondsToSelector:@selector(doubleValue)] ? [v doubleValue] : 0;
}

- (NSInteger)playCount
{
    id v = self.settings[@"playCount"];
    return [v respondsToSelector:@selector(integerValue)] ? [v integerValue] : 0;
}

- (void)markPlayed
{
    self.settings[@"lastPlayed"] = @((long long)[[NSDate date] timeIntervalSince1970]);
    self.settings[@"playCount"]  = @(self.playCount + 1);
    [self saveJSON];
}

- (NSString *)modsDir { return [self.dir stringByAppendingPathComponent:@"mods"]; }
- (NSString *)savesDir { return self.isRoot ? self.dir : [self.dir stringByAppendingPathComponent:@"saves"]; }

- (NSString *)relativeDir
{
    return self.isRoot ? @"On My iPhone > All RSDK" : [NSString stringWithFormat:@"On My iPhone > All RSDK > Games > %@", self.folderName];
}

- (RLEngine)engine
{
    id v       = self.json[@"engine"];
    RLEngine e = [v isKindOfClass:[NSString class]] ? RL_EngineFromKey(RLStd(v)) : RLEngineUnknown;
    return e != RLEngineUnknown ? e : self.detected.engine;
}

- (BOOL)engineOverridden
{
    id v = self.json[@"engine"];
    return [v isKindOfClass:[NSString class]] && RL_EngineFromKey(RLStd(v)) != RLEngineUnknown;
}

- (void)setEngineOverride:(RLEngine)engine
{
    if (engine == RLEngineUnknown)
        [self.json removeObjectForKey:@"engine"];
    else
        self.json[@"engine"] = RLNS(RL_EngineKey(engine));
    [self saveJSON];
}

- (int)originsMode
{
    id v = self.json[@"origins"];
    if ([v isKindOfClass:[NSString class]]) {
        if ([v isEqualToString:@"on"])
            return 1;
        if ([v isEqualToString:@"off"])
            return 0;
    }
    return -1;
}

// what the engine is told: auto + a name that says Origins -> Origins (RSDKv3 needs GameType=1 for Origins data)
- (int)originsEffective
{
    int m = self.originsMode;
    if (m < 0 && self.detected.originsGuess && self.engine == RLEngineV3)
        return 1;
    return m;
}

- (void)setOriginsMode:(int)mode
{
    self.json[@"origins"] = mode < 0 ? @"auto" : (mode ? @"on" : @"off");
    [self saveJSON];
}

- (void)refreshData
{
    // a Data.rsdk.xmf / Data.bin.xmf copied in from an Android APK: drop the .xmf so the engines find it
    for (NSString *item in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:self.dir error:nil]) {
        if ([item.pathExtension caseInsensitiveCompare:@"xmf"] != NSOrderedSame)
            continue;
        NSString *inner = item.stringByDeletingPathExtension;
        if (!inner.pathExtension.length)
            inner = [inner stringByAppendingPathExtension:@"rsdk"];
        NSString *to = [self.dir stringByAppendingPathComponent:inner];
        if (![[NSFileManager defaultManager] fileExistsAtPath:to])
            [[NSFileManager defaultManager] moveItemAtPath:[self.dir stringByAppendingPathComponent:item] toPath:to error:nil];
    }
    self.dataKind = RLDataNone;
    self.dataName = @"";
    self.dataSize = -1;
    self.detected = RL_DetectData(RLStd(self.dir));
    NSString *bin = RLFindNoCase(self.dir, @"Data.bin");
    if (bin.length && !RLFindNoCase(self.dir, @"Data.rsdk").length) {
        self.dataKind = RLDataPack;
        self.dataName = bin;
        self.dataSize = RLFileSize([self.dir stringByAppendingPathComponent:bin]);
        return;
    }

    NSString *pack = RLFindNoCase(self.dir, @"Data.rsdk");
    if (pack.length) {
        self.dataKind = RLDataPack;
        self.dataName = pack;
        self.dataSize = RLFileSize([self.dir stringByAppendingPathComponent:pack]);
        return;
    }
    NSMutableArray *packs = [NSMutableArray array];
    for (NSString *item in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:self.dir error:nil])
        if ([item.pathExtension caseInsensitiveCompare:@"rsdk"] == NSOrderedSame)
            [packs addObject:item];
    if (packs.count == 1) {
        self.dataKind = RLDataOtherPack;
        self.dataName = packs[0];
        self.dataSize = RLFileSize([self.dir stringByAppendingPathComponent:packs[0]]);
        return;
    }
    NSString *folder = RLFindNoCase(self.dir, @"Data");
    if (folder.length && RLIsDir([self.dir stringByAppendingPathComponent:folder])) {
        self.dataKind = RLDataFolder;
        self.dataName = folder;
    }
}

- (NSString *)dataDescription
{
    switch (self.dataKind) {
        case RLDataPack: return [NSString stringWithFormat:@"%@ · %@", self.dataName, RLByteString(self.dataSize)];
        case RLDataOtherPack: return [NSString stringWithFormat:@"%@ (used as Data.rsdk) · %@", self.dataName, RLByteString(self.dataSize)];
        case RLDataFolder: return @"Data folder";
        default: return @"No game data yet";
    }
}

- (std::vector<IOSMod>)mods { return iOS_ScanMods(RLStd(self.modsDir)); }

- (NSString *)artPath:(RLArtKind)kind { return [self.dir stringByAppendingPathComponent:RLArtFile(kind)]; }

- (BOOL)hasCustomArt:(RLArtKind)kind { return [[NSFileManager defaultManager] fileExistsAtPath:[self artPath:kind]]; }

// Custom art if set, otherwise generated (the logo has no generated version: the name is drawn instead)
- (UIImage *)art:(RLArtKind)kind
{
    UIImage *img = self.artCache[@(kind)];
    if (img)
        return img;
    if ([self hasCustomArt:kind])
        img = [UIImage imageWithContentsOfFile:[self artPath:kind]];
    if (!img && kind != RLArtIcon)
        img = [self themeArt:kind];
    if (!img && kind == RLArtIcon)
        img = RLDefaultIcon(self.name, self.name);
    if (!img && kind == RLArtBanner)
        img = RLDefaultBanner(self.name);
    if (img)
        self.artCache[@(kind)] = img;
    return img;
}

- (NSArray<NSDictionary *> *)collectionItems
{
    if (self.dataKind != RLDataNone || self.isRoot)
        return @[];
    NSMutableArray *items = [NSMutableArray array];
    NSFileManager *fm     = [NSFileManager defaultManager];
    NSArray *list = [[fm contentsOfDirectoryAtPath:self.dir error:nil] sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
    NSMutableArray *packs = [NSMutableArray array];
    for (NSString *item in list) {
        if ([item hasPrefix:@"."])
            continue;
        NSString *path = [self.dir stringByAppendingPathComponent:item];
        if ([item.pathExtension caseInsensitiveCompare:@"rsdk"] == NSOrderedSame && !RLIsDir(path))
            [packs addObject:item];
        else if (RLIsDir(path) && ![item.lowercaseString isEqualToString:@"mods"] && ![item.lowercaseString isEqualToString:@"saves"]
                 && (RLFindNoCase(path, @"Data.rsdk").length || RLFindNoCase(path, @"Data.bin").length))
            [items addObject:@{ @"title" : item, @"dir" : item }];
    }
    if (packs.count >= 2)
        for (NSString *pk in packs)
            [items addObject:@{ @"title" : pk.stringByDeletingPathExtension, @"pack" : pk }];
    return items;
}

// A top-level pack is moved once into its own sub folder (<name>/Data.rsdk) so it gets its own saves and settings.
- (RLGame *)gameForCollectionItem:(NSDictionary *)item error:(NSString **)error
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *subName = item[@"dir"];
    if (!subName) {
        NSString *pack = item[@"pack"];
        subName        = pack.stringByDeletingPathExtension;
        NSString *sub  = [self.dir stringByAppendingPathComponent:subName];
        NSError *err   = nil;
        if (RLIsDir(sub) && RLFindNoCase(sub, @"Data.rsdk").length) {
            if (error)
                *error = [NSString stringWithFormat:@"%@ already has a Data.rsdk. Remove one of them in the Files app.", subName];
            return nil;
        }
        if (![fm createDirectoryAtPath:sub withIntermediateDirectories:YES attributes:nil error:&err]
            || ![fm moveItemAtPath:[self.dir stringByAppendingPathComponent:pack] toPath:[sub stringByAppendingPathComponent:@"Data.rsdk"] error:&err]) {
            if (error)
                *error = err.localizedDescription ?: @"Couldn't set up that game.";
            return nil;
        }
    }
    RLGame *g     = [RLGame gameAt:[self.dir stringByAppendingPathComponent:subName] root:NO];
    g.groupMember = YES;
    // default name: the game's title when the folder / pack says which game it is (Sonic1u -> Sonic the Hedgehog),
    // replacing the "<group> · <folder>" name earlier versions gave it
    id oldName    = g.json[@"name"];
    BOOL autoName = ![oldName isKindOfClass:[NSString class]]
                    || [oldName isEqualToString:[NSString stringWithFormat:@"%@ · %@", self.name, subName]];
    if (autoName) {
        NSString *pretty = RLGroupTitleForKey(RLThemeKey(RLStripOrigins(subName), RLStripOrigins(g.dataName), @"", g.engine, g.detected.notMania));
        g.name           = pretty ?: subName;
    }
    // RSDKv3 needs to be told it's running Origins data (Sonic CD)
    if (g.originsMode < 0 && g.engine == RLEngineV3)
        [g setOriginsMode:1];
    return g;
}

- (NSString *)themeKey
{
    if (self.groupMember)
        return RLThemeKey(RLStripOrigins(self.name), RLStripOrigins(self.dataName), RLStripOrigins(self.folderName), self.engine,
                          self.detected.notMania);
    return RLThemeKey(self.name, self.dataName, self.folderName, self.engine, self.detected.notMania);
}

- (NSArray<RLGame *> *)groupGames:(NSString **)error
{
    NSMutableArray<RLGame *> *games = [NSMutableArray array];
    for (NSDictionary *item in self.collectionItems) {
        NSString *err = nil;
        RLGame *g     = [self gameForCollectionItem:item error:&err];
        if (g)
            [games addObject:g];
        else if (error && !*error)
            *error = err;
    }
    [games sortUsingComparator:^NSComparisonResult(RLGame *a, RLGame *b) {
        NSInteger oa = RLGroupOrder(a.themeKey), ob = RLGroupOrder(b.themeKey);
        if (oa != ob)
            return oa < ob ? NSOrderedAscending : NSOrderedDescending;
        return [a.name localizedCaseInsensitiveCompare:b.name];
    }];
    return games;
}

- (UIImage *)themeArt:(RLArtKind)kind
{
    NSString *key = self.themeKey;
    if (!key)
        return nil;
    return RLLauncherImage([@"Art" stringByAppendingPathComponent:key], kind == RLArtLogo ? @"logo" : @"banner");
}

// a logo to show: the game's own, else the theme's
- (UIImage *)shownLogo
{
    if ([self hasCustomArt:RLArtLogo])
        return [self art:RLArtLogo];
    return [self themeArt:RLArtLogo];
}

- (BOOL)setArt:(UIImage *)image kind:(RLArtKind)kind
{
    [self.artCache removeObjectForKey:@(kind)];
    if (!image) {
        [[NSFileManager defaultManager] removeItemAtPath:[self artPath:kind] error:nil];
        return YES;
    }
    UIImage *prepared = RLPrepareImage(image, kind);
    NSData *png       = prepared ? UIImagePNGRepresentation(prepared) : nil;
    return png && [png writeToFile:[self artPath:kind] atomically:YES];
}

- (NSString *)engineDescription
{
    RLEngine e  = self.engine;
    NSString *t = RLNS(RL_EngineTitle(e));
    if (e == RLEngineUnknown)
        return self.dataKind == RLDataNone ? @"Add game data first" : @"Unknown - pick one";
    if (!RL_EngineIncluded(e))
        t = [t stringByAppendingString:@" (not in this build)"];
    return self.engineOverridden ? t : [t stringByAppendingString:@" · auto"];
}

- (NSString *)deleteWarning
{
    if (self.isRoot)
        return [NSString stringWithFormat:@"This deletes the game data (%@) at the top of the All RSDK folder, so this game leaves the library.\n\n"
                                          @"Its saves, settings.ini and mods folder at the top level are kept. This can't be undone.",
                                          self.dataName.length ? self.dataName : @"Data.rsdk"];
    return [NSString stringWithFormat:@"This deletes the whole folder Games/%@ from your iPhone: its game data (%@), saves, mods, "
                                      @"settings and custom art (icon, banner, logo).\n\nThis can't be undone. Copy anything you want to keep "
                                      @"out of the folder with the Files app first.",
                                      self.folderName, self.dataName.length ? self.dataName : @"none"];
}

- (BOOL)deleteFromDisk:(NSString **)error
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSError *err      = nil;
    if (self.isRoot) {
        [self refreshData];
        if (self.dataKind == RLDataNone || !self.dataName.length) {
            if (error)
                *error = @"There is no game data at the top level to delete.";
            return NO;
        }
        NSString *target = [self.dir stringByAppendingPathComponent:self.dataName];
        if (![fm removeItemAtPath:target error:&err]) {
            if (error)
                *error = err.localizedDescription ?: @"Couldn't delete the game data.";
            return NO;
        }
        [self refreshData];
        return YES;
    }

    // only ever a direct child of Documents/Games
    NSString *dir      = self.dir.stringByStandardizingPath;
    NSString *gamesDir = [[self.dir stringByDeletingLastPathComponent] stringByStandardizingPath];
    if (!self.folderName.length || [self.folderName hasPrefix:@"."] || ![gamesDir.lastPathComponent isEqualToString:RLGamesFolder]
        || ![dir.lastPathComponent isEqualToString:self.folderName]) {
        if (error)
            *error = @"This folder isn't inside Games, so it wasn't deleted.";
        return NO;
    }
    if (![fm removeItemAtPath:dir error:&err]) {
        if (error)
            *error = err.localizedDescription ?: @"Couldn't delete the game's folder.";
        return NO;
    }
    return YES;
}

@end

// ---------------------------------------------------------------------------------------------
// library settings: Documents/Launcher/library.json
//   {"sort": "recent" | "name" | "custom", "order": ["<folder>", ...], "badges": true}
// ---------------------------------------------------------------------------------------------

static NSString *const RLRootKey = @"@top-level";

static NSString *RLPrefsPath(NSString *docs) { return [[docs stringByAppendingPathComponent:@"Launcher"] stringByAppendingPathComponent:@"library.json"]; }

static NSMutableDictionary *RLLoadPrefs(NSString *docs)
{
    NSData *data = [NSData dataWithContentsOfFile:RLPrefsPath(docs)];
    id obj       = data ? [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:nil] : nil;
    return [obj isKindOfClass:[NSMutableDictionary class]] ? obj : [NSMutableDictionary dictionary];
}

static void RLSavePrefs(NSString *docs, NSDictionary *prefs)
{
    [[NSFileManager defaultManager] createDirectoryAtPath:[docs stringByAppendingPathComponent:@"Launcher"] withIntermediateDirectories:YES attributes:nil error:nil];
    NSData *data = [NSJSONSerialization dataWithJSONObject:prefs options:NSJSONWritingPrettyPrinted error:nil];
    [data writeToFile:RLPrefsPath(docs) atomically:YES];
}

static NSString *RLSortMode(NSString *docs)
{
    id v = RLLoadPrefs(docs)[@"sort"];
    return [v isKindOfClass:[NSString class]] && ([v isEqualToString:@"name"] || [v isEqualToString:@"custom"]) ? v : @"recent";
}

static BOOL RLShowBadges(void)
{
    if (!RLDocsDir.length)
        return YES;
    id v = RLLoadPrefs(RLDocsDir)[@"badges"];
    return [v isKindOfClass:[NSNumber class]] ? [v boolValue] : YES;
}

// Every game: Documents/Games/* folders plus the top-level Documents game when it has data
static NSArray<RLGame *> *RLScanGames(NSString *docs)
{
    NSMutableArray<RLGame *> *games = [NSMutableArray array];
    NSString *gamesDir             = [docs stringByAppendingPathComponent:RLGamesFolder];
    [[NSFileManager defaultManager] createDirectoryAtPath:gamesDir withIntermediateDirectories:YES attributes:nil error:nil];

    RLGame *root = [RLGame gameAt:docs root:YES];
    if (root.dataKind != RLDataNone)
        [games addObject:root];

    for (NSString *item in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:gamesDir error:nil]) {
        if ([item hasPrefix:@"."])
            continue;
        NSString *path = [gamesDir stringByAppendingPathComponent:item];
        if (RLIsDir(path))
            [games addObject:[RLGame gameAt:path root:NO]];
    }

    NSString *mode = RLSortMode(docs);
    NSArray *order = RLLoadPrefs(docs)[@"order"];
    if (![order isKindOfClass:[NSArray class]])
        order = @[];
    [games sortUsingComparator:^NSComparisonResult(RLGame *a, RLGame *b) {
        if ([mode isEqualToString:@"custom"]) {
            NSUInteger ia = [order indexOfObject:a.isRoot ? RLRootKey : a.folderName];
            NSUInteger ib = [order indexOfObject:b.isRoot ? RLRootKey : b.folderName];
            if (ia != ib) // games not in the list yet go last
                return ia < ib ? NSOrderedAscending : NSOrderedDescending;
        }
        else if ([mode isEqualToString:@"recent"] && a.lastPlayed != b.lastPlayed)
            return a.lastPlayed > b.lastPlayed ? NSOrderedAscending : NSOrderedDescending;
        return [a.name localizedCaseInsensitiveCompare:b.name];
    }];
    return games;
}

// ---------------------------------------------------------------------------------------------
// card view (library cells and the preview in a game's settings)
// ---------------------------------------------------------------------------------------------

@interface RLCardView : UIView
@property (nonatomic, strong) UIImageView *bannerView;
@property (nonatomic, strong) CAGradientLayer *shade;
@property (nonatomic, strong) UIImageView *logoView;
@property (nonatomic, strong) UILabel *bigTitle;
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *subLabel;
@property (nonatomic, strong) UILabel *badge;
@property (nonatomic, strong) UIImageView *originsView;
@property (nonatomic, strong) UIImageView *chevronView;
@property (nonatomic) BOOL compactRow; // library rows: wide banner, logo left, chevron right
- (void)showGame:(RLGame *)game;
@end

@implementation RLCardView

- (instancetype)initWithFrame:(CGRect)frame
{
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor     = [UIColor colorWithWhite:0.12 alpha:1];
        self.layer.cornerRadius  = 14;
        self.layer.masksToBounds = YES;

        _bannerView               = [[UIImageView alloc] init];
        _bannerView.contentMode   = UIViewContentModeScaleAspectFill;
        _bannerView.clipsToBounds = YES;
        [self addSubview:_bannerView];

        _shade        = [CAGradientLayer layer];
        _shade.colors = @[ (id)[UIColor colorWithWhite:0 alpha:0].CGColor, (id)[UIColor colorWithWhite:0 alpha:0.85].CGColor ];
        _shade.locations = @[ @0.35, @1.0 ];
        [self.layer addSublayer:_shade];

        _originsView             = [[UIImageView alloc] init];
        _originsView.contentMode = UIViewContentModeScaleAspectFit;
        _originsView.hidden      = YES;
        [self addSubview:_originsView];

        UIImageSymbolConfiguration *cc = [UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightHeavy];
        _chevronView                   = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right" withConfiguration:cc]];
        _chevronView.tintColor         = [UIColor blackColor];
        _chevronView.backgroundColor   = [UIColor colorWithWhite:1 alpha:0.92];
        _chevronView.contentMode       = UIViewContentModeCenter;
        _chevronView.layer.masksToBounds = YES;
        _chevronView.hidden            = YES;
        [self addSubview:_chevronView];

        _logoView             = [[UIImageView alloc] init];
        _logoView.contentMode = UIViewContentModeScaleAspectFit;
        [self addSubview:_logoView];

        _bigTitle                           = [[UILabel alloc] init];
        _bigTitle.font                      = [UIFont systemFontOfSize:26 weight:UIFontWeightHeavy];
        _bigTitle.textColor                 = [UIColor whiteColor];
        _bigTitle.textAlignment             = NSTextAlignmentCenter;
        _bigTitle.numberOfLines             = 2;
        _bigTitle.adjustsFontSizeToFitWidth = YES;
        _bigTitle.minimumScaleFactor        = 0.5;
        _bigTitle.layer.shadowColor         = [UIColor blackColor].CGColor;
        _bigTitle.layer.shadowOpacity       = 0.6;
        _bigTitle.layer.shadowRadius        = 4;
        _bigTitle.layer.shadowOffset        = CGSizeMake(0, 2);
        [self addSubview:_bigTitle];

        _iconView                    = [[UIImageView alloc] init];
        _iconView.contentMode        = UIViewContentModeScaleAspectFill;
        _iconView.clipsToBounds      = YES;
        _iconView.layer.cornerRadius = 9;
        _iconView.layer.borderWidth  = 1;
        _iconView.layer.borderColor  = [UIColor colorWithWhite:1 alpha:0.25].CGColor;
        [self addSubview:_iconView];

        _nameLabel           = [[UILabel alloc] init];
        _nameLabel.font      = [UIFont systemFontOfSize:16 weight:UIFontWeightBold];
        _nameLabel.textColor = [UIColor whiteColor];
        [self addSubview:_nameLabel];

        _subLabel           = [[UILabel alloc] init];
        _subLabel.font      = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
        _subLabel.textColor = [UIColor colorWithWhite:1 alpha:0.7];
        [self addSubview:_subLabel];

        // engine badge (top left): v2 / v3 / v4 / v4+ / v5 / v5U
        _badge                     = [[UILabel alloc] init];
        _badge.font                = [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightHeavy];
        _badge.textColor           = [UIColor whiteColor];
        _badge.textAlignment       = NSTextAlignmentCenter;
        _badge.layer.cornerRadius  = 7;
        _badge.layer.masksToBounds = YES;
        [self addSubview:_badge];
    }
    return self;
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    CGRect b             = self.bounds;
    self.bannerView.frame = b;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.shade.frame = b;
    [CATransaction commit];

    if (self.compactRow) {
        [self layoutRow];
        return;
    }
    self.chevronView.hidden = YES;
    CGFloat pad      = 12;
    CGFloat icon     = MIN(48, b.size.height * 0.28);
    self.iconView.frame = CGRectMake(pad, b.size.height - pad - icon, icon, icon);
    CGFloat textX    = pad + icon + 10;
    CGFloat textW    = b.size.width - textX - pad;
    self.nameLabel.frame = CGRectMake(textX, CGRectGetMinY(self.iconView.frame) + 2, textW, 22);
    self.subLabel.frame  = CGRectMake(textX, CGRectGetMaxY(self.nameLabel.frame), textW, 18);

    CGFloat top    = 30; // leaves room for the ... button
    CGFloat bottom = CGRectGetMinY(self.iconView.frame) - 6;
    CGRect area    = CGRectMake(b.size.width * 0.12, top, b.size.width * 0.76, MAX(20, bottom - top));
    self.logoView.frame = area;
    self.bigTitle.frame = area;
    CGSize bs        = [self.badge.text ?: @"" sizeWithAttributes:@{ NSFontAttributeName : self.badge.font }];
    self.badge.frame = CGRectMake(10, 9, ceil(bs.width) + 14, 20);
}

// Library row: the banner fills the row, the logo sits on the left over a soft fade, a round chevron on the right
- (void)layoutRow
{
    CGRect b = self.bounds;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.shade.frame      = b;
    self.shade.startPoint = CGPointMake(0, 0.5);
    self.shade.endPoint   = CGPointMake(1, 0.5);
    self.shade.colors     = @[ (id)[UIColor colorWithWhite:0 alpha:0.7].CGColor, (id)[UIColor colorWithWhite:0 alpha:0].CGColor ];
    self.shade.locations  = @[ @0.0, @0.55 ];
    [CATransaction commit];

    CGFloat h    = b.size.height;
    CGFloat pad  = MAX(10, h * 0.1);
    CGFloat chev = MIN(40, h * 0.34);
    self.chevronView.hidden             = NO;
    self.chevronView.frame              = CGRectMake(b.size.width - pad - chev, (h - chev) / 2, chev, chev);
    self.chevronView.layer.cornerRadius = chev / 2;

    self.iconView.hidden  = YES;
    self.nameLabel.hidden = YES;
    CGRect area = CGRectMake(pad, pad + 16, b.size.width * 0.4, h - pad * 2 - 34);
    self.logoView.frame = area;
    self.bigTitle.frame = area;
    self.bigTitle.textAlignment = NSTextAlignmentLeft;
    self.logoView.contentMode   = UIViewContentModeScaleAspectFit;
    self.subLabel.frame = CGRectMake(pad, h - pad - 16, b.size.width * 0.6, 16);

    CGSize bs        = [self.badge.text ?: @"" sizeWithAttributes:@{ NSFontAttributeName : self.badge.font }];
    self.badge.frame = CGRectMake(pad, pad - 2, ceil(bs.width) + 14, 18);
    CGFloat ow       = MIN(90, b.size.width * 0.16);
    self.originsView.frame = CGRectMake(CGRectGetMinX(self.chevronView.frame) - ow - 10, pad - 4, ow, ow * 0.5);
}

- (void)showGame:(RLGame *)game
{
    self.bannerView.image = [game art:RLArtBanner];
    self.originsView.image  = nil; // no Sonic Origins logo on cards
    self.originsView.hidden = YES;
    self.iconView.hidden    = self.compactRow;
    self.nameLabel.hidden   = self.compactRow;
    UIImage *logo         = [game shownLogo];
    self.logoView.image   = logo;
    self.logoView.hidden  = logo == nil;
    self.bigTitle.hidden  = logo != nil;
    self.bigTitle.text    = game.name;
    self.iconView.image   = [game art:RLArtIcon];
    self.nameLabel.text   = game.name;
    RLEngine engine       = game.engine;
    NSString *badge       = engine == RLEngineUnknown ? @"?" : RLNS(RL_EngineBadge(engine));
    static const uint32_t badgeColors[] = { 0x666666, 0x8E44AD, 0x2E86DE, 0x10AC84, 0x1ABC9C, 0xE67E22, 0xE74C3C };
    uint32_t bc                = badgeColors[engine < RLEngineCount ? engine : 0];
    self.badge.backgroundColor = [UIColor colorWithRed:((bc >> 16) & 0xFF) / 255.0 green:((bc >> 8) & 0xFF) / 255.0 blue:(bc & 0xFF) / 255.0 alpha:0.92];
    if (engine != RLEngineUnknown && !RL_EngineIncluded(engine))
        badge = [badge stringByAppendingString:@" (not in build)"];
    if (game.originsEffective > 0)
        badge = [badge stringByAppendingString:@" · Origins"];
    if (game.detected.notMania)
        badge = [badge stringByAppendingString:@" · not Mania!"];
    self.badge.text = badge;
    self.badge.hidden = !RLShowBadges();

    NSMutableArray *bits = [NSMutableArray array];
    NSUInteger collected = game.collectionItems.count;
    if (collected > 0) {
        [bits addObject:[NSString stringWithFormat:@"%lu game%@ · tap to open", (unsigned long)collected, collected == 1 ? @"" : @"s"]];
        self.badge.text            = @"Group";
        self.badge.backgroundColor = [UIColor colorWithRed:0.10 green:0.55 blue:0.25 alpha:0.92];
    }
    else if (game.dataKind == RLDataNone) {
        [bits addObject:@"No game data yet"];
    }
    else {
        std::vector<IOSMod> mods = game.mods;
        int on                   = 0;
        for (auto &m : mods)
            if (m.active)
                ++on;
        if (mods.empty())
            [bits addObject:@"No mods"];
        else
            [bits addObject:[NSString stringWithFormat:@"%d of %d mods on", on, (int)mods.size()]];
        if (game.lastPlayed > 0) {
            NSDateFormatter *f = [[NSDateFormatter alloc] init];
            f.dateStyle        = NSDateFormatterMediumStyle;
            f.timeStyle        = NSDateFormatterNoStyle;
            [bits addObject:[NSString stringWithFormat:@"Played %@", [f stringFromDate:[NSDate dateWithTimeIntervalSince1970:game.lastPlayed]]]];
        }
    }
    self.subLabel.text = [bits componentsJoinedByString:@" · "];
    self.alpha         = (game.dataKind == RLDataNone && collected == 0) ? 0.75 : 1.0;
    [self setNeedsLayout];
}

@end

@class RLGameCell;
@protocol RLGameCellDelegate <NSObject>
- (void)gameCellWantsSettings:(RLGameCell *)cell;
@end

@interface RLGameCell : UICollectionViewCell
@property (nonatomic, strong) RLCardView *card;
@property (nonatomic, strong) UIButton *moreButton;
@property (nonatomic, weak) id<RLGameCellDelegate> delegate;
@end

@implementation RLGameCell

- (instancetype)initWithFrame:(CGRect)frame
{
    if ((self = [super initWithFrame:frame])) {
        _card = [[RLCardView alloc] initWithFrame:self.contentView.bounds];
        _card.compactRow = YES;
        _card.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self.contentView addSubview:_card];

        _moreButton = [UIButton buttonWithType:UIButtonTypeSystem];
        [_moreButton setImage:[UIImage systemImageNamed:@"ellipsis.circle.fill"] forState:UIControlStateNormal];
        _moreButton.tintColor         = [UIColor colorWithWhite:1 alpha:0.9];
        _moreButton.layer.shadowColor = [UIColor blackColor].CGColor;
        _moreButton.layer.shadowOpacity = 0.5;
        _moreButton.layer.shadowRadius  = 3;
        _moreButton.layer.shadowOffset  = CGSizeZero;
        _moreButton.accessibilityLabel  = @"Customize";
        [_moreButton addTarget:self action:@selector(moreTapped) forControlEvents:UIControlEventTouchUpInside];
        [self.contentView addSubview:_moreButton];

        self.layer.shadowColor   = [UIColor blackColor].CGColor;
        self.layer.shadowOpacity = 0.35;
        self.layer.shadowRadius  = 8;
        self.layer.shadowOffset  = CGSizeMake(0, 4);
    }
    return self;
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    CGRect cb = self.contentView.bounds;
    // sits just left of the round chevron
    CGFloat chev = MIN(40, cb.size.height * 0.34);
    CGFloat pad  = MAX(10, cb.size.height * 0.1);
    self.moreButton.frame = CGRectMake(cb.size.width - pad - chev - 46, (cb.size.height - 40) / 2, 40, 40);
    self.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:self.bounds cornerRadius:14].CGPath;
}

- (void)moreTapped { [self.delegate gameCellWantsSettings:self]; }

- (void)setHighlighted:(BOOL)highlighted
{
    [super setHighlighted:highlighted];
    [UIView animateWithDuration:0.15
                     animations:^{ self.transform = highlighted ? CGAffineTransformMakeScale(0.97, 0.97) : CGAffineTransformIdentity; }];
}

@end

// ---------------------------------------------------------------------------------------------
// mods screen (per game)
// ---------------------------------------------------------------------------------------------

@interface RLModsViewController : UITableViewController <UIDocumentPickerDelegate> {
    std::vector<IOSMod> _mods;
}
@property (nonatomic, strong) RLGame *game;
- (instancetype)initWithGame:(RLGame *)game;
@end

@implementation RLModsViewController

- (instancetype)initWithGame:(RLGame *)game
{
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) {
        _game      = game;
        self.title = [NSString stringWithFormat:@"Mods · %@", game.name];
    }
    return self;
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    UIBarButtonItem *add = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(addModFolder)];
    add.accessibilityLabel = @"Add Mod Folder";
    self.navigationItem.rightBarButtonItems = @[ self.editButtonItem, add ];
}

- (void)viewWillAppear:(BOOL)animated
{
    [super viewWillAppear:animated];
    _mods = self.game.mods;
    [self.tableView reloadData];
}

- (void)saveMods
{
    iOS_SaveModConfig(RLStd(self.game.modsDir), _mods, self.game.engine);
}

// drag to reorder: modconfig.ini order is load order (a mod higher in the list wins)
- (BOOL)tableView:(UITableView *)tableView canMoveRowAtIndexPath:(NSIndexPath *)indexPath { return YES; }

- (UITableViewCellEditingStyle)tableView:(UITableView *)tableView editingStyleForRowAtIndexPath:(NSIndexPath *)indexPath
{
    return UITableViewCellEditingStyleNone;
}

- (BOOL)tableView:(UITableView *)tableView shouldIndentWhileEditingRowAtIndexPath:(NSIndexPath *)indexPath { return NO; }

- (void)tableView:(UITableView *)tableView moveRowAtIndexPath:(NSIndexPath *)from toIndexPath:(NSIndexPath *)to
{
    if ((size_t)from.row >= _mods.size() || (size_t)to.row >= _mods.size())
        return;
    IOSMod m = _mods[(size_t)from.row];
    _mods.erase(_mods.begin() + from.row);
    _mods.insert(_mods.begin() + to.row, m);
    [self saveMods];
}

// Add Mod Folder: pick a mod's folder (the one with mod.ini) in Files; it is copied into this game's mods folder
- (void)addModFolder
{
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initWithDocumentTypes:@[ @"public.folder" ]
                                                                                                    inMode:UIDocumentPickerModeOpen];
    picker.delegate                        = self;
    picker.allowsMultipleSelection         = YES;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls
{
    NSFileManager *fm  = [NSFileManager defaultManager];
    NSString *modsDir  = self.game.modsDir;
    [fm createDirectoryAtPath:modsDir withIntermediateDirectories:YES attributes:nil error:nil];
    NSMutableArray *added = [NSMutableArray array], *failed = [NSMutableArray array];
    for (NSURL *url in urls) {
        BOOL scoped     = [url startAccessingSecurityScopedResource];
        NSString *name  = url.lastPathComponent;
        NSString *dest  = [modsDir stringByAppendingPathComponent:name];
        NSError *err    = nil;
        BOOL hasIni     = RLFindNoCase(url.path, @"mod.ini").length > 0;
        if ([fm fileExistsAtPath:dest])
            [failed addObject:[NSString stringWithFormat:@"%@ (already in mods)", name]];
        else if ([fm copyItemAtURL:url toURL:[NSURL fileURLWithPath:dest] error:&err])
            [added addObject:hasIni ? name : [name stringByAppendingString:@" (no mod.ini at its top - fixed automatically if it is one folder too deep)"]];
        else
            [failed addObject:[NSString stringWithFormat:@"%@ (%@)", name, err.localizedDescription ?: @"copy failed"]];
        if (scoped)
            [url stopAccessingSecurityScopedResource];
    }
    _mods = self.game.mods; // scans, fixes nested folders, new mods start switched off
    [self saveMods];
    [self.tableView reloadData];
    NSMutableString *msg = [NSMutableString string];
    if (added.count)
        [msg appendFormat:@"Added (switched off, turn it on below):\n%@", [added componentsJoinedByString:@"\n"]];
    if (failed.count)
        [msg appendFormat:@"%@Not added:\n%@", msg.length ? @"\n\n" : @"", [failed componentsJoinedByString:@"\n"]];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Add Mod Folder" message:msg preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return (NSInteger)_mods.size(); }

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section
{
    NSString *where = [self.game.relativeDir stringByAppendingString:@" > mods"];
    if (_mods.empty())
        return [NSString stringWithFormat:@"No mods for this game yet. Tap + to add a mod folder from Files, or put each mod in its "
                                          @"own folder in %@ (a folder with mod.ini inside). Mods here only affect %@.",
                                          where, self.game.name];
    BOOL scriptsMissing = NO;
    BOOL wantsScripts   = NO;
    for (auto &m : _mods)
        if (m.active && m.txtScripts)
            wantsScripts = YES;
    std::string scriptsDir = iOS_FindScriptsFolder(RLStd(self.game.dir));
    if (wantsScripts && scriptsDir.empty())
        scriptsMissing = YES;
    NSString *text = [NSString stringWithFormat:@"Mods for %@ only, from %@. Tap Edit to drag mods into order (higher wins), + to add a mod "
                                                @"folder from Files. Changes apply when you tap Play.",
                                                self.game.name, where];
    if (self.game.engine == RLEngineV5 || self.game.engine == RLEngineV5U)
        text = [text stringByAppendingString:@"\n\nSonic Mania code mods need an iOS build (.dylib / .framework) signed with the app, "
                                             @"e.g. injected with ESign; Windows .dll / Linux .so files can't run. Data-only mods work. "
                                             @"log.txt says whether a mod's code loaded."];
    if (scriptsMissing)
        text = [text stringByAppendingString:@"\n\nA mod you turned on uses scripts: put the Scripts folder from the RSDK Script "
                                             @"Decompilation for this engine (RSDKv3- or RSDKv4-Script-Decompilation) in this game's folder (next to Data.rsdk, with Global inside), or that mod won't work."];
    else if (wantsScripts)
        text = [text stringByAppendingFormat:@"\n\nDecompiled scripts: %@", RLNS(scriptsDir)];
    std::string last = iOS_LastModRun(RLStd(self.game.modsDir));
    if (!last.empty())
        text = [text stringByAppendingFormat:@"\n\nLast start: %@. Details in mods > modlog.txt.", RLNS(last)];
    return text;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"mod"];
    if (!cell) {
        cell                = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"mod"];
        UISwitch *sw        = [[UISwitch alloc] init];
        [sw addTarget:self action:@selector(toggled:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView  = sw;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    }
    const IOSMod &m          = _mods[(size_t)indexPath.row];
    cell.textLabel.text       = RLNS(m.name);
    cell.detailTextLabel.text = m.txtScripts ? [RLNS(m.folder) stringByAppendingString:@" · uses scripts"] : RLNS(m.folder);
    UISwitch *sw             = (UISwitch *)cell.accessoryView;
    sw.on                    = m.active;
    sw.tag                   = indexPath.row;
    return cell;
}

- (void)toggled:(UISwitch *)sw
{
    if (sw.tag < 0 || (size_t)sw.tag >= _mods.size())
        return;
    _mods[(size_t)sw.tag].active = sw.on;
    [self saveMods];
    [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:0] withRowAnimation:UITableViewRowAnimationNone];
}

@end

// ---------------------------------------------------------------------------------------------
// game settings screen: rename, art, mods, folder info, play
// ---------------------------------------------------------------------------------------------

@class RLLibraryViewController;

@interface RLLibraryViewController : UIViewController
- (instancetype)initWithDocs:(NSString *)docs;
// a group's own library (e.g. Sonic Origins): its games as cards, a back button, nothing else
- (instancetype)initWithDocs:(NSString *)docs group:(RLGame *)group root:(RLLibraryViewController *)root;
- (void)playGame:(RLGame *)game;
- (void)reloadGames;
- (void)confirmDeleteGame:(RLGame *)game;
@end

typedef NS_ENUM(NSInteger, RLSettingsSection) {
    RLSecPreview = 0,
    RLSecName,
    RLSecEngine,
    RLSecArt,
    RLSecMods,
    RLSecFiles,
    RLSecPlay,
    RLSecDelete,
    RLSecCount,
};

@interface RLGameSettingsViewController
    : UITableViewController <UIImagePickerControllerDelegate, UINavigationControllerDelegate, UIDocumentPickerDelegate
#if RL_HAS_PHPICKER
                             ,
                             PHPickerViewControllerDelegate
#endif
                             >
@property (nonatomic, strong) RLGame *game;
@property (nonatomic, weak) RLLibraryViewController *library;
@property (nonatomic) RLArtKind pendingArt;
@property (nonatomic, strong) RLCardView *preview;
@property (nonatomic, strong) UIImageView *bgImage;
- (instancetype)initWithGame:(RLGame *)game library:(RLLibraryViewController *)library;
@end

@implementation RLGameSettingsViewController

- (instancetype)initWithGame:(RLGame *)game library:(RLLibraryViewController *)library
{
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) {
        _game    = game;
        _library = library;
    }
    return self;
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Play"
                                                                              style:UIBarButtonItemStyleDone
                                                                             target:self
                                                                             action:@selector(play)];
    self.preview = [[RLCardView alloc] initWithFrame:CGRectMake(0, 0, 320, 180)];

    // Retro look: the game's banner fills the screen under a blue tint, logo top left, "Settings" top right
    UIView *bg            = [[UIView alloc] init];
    bg.backgroundColor    = [UIColor colorWithRed:0.07 green:0.25 blue:0.45 alpha:1];
    self.bgImage          = [[UIImageView alloc] init];
    self.bgImage.contentMode   = UIViewContentModeScaleAspectFill;
    self.bgImage.clipsToBounds = YES;
    self.bgImage.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [bg addSubview:self.bgImage];
    UIView *tint          = [[UIView alloc] init];
    tint.backgroundColor  = [UIColor colorWithRed:0.30 green:0.55 blue:0.85 alpha:0.62];
    tint.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [bg addSubview:tint];
    self.tableView.backgroundView = bg;
    self.tableView.separatorColor = [UIColor colorWithWhite:1 alpha:0.25];
    self.navigationItem.title     = @"";
    UINavigationBarAppearance *clear = [[UINavigationBarAppearance alloc] init];
    [clear configureWithTransparentBackground];
    self.navigationItem.standardAppearance   = clear;
    self.navigationItem.scrollEdgeAppearance = clear;
    self.navigationItem.compactAppearance    = clear;
}

- (void)viewDidLayoutSubviews
{
    [super viewDidLayoutSubviews];
    UIView *bg = self.tableView.backgroundView;
    for (UIView *v in bg.subviews)
        v.frame = bg.bounds;
}

- (void)tableView:(UITableView *)tableView willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)indexPath
{
    if (indexPath.section == RLSecPreview)
        return;
    cell.backgroundColor = [UIColor colorWithRed:0.05 green:0.18 blue:0.38 alpha:0.55];
    if (![cell.textLabel.textColor isEqual:[UIColor systemRedColor]])
        cell.textLabel.textColor = [UIColor whiteColor];
    cell.detailTextLabel.textColor = [UIColor colorWithWhite:1 alpha:0.8];
    cell.tintColor                 = [UIColor whiteColor];
}

- (void)tableView:(UITableView *)tableView willDisplayHeaderView:(UIView *)view forSection:(NSInteger)section
{
    if ([view isKindOfClass:[UITableViewHeaderFooterView class]])
        ((UITableViewHeaderFooterView *)view).textLabel.textColor = [UIColor whiteColor];
}

- (void)tableView:(UITableView *)tableView willDisplayFooterView:(UIView *)view forSection:(NSInteger)section
{
    if ([view isKindOfClass:[UITableViewHeaderFooterView class]])
        ((UITableViewHeaderFooterView *)view).textLabel.textColor = [UIColor colorWithWhite:1 alpha:0.85];
}

- (void)viewWillAppear:(BOOL)animated
{
    [super viewWillAppear:animated];
    [self.game refreshData];
    [self refresh];
}

- (void)refresh
{
    self.title = @"";
    [self.preview showGame:self.game];
    self.bgImage.image = [self.game art:RLArtBanner];
    [self.tableView reloadData];
    [self.library reloadGames];
}

- (void)play { [self.library playGame:self.game]; }

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return RLSecCount; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
    switch (section) {
        case RLSecPreview: return 1;
        case RLSecName: return 1;
        case RLSecEngine: return 2;
        case RLSecArt: return 3;
        case RLSecMods: return 1;
        case RLSecFiles: return 3;
        case RLSecPlay: return 1;
        case RLSecDelete: return 1;
    }
    return 0;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath
{
    if (indexPath.section == RLSecPreview)
        return 120;
    return UITableViewAutomaticDimension;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section
{
    switch (section) {
        case RLSecEngine: return @"Engine";
        case RLSecArt: return @"Artwork";
        case RLSecFiles: return @"Files";
        default: return nil;
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section
{
    if (section == RLSecEngine) {
        NSString *t = @"Picked from the game's data file; change it if a game needs another engine (RSDKv4 vs RSDKv4+, RSDKv5 vs RSDKv5U).\n\n"
                      @"Origins Data: Sonic CD from Sonic Origins needs Origins on RSDKv3 (GameType=1). Sonic 1 and 2 from Origins are "
                      @"recognised by RSDKv4/v4+ by themselves.";
        if (self.game.detected.notMania)
            t = [t stringByAppendingString:@"\n\nThis RSDKv5 data is not Sonic Mania (it looks like Sonic 3 & Knuckles from Sonic Origins). It "
                                           @"can't be played: that game's code has not been decompiled, and the RSDKv5 engines here only "
                                           @"include Sonic Mania's game code."];
        return t;
    }
    if (section == RLSecArt)
        return @"Pick images from Photos or Files. They are saved in the game's folder as icon.png, banner.png and logo.png. "
               @"Without a logo, the game's name is shown on the banner.";
    if (section == RLSecFiles) {
        NSString *saves = self.game.isRoot ? @"This game keeps its saves, settings and mods at the top of the app's folder, as before "
                                             @"the library existed."
                                           : @"Saves, settings and mods stay in this game's folder, so games never share them.";
        return [NSString stringWithFormat:@"Add or replace files with the Files app: %@.\n\n%@", self.game.relativeDir, saves];
    }
    if (section == RLSecDelete)
        return self.game.isRoot ? @"Deletes only the game data at the top level; saves, settings and mods there are kept."
                                : @"Deletes this game's whole folder: game data, saves, mods, settings and art.";
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
    if (indexPath.section == RLSecPreview) {
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        cell.backgroundColor  = [UIColor clearColor];
        cell.selectionStyle   = UITableViewCellSelectionStyleNone;
        cell.backgroundView   = [[UIView alloc] init]; // no rounded box behind the header
        CGFloat W             = cell.contentView.bounds.size.width;
        UIImage *logo         = [self.game shownLogo];
        if (logo) {
            UIImageView *lv      = [[UIImageView alloc] initWithImage:logo];
            lv.contentMode       = UIViewContentModeScaleAspectFit;
            lv.frame             = CGRectMake(0, 6, MIN(360, W * 0.55), 108);
            lv.autoresizingMask  = UIViewAutoresizingFlexibleRightMargin;
            [cell.contentView addSubview:lv];
        }
        else {
            UILabel *nl          = [[UILabel alloc] initWithFrame:CGRectMake(0, 6, W * 0.55, 108)];
            nl.text              = self.game.name;
            nl.numberOfLines     = 2;
            nl.font              = [UIFont systemFontOfSize:32 weight:UIFontWeightBlack];
            nl.textColor         = [UIColor whiteColor];
            nl.adjustsFontSizeToFitWidth = YES;
            nl.autoresizingMask  = UIViewAutoresizingFlexibleRightMargin;
            [cell.contentView addSubview:nl];
        }
        UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(W - 200, 6, 200, 44)];
        title.text     = @"Settings";
        UIFont *heavy  = [UIFont systemFontOfSize:30 weight:UIFontWeightHeavy];
        UIFontDescriptor *rd = [heavy.fontDescriptor fontDescriptorWithDesign:UIFontDescriptorSystemDesignRounded];
        title.font           = rd ? [UIFont fontWithDescriptor:rd size:30] : heavy;
        title.textColor      = [UIColor whiteColor];
        title.textAlignment  = NSTextAlignmentRight;
        title.layer.shadowColor   = [UIColor blackColor].CGColor;
        title.layer.shadowOpacity = 0.35;
        title.layer.shadowRadius  = 3;
        title.layer.shadowOffset  = CGSizeMake(0, 1);
        title.autoresizingMask    = UIViewAutoresizingFlexibleLeftMargin;
        [cell.contentView addSubview:title];
        return cell;
    }

    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    switch (indexPath.section) {
        case RLSecName:
            cell.textLabel.text       = @"Name";
            cell.detailTextLabel.text = self.game.name;
            cell.accessoryType        = UITableViewCellAccessoryDisclosureIndicator;
            break;
        case RLSecEngine:
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            if (indexPath.row == 0) {
                cell.textLabel.text       = @"Engine";
                cell.detailTextLabel.text = self.game.engineDescription;
            }
            else {
                int m                     = self.game.originsMode;
                cell.textLabel.text       = @"Origins Data";
                cell.detailTextLabel.text = m < 0 ? (self.game.originsEffective > 0 ? @"Auto (looks like Origins)" : @"Auto")
                                                  : (m ? @"Origins" : @"Original release");
            }
            break;
        case RLSecArt: {
            RLArtKind kind            = (RLArtKind)indexPath.row;
            cell.textLabel.text       = RLArtTitle(kind);
            cell.detailTextLabel.text = [self.game hasCustomArt:kind] ? @"Custom" : (kind == RLArtLogo ? @"None (shows the name)" : @"Generated");
            UIImage *img              = [self.game art:kind];
            if (img) {
                UIImageView *thumb       = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, kind == RLArtIcon ? 32 : 56, 32)];
                thumb.image              = img;
                thumb.contentMode        = kind == RLArtLogo ? UIViewContentModeScaleAspectFit : UIViewContentModeScaleAspectFill;
                thumb.clipsToBounds      = YES;
                thumb.layer.cornerRadius = 6;
                cell.accessoryView       = thumb;
            }
            break;
        }
        case RLSecMods: {
            std::vector<IOSMod> mods = self.game.mods;
            int on                   = 0;
            for (auto &m : mods)
                if (m.active)
                    ++on;
            cell.textLabel.text       = @"Mods";
            cell.detailTextLabel.text = mods.empty() ? @"None installed" : [NSString stringWithFormat:@"%d of %d on", on, (int)mods.size()];
            cell.accessoryType        = UITableViewCellAccessoryDisclosureIndicator;
            break;
        }
        case RLSecFiles:
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            if (indexPath.row == 0) {
                cell.textLabel.text       = @"Folder";
                cell.detailTextLabel.text = self.game.isRoot ? @"All RSDK (top level)" : [@"Games/" stringByAppendingString:self.game.folderName];
            }
            else if (indexPath.row == 1) {
                cell.textLabel.text       = @"Game data";
                cell.detailTextLabel.text = self.game.dataDescription;
            }
            else {
                cell.textLabel.text       = @"Saves";
                cell.detailTextLabel.text = self.game.isRoot ? @"All RSDK (top level)" : [@"Games/" stringByAppendingFormat:@"%@/saves", self.game.folderName];
            }
            break;
        case RLSecPlay:
            cell.textLabel.text          = self.game.dataKind == RLDataNone ? @"Play (add game data first)" : @"Play";
            cell.textLabel.textColor     = self.view.tintColor;
            cell.textLabel.font          = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
            cell.textLabel.textAlignment = NSTextAlignmentCenter;
            break;
        case RLSecDelete:
            cell.textLabel.text          = self.game.isRoot ? @"Remove Game Data" : @"Delete Game";
            cell.textLabel.textColor     = [UIColor systemRedColor];
            cell.textLabel.textAlignment = NSTextAlignmentCenter;
            break;
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    UITableViewCell *cell = [tableView cellForRowAtIndexPath:indexPath];
    switch (indexPath.section) {
        case RLSecName: [self rename]; break;
        case RLSecEngine:
            if (indexPath.row == 0)
                [self chooseEngine:cell];
            else
                [self chooseOrigins:cell];
            break;
        case RLSecArt: [self chooseArt:(RLArtKind)indexPath.row from:cell]; break;
        case RLSecMods: [self.navigationController pushViewController:[[RLModsViewController alloc] initWithGame:self.game] animated:YES]; break;
        case RLSecPlay: [self play]; break;
        case RLSecDelete: [self.library confirmDeleteGame:self.game]; break;
    }
}

- (void)chooseEngine:(UIView *)source
{
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Engine"
                                                               message:[NSString stringWithFormat:@"Detected from the data: %s", RL_EngineTitle(self.game.detected.engine)]
                                                        preferredStyle:UIAlertControllerStyleActionSheet];
    __weak RLGameSettingsViewController *weakSelf = self;
    [a addAction:[UIAlertAction actionWithTitle:@"Automatic (from the data)"
                                          style:UIAlertActionStyleDefault
                                        handler:^(UIAlertAction *x) {
                                            [weakSelf.game setEngineOverride:RLEngineUnknown];
                                            [weakSelf refresh];
                                        }]];
    for (int e = RLEngineV2; e < RLEngineCount; ++e) {
        RLEngine engine = (RLEngine)e;
        NSString *title = RLNS(RL_EngineTitle(engine));
        if (!RL_EngineIncluded(engine))
            title = [title stringByAppendingString:@" - not in this build"];
        if (self.game.engineOverridden && self.game.engine == engine)
            title = [@"✓ " stringByAppendingString:title];
        UIAlertAction *act = [UIAlertAction actionWithTitle:title
                                                      style:UIAlertActionStyleDefault
                                                    handler:^(UIAlertAction *x) {
                                                        [weakSelf.game setEngineOverride:engine];
                                                        [weakSelf refresh];
                                                    }];
        act.enabled = RL_EngineIncluded(engine);
        [a addAction:act];
    }
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.sourceView = source ?: self.view;
    a.popoverPresentationController.sourceRect = source ? source.bounds : CGRectMake(self.view.bounds.size.width / 2, 80, 1, 1);
    [self presentViewController:a animated:YES completion:nil];
}

- (void)chooseOrigins:(UIView *)source
{
    UIAlertController *a = [UIAlertController
        alertControllerWithTitle:@"Origins Data"
                         message:@"Is this game's data from Sonic Origins? RSDKv3 (Sonic CD) needs to know; RSDKv4 detects it by itself. "
                                 @"Origins Plus content stays off in every public build."
                  preferredStyle:UIAlertControllerStyleActionSheet];
    __weak RLGameSettingsViewController *weakSelf = self;
    NSArray *titles = @[ @"Auto", @"Origins", @"Original release" ];
    int modes[3]    = { -1, 1, 0 };
    for (int i = 0; i < 3; ++i) {
        int mode = modes[i];
        [a addAction:[UIAlertAction actionWithTitle:titles[i]
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *x) {
                                                [weakSelf.game setOriginsMode:mode];
                                                [weakSelf refresh];
                                            }]];
    }
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.sourceView = source ?: self.view;
    a.popoverPresentationController.sourceRect = source ? source.bounds : CGRectMake(self.view.bounds.size.width / 2, 80, 1, 1);
    [self presentViewController:a animated:YES completion:nil];
}

- (void)rename
{
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Rename"
                                                               message:@"Shown in the library. Leave empty to use the folder name."
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.text                   = self.game.name;
        tf.placeholder            = self.game.defaultName;
        tf.clearButtonMode        = UITextFieldViewModeWhileEditing;
        tf.autocapitalizationType = UITextAutocapitalizationTypeWords;
    }];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Save"
                                          style:UIAlertActionStyleDefault
                                        handler:^(UIAlertAction *action) {
                                            self.game.name = a.textFields.firstObject.text ?: @"";
                                            [self refresh];
                                        }]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)chooseArt:(RLArtKind)kind from:(UIView *)source
{
    self.pendingArt      = kind;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:RLArtTitle(kind) message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [a addAction:[UIAlertAction actionWithTitle:@"Choose from Photos" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [self pickFromPhotos]; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Choose from Files" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [self pickFromFiles]; }]];
    if ([self.game hasCustomArt:kind])
        [a addAction:[UIAlertAction actionWithTitle:kind == RLArtLogo ? @"Remove logo" : @"Use generated art"
                                              style:UIAlertActionStyleDestructive
                                            handler:^(UIAlertAction *x) {
                                                [self.game setArt:nil kind:kind];
                                                [self refresh];
                                            }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.sourceView = source ?: self.view;
    a.popoverPresentationController.sourceRect = source ? source.bounds : CGRectMake(self.view.bounds.size.width / 2, 80, 1, 1);
    [self presentViewController:a animated:YES completion:nil];
}

- (void)applyPicked:(UIImage *)image
{
    if (!image) {
        [self showMessage:@"Couldn't open that image" text:@"Try another image, or a PNG or JPEG."];
        return;
    }
    if (![self.game setArt:image kind:self.pendingArt])
        [self showMessage:@"Couldn't save the image" text:@"The game's folder may be read-only or full."];
    [self refresh];
}

- (void)showMessage:(NSString *)title text:(NSString *)text
{
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:text preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)pickFromPhotos
{
#if RL_HAS_PHPICKER
    if (@available(iOS 14.0, *)) {
        PHPickerConfiguration *config = [[PHPickerConfiguration alloc] init];
        config.filter                 = [PHPickerFilter imagesFilter];
        config.selectionLimit         = 1;
        PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:config];
        picker.delegate               = self;
        [self presentViewController:picker animated:YES completion:nil];
        return;
    }
#endif
    UIImagePickerController *picker = [[UIImagePickerController alloc] init];
    picker.sourceType               = UIImagePickerControllerSourceTypePhotoLibrary;
    picker.delegate                 = self;
    picker.modalPresentationStyle   = UIModalPresentationFormSheet;
    [self presentViewController:picker animated:YES completion:nil];
}

#if RL_HAS_PHPICKER
- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results API_AVAILABLE(ios(14))
{
    [picker dismissViewControllerAnimated:YES completion:nil];
    NSItemProvider *provider = results.firstObject.itemProvider;
    if (!provider)
        return;
    if (![provider canLoadObjectOfClass:[UIImage class]]) {
        [self applyPicked:nil];
        return;
    }
    __weak RLGameSettingsViewController *weakSelf = self;
    [provider loadObjectOfClass:[UIImage class]
              completionHandler:^(id<NSItemProviderReading> object, NSError *error) {
                  UIImage *img = [(NSObject *)object isKindOfClass:[UIImage class]] ? (UIImage *)object : nil;
                  dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf applyPicked:img]; });
              }];
}
#endif

- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:(NSDictionary<UIImagePickerControllerInfoKey, id> *)info
{
    UIImage *img = info[UIImagePickerControllerOriginalImage];
    [picker dismissViewControllerAnimated:YES completion:^{ [self applyPicked:img]; }];
}

- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker { [picker dismissViewControllerAnimated:YES completion:nil]; }

- (void)pickFromFiles
{
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initWithDocumentTypes:@[ @"public.image" ]
                                                                                                    inMode:UIDocumentPickerModeImport];
    picker.delegate                        = self;
    picker.allowsMultipleSelection         = NO;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls
{
    NSURL *url = urls.firstObject;
    if (!url)
        return;
    BOOL scoped  = [url startAccessingSecurityScopedResource];
    NSData *data = [NSData dataWithContentsOfURL:url];
    if (scoped)
        [url stopAccessingSecurityScopedResource];
    [self applyPicked:data ? [UIImage imageWithData:data] : nil];
}

@end

// ---------------------------------------------------------------------------------------------
// Arrange games: drag to set a custom order
// ---------------------------------------------------------------------------------------------

@interface RLArrangeViewController : UITableViewController
@property (nonatomic, copy) NSString *docs;
@property (nonatomic, strong) NSMutableArray<RLGame *> *games;
@end

@implementation RLArrangeViewController

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.title   = @"Arrange Games";
    self.games   = [RLScanGames(self.docs) mutableCopy];
    self.editing = YES;
    self.tableView.allowsSelectionDuringEditing = NO;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return (NSInteger)self.games.count; }

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section
{
    return @"Drag the handles to put your games in the order you want. The library switches to Custom order.";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"g"];
    if (!cell)
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"g"];
    RLGame *g                       = self.games[(NSUInteger)indexPath.row];
    cell.textLabel.text             = g.name;
    cell.imageView.image            = [g art:RLArtIcon];
    cell.imageView.layer.cornerRadius = 6;
    cell.imageView.clipsToBounds    = YES;
    return cell;
}

- (BOOL)tableView:(UITableView *)tableView canMoveRowAtIndexPath:(NSIndexPath *)indexPath { return YES; }
- (UITableViewCellEditingStyle)tableView:(UITableView *)tableView editingStyleForRowAtIndexPath:(NSIndexPath *)indexPath { return UITableViewCellEditingStyleNone; }
- (BOOL)tableView:(UITableView *)tableView shouldIndentWhileEditingRowAtIndexPath:(NSIndexPath *)indexPath { return NO; }

- (void)tableView:(UITableView *)tableView moveRowAtIndexPath:(NSIndexPath *)from toIndexPath:(NSIndexPath *)to
{
    RLGame *g = self.games[(NSUInteger)from.row];
    [self.games removeObjectAtIndex:(NSUInteger)from.row];
    [self.games insertObject:g atIndex:(NSUInteger)to.row];
    NSMutableArray *order = [NSMutableArray array];
    for (RLGame *x in self.games)
        [order addObject:x.isRoot ? RLRootKey : x.folderName];
    NSMutableDictionary *prefs = RLLoadPrefs(self.docs);
    prefs[@"order"]            = order;
    prefs[@"sort"]             = @"custom";
    RLSavePrefs(self.docs, prefs);
}

@end

// ---------------------------------------------------------------------------------------------
// Settings (gear button)
// ---------------------------------------------------------------------------------------------

@interface RLLibraryViewController (Settings)
- (void)showHelp;
- (void)openMusic;
@end

typedef NS_ENUM(NSInteger, RLLibrarySettingsSection) { RLSetOrder = 0, RLSetLook, RLSetMusic, RLSetAbout, RLSetCount };

@interface RLSettingsViewController : UITableViewController
@property (nonatomic, copy) NSString *docs;
@property (nonatomic, weak) RLLibraryViewController *library;
@end

@implementation RLSettingsViewController

- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.title = @"Settings";
}

- (void)viewWillAppear:(BOOL)animated
{
    [super viewWillAppear:animated];
    [self.tableView reloadData];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return RLSetCount; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
    switch (section) {
        case RLSetOrder: return 4;
        case RLSetLook: return 1;
        case RLSetMusic: return 1;
        default: return 2;
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section
{
    switch (section) {
        case RLSetOrder: return @"Game Order";
        case RLSetLook: return @"Look";
        case RLSetMusic: return @"Music";
        default: return @"About";
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section
{
    if (section == RLSetLook)
        return @"Theme art: put background.jpg and Art/<game>/banner.jpg + logo.png in All RSDK > Launcher. Close and reopen the app to load new art.";
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    NSString *mode        = RLSortMode(self.docs);
    if (indexPath.section == RLSetOrder) {
        NSArray *titles = @[ @"Recently Played", @"Name (A to Z)", @"Custom Order" ];
        NSArray *keys   = @[ @"recent", @"name", @"custom" ];
        if (indexPath.row < 3) {
            cell.textLabel.text = titles[(NSUInteger)indexPath.row];
            cell.accessoryType  = [mode isEqualToString:keys[(NSUInteger)indexPath.row]] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
        }
        else {
            cell.textLabel.text = @"Arrange Games…";
            cell.imageView.image = [UIImage systemImageNamed:@"arrow.up.arrow.down"];
            cell.accessoryType  = UITableViewCellAccessoryDisclosureIndicator;
        }
    }
    else if (indexPath.section == RLSetLook) {
        cell.textLabel.text       = @"Show Engine Badges";
        UISwitch *sw              = [[UISwitch alloc] init];
        sw.on                     = RLShowBadges();
        [sw addTarget:self action:@selector(badgesToggled:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView        = sw;
        cell.selectionStyle       = UITableViewCellSelectionStyleNone;
    }
    else if (indexPath.section == RLSetMusic) {
        cell.textLabel.text  = @"Launcher Music";
        cell.imageView.image = [UIImage systemImageNamed:@"music.note"];
        cell.accessoryType   = UITableViewCellAccessoryDisclosureIndicator;
    }
    else if (indexPath.row == 0) {
        cell.textLabel.text  = @"How the Library Works";
        cell.imageView.image = [UIImage systemImageNamed:@"questionmark.circle"];
    }
    else {
        cell.textLabel.text       = @"Version";
        cell.detailTextLabel.text = @RSDK_IOS_PORT_VERSION;
        cell.selectionStyle       = UITableViewCellSelectionStyleNone;
    }
    return cell;
}

- (void)badgesToggled:(UISwitch *)sw
{
    NSMutableDictionary *prefs = RLLoadPrefs(self.docs);
    prefs[@"badges"]           = @(sw.on);
    RLSavePrefs(self.docs, prefs);
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == RLSetOrder) {
        if (indexPath.row < 3) {
            NSMutableDictionary *prefs = RLLoadPrefs(self.docs);
            prefs[@"sort"]             = @[ @"recent", @"name", @"custom" ][(NSUInteger)indexPath.row];
            RLSavePrefs(self.docs, prefs);
            [tableView reloadSections:[NSIndexSet indexSetWithIndex:RLSetOrder] withRowAnimation:UITableViewRowAnimationNone];
        }
        else {
            RLArrangeViewController *vc = [[RLArrangeViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
            vc.docs                     = self.docs;
            [self.navigationController pushViewController:vc animated:YES];
        }
    }
    else if (indexPath.section == RLSetMusic) {
        [self.library openMusic];
    }
    else if (indexPath.section == RLSetAbout && indexPath.row == 0) {
        [self.library showHelp];
    }
}

@end

// ---------------------------------------------------------------------------------------------
// library screen
// ---------------------------------------------------------------------------------------------

@interface RLLibraryViewController () <UICollectionViewDataSource, UICollectionViewDelegate, RLGameCellDelegate, UIDocumentPickerDelegate>
@property (nonatomic, copy) NSString *docs;
@property (nonatomic, strong) NSArray<RLGame *> *games;
@property (nonatomic, strong) UICollectionView *collection;
@property (nonatomic, strong) UICollectionViewFlowLayout *layout;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) RLGame *chosen;
@property (nonatomic, strong) RLGame *group;                      // nil: the main library
@property (nonatomic, weak) RLLibraryViewController *rootLibrary; // the main library (iOS_RunGameLibrary waits on it)
@end

@implementation RLLibraryViewController

- (instancetype)initWithDocs:(NSString *)docs
{
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _docs      = [docs copy];
        self.title = @"Library";
    }
    return self;
}

- (instancetype)initWithDocs:(NSString *)docs group:(RLGame *)group root:(RLLibraryViewController *)root
{
    if ((self = [self initWithDocs:docs])) {
        _group       = group;
        _rootLibrary = root;
        self.title   = group.name;
    }
    return self;
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.96 green:0.93 blue:0.86 alpha:1]; // classic cream

    UIImage *bg = RLLauncherImage(nil, @"background");
    if (bg) {
        UIImageView *bgView     = [[UIImageView alloc] initWithFrame:self.view.bounds];
        bgView.image            = bg;
        bgView.contentMode      = UIViewContentModeScaleAspectFill;
        bgView.clipsToBounds    = YES;
        bgView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self.view addSubview:bgView];
    }
    UIView *dim          = [[UIView alloc] initWithFrame:self.view.bounds];
    dim.backgroundColor  = [UIColor colorWithWhite:0 alpha:bg ? 0.35 : 0.0];
    dim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:dim];

    UIImage *title = self.group ? nil : RLLauncherImage(nil, @"title");
    if (title) {
        UIImageView *tv = [[UIImageView alloc] initWithImage:title];
        tv.contentMode  = UIViewContentModeScaleAspectFit;
        tv.frame        = CGRectMake(0, 0, 220, 36);
        self.navigationItem.titleView = tv;
    }
    else {
        UILabel *tl  = [[UILabel alloc] init];
        tl.text      = self.group ? self.group.name.uppercaseString : @"ALL RSDK";
        tl.font      = [UIFont systemFontOfSize:24 weight:UIFontWeightBlack];
        tl.textColor = [UIColor whiteColor];
        tl.layer.shadowColor   = [UIColor blackColor].CGColor;
        tl.layer.shadowOpacity = 0.6;
        tl.layer.shadowRadius  = 3;
        tl.layer.shadowOffset  = CGSizeMake(0, 1);
        [tl sizeToFit];
        self.navigationItem.titleView = tl;
    }
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    // see-through top bar over the background art (the same on the group screens)
    UINavigationBarAppearance *clear = [[UINavigationBarAppearance alloc] init];
    [clear configureWithTransparentBackground];
    self.navigationItem.standardAppearance   = clear;
    self.navigationItem.scrollEdgeAppearance = clear;
    self.navigationItem.compactAppearance    = clear;

    self.layout                         = [[UICollectionViewFlowLayout alloc] init];
    self.layout.minimumInteritemSpacing = 14;
    self.layout.minimumLineSpacing      = 14;
    self.layout.sectionInset            = UIEdgeInsetsMake(10, 24, 24, 24);

    self.collection                  = [[UICollectionView alloc] initWithFrame:self.view.bounds collectionViewLayout:self.layout];
    self.collection.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.collection.backgroundColor  = [UIColor clearColor];
    self.collection.dataSource       = self;
    self.collection.delegate         = self;
    self.collection.alwaysBounceVertical = YES;
    [self.collection registerClass:[RLGameCell class] forCellWithReuseIdentifier:@"game"];
    [self.view addSubview:self.collection];

    self.emptyLabel               = [[UILabel alloc] init];
    self.emptyLabel.numberOfLines = 0;
    self.emptyLabel.textAlignment = NSTextAlignmentCenter;
    self.emptyLabel.textColor     = [UIColor whiteColor];
    self.emptyLabel.shadowColor   = [UIColor colorWithWhite:0 alpha:0.7];
    self.emptyLabel.shadowOffset  = CGSizeMake(0, 1);
    self.emptyLabel.font          = [UIFont systemFontOfSize:16];
    self.emptyLabel.text = @"No games yet.\n\nTap + and import a game's data file from Files: Data.bin (RSDKv2) or Data.rsdk "
                           @"(Sonic CD, Sonic 1/2, fan games, Sonic Mania). The engine is picked for you.\n\n"
                           @"Or in the Files app open On My iPhone > All RSDK > Games, make a folder per game and copy its data in.\n\n"
                           @"No game data comes with the app: use files from games you own.";
    self.collection.backgroundView = self.emptyLabel;

    if (self.group) {
        self.emptyLabel.text = [NSString stringWithFormat:@"No games in %@ yet.\n\nPut each game's .rsdk file (from your own copy) in:\n\n%@",
                                                          self.group.name, self.group.relativeDir];
        // one round black back button, the library's look
        self.navigationItem.hidesBackButton    = YES;
        self.navigationItem.leftBarButtonItems = @[ [self roundButton:@"chevron.left" action:@selector(closeGroup) label:@"Back"] ];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(reloadGames)
                                                     name:UIApplicationDidBecomeActiveNotification
                                                   object:nil];
        [self reloadGames];
        return;
    }

    // round black buttons: + (add game), gear (help & folders), music
    UIBarButtonItem *add   = [self roundButton:@"plus" action:@selector(addGame) label:@"Add game"];
    UIBarButtonItem *gear  = [self roundButton:@"gearshape.fill" action:@selector(openLibrarySettings) label:@"Settings"];
    UIBarButtonItem *music = [self roundButton:@"music.note" action:@selector(openMusic) label:@"Music"];
    self.navigationItem.rightBarButtonItems = @[ add ];
    self.navigationItem.leftBarButtonItems  = @[ gear, music ];

    // coming back from the Files app picks up new games and mods
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(reloadGames)
                                                 name:UIApplicationDidBecomeActiveNotification
                                               object:nil];
    [self reloadGames];
}

- (UIBarButtonItem *)roundButton:(NSString *)symbol action:(SEL)action label:(NSString *)label
{
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightBold];
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setImage:[UIImage systemImageNamed:symbol withConfiguration:cfg] forState:UIControlStateNormal];
    b.tintColor           = [UIColor whiteColor];
    b.backgroundColor     = [UIColor colorWithWhite:0.05 alpha:0.9];
    b.frame               = CGRectMake(0, 0, 34, 34);
    b.layer.cornerRadius  = 17;
    b.accessibilityLabel  = label;
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [b.widthAnchor constraintEqualToConstant:34].active  = YES;
    [b.heightAnchor constraintEqualToConstant:34].active = YES;
    return [[UIBarButtonItem alloc] initWithCustomView:b];
}

- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }

- (void)closeGroup { [self.navigationController popViewControllerAnimated:YES]; }

- (void)viewWillAppear:(BOOL)animated
{
    [super viewWillAppear:animated];
    [self reloadGames];
}

- (void)viewWillLayoutSubviews
{
    [super viewWillLayoutSubviews];
    UIEdgeInsets safe = self.view.safeAreaInsets;
    CGFloat width     = self.view.bounds.size.width - safe.left - safe.right - self.layout.sectionInset.left - self.layout.sectionInset.right;
    if (width <= 0)
        return;
    // wide banner rows (about 3.1 : 1, like the card art); two columns only on very wide screens
    NSInteger cols = width > 1100 ? 2 : 1;
    CGFloat itemW  = floor((width - self.layout.minimumInteritemSpacing * (cols - 1)) / cols);
    CGSize size    = CGSizeMake(itemW, MIN(124, MAX(88, floor(itemW / 3.1))));
    if (!CGSizeEqualToSize(size, self.layout.itemSize)) {
        self.layout.itemSize = size;
        [self.layout invalidateLayout];
    }
    CGRect emptyFrame    = CGRectInset(self.view.bounds, MAX(40, safe.left + 40), 40);
    self.emptyLabel.frame = emptyFrame;
}

- (void)reloadGames
{
    if (!self.isViewLoaded)
        return;
    if (self.group) {
        [self.group refreshData];
        NSString *err = nil;
        self.games    = [self.group groupGames:&err];
        if (err)
            NSLog(@"[library] group %@: %@", self.group.name, err);
    }
    else {
        self.games = RLScanGames(self.docs);
    }
    self.emptyLabel.hidden = self.games.count > 0;
    [self.collection reloadData];
}

- (NSInteger)collectionView:(UICollectionView *)collectionView numberOfItemsInSection:(NSInteger)section { return (NSInteger)self.games.count; }

- (UICollectionViewCell *)collectionView:(UICollectionView *)collectionView cellForItemAtIndexPath:(NSIndexPath *)indexPath
{
    RLGameCell *cell = [collectionView dequeueReusableCellWithReuseIdentifier:@"game" forIndexPath:indexPath];
    cell.delegate    = self;
    cell.tag         = indexPath.item;
    [cell.card showGame:self.games[(NSUInteger)indexPath.item]];
    return cell;
}

- (void)collectionView:(UICollectionView *)collectionView didSelectItemAtIndexPath:(NSIndexPath *)indexPath
{
    [self playGame:self.games[(NSUInteger)indexPath.item]];
}

// long-press a game: Play / Settings / Delete Game
- (UIContextMenuConfiguration *)collectionView:(UICollectionView *)collectionView
    contextMenuConfigurationForItemAtIndexPath:(NSIndexPath *)indexPath
                                         point:(CGPoint)point API_AVAILABLE(ios(13.0))
{
    if ((NSUInteger)indexPath.item >= self.games.count)
        return nil;
    RLGame *game                            = self.games[(NSUInteger)indexPath.item];
    __weak RLLibraryViewController *weakSelf = self;
    return [UIContextMenuConfiguration
        configurationWithIdentifier:nil
                    previewProvider:nil
                     actionProvider:^UIMenu *(NSArray<UIMenuElement *> *suggested) {
                         UIAction *play     = [UIAction actionWithTitle:@"Play"
                                                              image:[UIImage systemImageNamed:@"play.fill"]
                                                         identifier:nil
                                                            handler:^(UIAction *a) { [weakSelf playGame:game]; }];
                         UIAction *settings = [UIAction actionWithTitle:@"Settings & Mods"
                                                                  image:[UIImage systemImageNamed:@"slider.horizontal.3"]
                                                             identifier:nil
                                                                handler:^(UIAction *a) { [weakSelf openSettings:game]; }];
                         UIAction *del      = [UIAction actionWithTitle:game.isRoot ? @"Remove Game Data" : @"Delete Game"
                                                             image:[UIImage systemImageNamed:@"trash"]
                                                        identifier:nil
                                                           handler:^(UIAction *a) { [weakSelf confirmDeleteGame:game]; }];
                         del.attributes     = UIMenuElementAttributesDestructive;
                         return [UIMenu menuWithTitle:game.name children:@[ play, settings, del ]];
                     }];
}

- (void)confirmDeleteGame:(RLGame *)game
{
    if (!game)
        return;
    __weak RLLibraryViewController *weakSelf = self;
    NSString *title  = game.isRoot ? [NSString stringWithFormat:@"Remove the game data of \u201c%@\u201d?", game.name]
                                   : [NSString stringWithFormat:@"Delete \u201c%@\u201d?", game.name];
    UIAlertAction *del = [UIAlertAction actionWithTitle:game.isRoot ? @"Remove Game Data" : @"Delete Game"
                                                  style:UIAlertActionStyleDestructive
                                                handler:^(UIAlertAction *x) {
                                                    RLLibraryViewController *me = weakSelf;
                                                    if (!me)
                                                        return;
                                                    NSString *why = nil;
                                                    BOOL ok       = [game deleteFromDisk:&why];
                                                    [me.navigationController popToViewController:me animated:YES];
                                                    [me reloadGames];
                                                    if (!ok)
                                                        [me alert:@"Not deleted" text:why ?: @"Something went wrong." actions:@[]];
                                                }];
    [self alert:title
           text:game.deleteWarning
        actions:@[ [UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil], del ]];
}

- (void)gameCellWantsSettings:(RLGameCell *)cell
{
    NSIndexPath *path = [self.collection indexPathForCell:cell];
    if (!path || (NSUInteger)path.item >= self.games.count)
        return;
    [self openSettings:self.games[(NSUInteger)path.item]];
}

- (void)openLibrarySettings
{
    RLSettingsViewController *vc = [[RLSettingsViewController alloc] init];
    vc.docs                      = self.docs;
    vc.library                   = self;
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)openMusic
{
    [self.navigationController pushViewController:LauncherMusic_NewSettingsController() animated:YES];
}

- (void)openSettings:(RLGame *)game
{
    [self.navigationController pushViewController:[[RLGameSettingsViewController alloc] initWithGame:game library:self] animated:YES];
}

- (void)alert:(NSString *)title text:(NSString *)text actions:(NSArray<UIAlertAction *> *)actions
{
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:text preferredStyle:UIAlertControllerStyleAlert];
    for (UIAlertAction *x in actions) [a addAction:x];
    if (!actions.count)
        [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    UIViewController *top = self.navigationController.visibleViewController ?: self;
    if (top.presentedViewController)
        top = top.presentedViewController;
    [top presentViewController:a animated:YES completion:nil];
}

- (void)playGame:(RLGame *)game
{
    [game refreshData];
    if (game.collectionItems.count > 0) { // a group (e.g. Sonic Origins): open its own screen with one card per game
        [game markPlayed];
        RLLibraryViewController *vc = [[RLLibraryViewController alloc] initWithDocs:self.docs group:game root:self.rootLibrary ?: self];
        [self.navigationController pushViewController:vc animated:YES];
        return;
    }
    if (game.dataKind == RLDataNone) {
        [self alert:[NSString stringWithFormat:@"%@ has no game data", game.name]
               text:[NSString stringWithFormat:@"Copy Data.rsdk (or a Data folder) from your own copy of the game into:\n\n%@", game.relativeDir]
            actions:@[]];
        [self reloadGames];
        return;
    }
    RLEngine engine = game.engine;
    if (engine == RLEngineUnknown) {
        [self alert:@"Which engine?" text:@"The app couldn't tell which Retro Engine this data is for. Pick one in ••• > Engine." actions:@[]];
        return;
    }
    if (!RL_EngineIncluded(engine)) {
        [self alert:[NSString stringWithFormat:@"%s isn't in this build", RL_EngineTitle(engine)]
               text:@"This version of the app was built without that engine. Pick another engine in ••• > Engine if the game supports it, "
                    @"or install a newer build."
            actions:@[]];
        return;
    }
    if (game.detected.notMania && (engine == RLEngineV5 || engine == RLEngineV5U)) {
        [self alert:@"This RSDKv5 game can't be played"
               text:@"This data isn't Sonic Mania. It looks like Sonic 3 & Knuckles from Sonic Origins, whose game code has never been "
                    @"decompiled. The RSDKv5 / RSDKv5U engines in this app only contain Sonic Mania's game code (from the Sonic Mania "
                    @"Decompilation), so nothing can run this data. Sonic 1, Sonic 2 and Sonic CD from Sonic Origins do work (RSDKv4 / RSDKv3)."
            actions:@[]];
        return;
    }
    BOOL binData = [game.dataName.pathExtension caseInsensitiveCompare:@"bin"] == NSOrderedSame;
    if (game.dataKind != RLDataFolder && binData != (engine == RLEngineV2)) {
        [self alert:@"Data and engine don't match"
               text:binData ? @"Data.bin is RSDKv2 data (Sonic Nexus). Set ••• > Engine to Automatic or RSDKv2."
                            : @"RSDKv2 needs a Data.bin. This game has a .rsdk data pack: set ••• > Engine to Automatic."
            actions:@[]];
        return;
    }
    if (strlen(game.dir.fileSystemRepresentation) > 150) {
        [self alert:@"Folder name too long" text:@"Give this game's folder a shorter name in the Files app, then try again." actions:@[]];
        return;
    }

    BOOL needsScripts = NO;
    for (auto &m : game.mods)
        if (m.active && m.txtScripts)
            needsScripts = YES;
    if (needsScripts && iOS_FindScriptsFolder(RLStd(game.dir)).empty()) {
        __weak RLLibraryViewController *weakSelf = self;
        [self alert:@"Scripts folder missing"
               text:[NSString stringWithFormat:@"A mod you turned on uses scripts. Put the Scripts folder from the RSDK Script Decompilation for this engine in "
                                               @"%@, or that mod won't work.",
                                               game.relativeDir]
            actions:@[
                [UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil],
                [UIAlertAction actionWithTitle:@"Play anyway" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [weakSelf boot:game]; }],
            ]];
        return;
    }
    [self boot:game];
}

- (void)boot:(RLGame *)game
{
    [game markPlayed];
    (self.rootLibrary ?: self).chosen = game; // iOS_RunGameLibrary waits on the main library and returns
}

- (void)addGame
{
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Add a game"
                                                               message:@"Import the game's data file (Data.rsdk or Data.bin) from Files, or make an empty folder and copy the data in yourself."
                                                        preferredStyle:UIAlertControllerStyleActionSheet];
    __weak RLLibraryViewController *weakSelf = self;
    [a addAction:[UIAlertAction actionWithTitle:@"Import Data File…" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [weakSelf importDataFile]; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Empty Game Folder…" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [weakSelf addEmptyGame]; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.barButtonItem = self.navigationItem.rightBarButtonItems.firstObject;
    [self presentViewController:a animated:YES completion:nil];
}

- (void)importDataFile
{
    // .rsdk / .bin have no system type: allow any data file, check it after picking
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initWithDocumentTypes:@[ @"public.data", @"public.item" ]
                                                                                                    inMode:UIDocumentPickerModeImport];
    picker.delegate                        = self;
    picker.allowsMultipleSelection         = NO;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls
{
    NSURL *url = urls.firstObject;
    if (!url)
        return;
    NSString *ext = url.pathExtension.lowercaseString;
    // Android APKs ship the data as Data.rsdk.xmf (the extension only stops the APK from compressing it)
    BOOL xmf = [ext isEqualToString:@"xmf"];
    if (xmf) {
        NSString *inner = url.URLByDeletingPathExtension.pathExtension.lowercaseString;
        ext             = [inner isEqualToString:@"bin"] ? @"bin" : @"rsdk";
        BOOL sc         = [url startAccessingSecurityScopedResource];
        NSFileHandle *fh = [NSFileHandle fileHandleForReadingFromURL:url error:nil];
        NSData *head    = [fh readDataOfLength:2];
        [fh closeFile];
        if (sc)
            [url stopAccessingSecurityScopedResource];
        if (head.length == 2 && ((const char *)head.bytes)[0] == 'P' && ((const char *)head.bytes)[1] == 'K') {
            [self alert:@"Unzip this file first"
                   text:@"This .xmf is a compressed archive. Open it in the Files app (tap it to unzip), then import the file inside."
                actions:@[]];
            return;
        }
    }
    if (![ext isEqualToString:@"rsdk"] && ![ext isEqualToString:@"bin"]) {
        [self alert:@"Not a game data file" text:@"Pick a Data.rsdk (RSDKv3, v4, v5), Data.bin (RSDKv2) or Data.rsdk.xmf (Android) file." actions:@[]];
        return;
    }
    BOOL scoped     = [url startAccessingSecurityScopedResource];
    bool notMania   = false;
    RLEngine engine = RL_DetectFile(RLStd(url.path), &notMania);
    NSString *tmp   = [NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]];
    NSError *err    = nil;
    BOOL copied     = [[NSFileManager defaultManager] copyItemAtURL:url toURL:[NSURL fileURLWithPath:tmp] error:&err];
    if (scoped)
        [url stopAccessingSecurityScopedResource];
    if (!copied) {
        [self alert:@"Couldn't import" text:err.localizedDescription ?: @"The file couldn't be copied." actions:@[]];
        return;
    }
    NSString *original = url.lastPathComponent;
    NSString *base     = original.stringByDeletingPathExtension;
    if (xmf && base.pathExtension.length)
        base = base.stringByDeletingPathExtension;
    NSString *guess    = [base caseInsensitiveCompare:@"Data"] == NSOrderedSame ? @"" : base;
    BOOL origins       = [original.lowercaseString containsString:@"origins"];

    UIAlertController *a = [UIAlertController
        alertControllerWithTitle:@"Name this game"
                         message:[NSString stringWithFormat:@"%@ looks like %s data%@.", original, RL_EngineTitle(engine),
                                                            notMania ? @" - but NOT Sonic Mania (Sonic 3 & Knuckles from Origins can't be played)" : @""]
                  preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.text                   = guess;
        tf.placeholder            = @"Game name";
        tf.autocapitalizationType = UITextAutocapitalizationTypeWords;
    }];
    __weak RLLibraryViewController *weakSelf = self;
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel"
                                          style:UIAlertActionStyleCancel
                                        handler:^(UIAlertAction *x) { [[NSFileManager defaultManager] removeItemAtPath:tmp error:nil]; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Add"
                                          style:UIAlertActionStyleDefault
                                        handler:^(UIAlertAction *x) {
                                            NSString *name = a.textFields.firstObject.text;
                                            if (!name.length)
                                                name = engine == RLEngineV2 ? @"Sonic Nexus" : @"New Game";
                                            RLGame *game = [weakSelf createGameNamed:name quiet:YES];
                                            if (!game) {
                                                [[NSFileManager defaultManager] removeItemAtPath:tmp error:nil];
                                                return;
                                            }
                                            NSString *dest = [game.dir stringByAppendingPathComponent:ext.length && [ext isEqualToString:@"bin"] ? @"Data.bin" : @"Data.rsdk"];
                                            NSError *moveErr = nil;
                                            if (![[NSFileManager defaultManager] moveItemAtPath:tmp toPath:dest error:&moveErr]) {
                                                [weakSelf alert:@"Couldn't import" text:moveErr.localizedDescription ?: @"" actions:@[]];
                                                return;
                                            }
                                            game.json[@"importedFrom"] = original;
                                            if (origins)
                                                game.json[@"origins"] = @"on";
                                            [game saveJSON];
                                            [game refreshData];
                                            [weakSelf reloadGames];
                                        }]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)addEmptyGame
{
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Add a game"
                                                               message:@"Makes a folder for it in Games. Then copy the game's Data.rsdk into "
                                                                       @"that folder with the Files app."
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder            = @"Game name";
        tf.autocapitalizationType = UITextAutocapitalizationTypeWords;
    }];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    __weak RLLibraryViewController *weakSelf = self;
    [a addAction:[UIAlertAction actionWithTitle:@"Add"
                                          style:UIAlertActionStyleDefault
                                        handler:^(UIAlertAction *x) { [weakSelf createGameNamed:a.textFields.firstObject.text quiet:NO]; }]];
    [self presentViewController:a animated:YES completion:nil];
}

- (RLGame *)createGameNamed:(NSString *)rawName quiet:(BOOL)quiet
{
    NSString *name = [rawName stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSCharacterSet *bad = [NSCharacterSet characterSetWithCharactersInString:@"/\\:*?\"<>|"];
    name           = [[name componentsSeparatedByCharactersInSet:bad] componentsJoinedByString:@" "];
    name           = [name stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@" ."]];
    if (name.length > 48)
        name = [name substringToIndex:48];
    if (!name.length)
        return nil;

    NSString *gamesDir = [self.docs stringByAppendingPathComponent:RLGamesFolder];
    NSString *folder   = name;
    for (int i = 2; [[NSFileManager defaultManager] fileExistsAtPath:[gamesDir stringByAppendingPathComponent:folder]]; ++i)
        folder = [NSString stringWithFormat:@"%@ %d", name, i];
    NSString *dir = [gamesDir stringByAppendingPathComponent:folder];
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath:[dir stringByAppendingPathComponent:@"mods"] withIntermediateDirectories:YES attributes:nil error:nil];
    [fm createDirectoryAtPath:[dir stringByAppendingPathComponent:@"saves"] withIntermediateDirectories:YES attributes:nil error:nil];
    RLGame *game = [RLGame gameAt:dir root:NO];
    game.name    = name;
    [self reloadGames];
    if (quiet)
        return game;
    [self alert:@"Folder ready"
           text:[NSString stringWithFormat:@"Now copy the game's Data.rsdk into:\n\n%@\n\nThen come back here; the library updates by itself.", game.relativeDir]
        actions:@[]];
    return game;
}

- (void)showHelp
{
    [self alert:@"How the library works"
           text:@"Every Retro Engine decompilation in one app: RSDKv2, v3, v4, v4+, v5 and v5U. Each game is a folder in Files > On My iPhone > "
                @"All RSDK > Games with its own Data.rsdk / Data.bin. Tap + to import one; the badge shows the engine (change it in ••• > Engine).\n\n"
                @"Sonic Origins data: Sonic 1/2 run on RSDKv4, Sonic CD on RSDKv3 (••• > Origins Data). Sonic 3 & Knuckles from Origins can't be "
                @"played (its code isn't decompiled).\n\n"
                @"Tap a game to play it. Tap ••• to rename it, change its icon, banner and logo, or turn its mods on and off. "
                @"Each game keeps its own saves (saves folder), settings and mods (mods folder).\n\n"
                @"Sonic Origins: put all its .rsdk files in one Games folder; its card opens a group with one card per game.\n\n"
                @"In a game, the small pause button at the top centre opens Resume / Restart Game / Back to Library. Restart and Back "
                @"to Library close the app; open it again from the Home Screen.\n\n"
                
                @"Music button (♪): loop your own track in the library. Choose Music, turn it on or off, set the volume or remove it. "
                @"It plays the audio file in All RSDK > Launcher (.ogg, .mp3, .m4a or .wav) and stops when a game starts. No music comes with the app."
        actions:@[]];
}

@end

// ---------------------------------------------------------------------------------------------

@interface RLNavigationController : UINavigationController
@end

@implementation RLNavigationController
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskLandscape; }
- (BOOL)prefersStatusBarHidden { return YES; }
- (BOOL)prefersHomeIndicatorAutoHidden { return YES; }
@end

bool iOS_RunGameLibrary(const std::string &docs, IOSGameChoice *choice)
{
    if (!choice)
        return false;

    @autoreleasepool {
        RLDocsDir                        = RLNS(docs);
        RLLibraryViewController *library = [[RLLibraryViewController alloc] initWithDocs:RLNS(docs)];
        RLNavigationController *nav      = [[RLNavigationController alloc] initWithRootViewController:library];
        nav.navigationBar.prefersLargeTitles = NO;
        nav.navigationBar.barStyle           = UIBarStyleBlack;
        // see-through top bar over the background art; inner screens keep a normal bar
        UINavigationBarAppearance *clear = [[UINavigationBarAppearance alloc] init];
        [clear configureWithTransparentBackground];
        library.navigationItem.standardAppearance   = clear;
        library.navigationItem.scrollEdgeAppearance = clear;
        library.navigationItem.compactAppearance    = clear;

        UIWindow *window                  = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
        window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        window.rootViewController         = nav;
        window.windowLevel                = UIWindowLevelNormal + 1;
        [window makeKeyAndVisible];
        LauncherMusic_Start(RLNS(docs)); // optional music from Documents/Launcher, none bundled

        // Block SDL_main until a game is picked, letting UIKit run (SDL's UIKit message boxes do the same)
        while (!library.chosen) {
            @autoreleasepool {
                [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
            }
        }

        LauncherMusic_Stop(); // release the music player before the engine opens SDL audio

        RLGame *game       = library.chosen;
        choice->root       = RLStd(game.dir);
        choice->saves      = RLStd(game.savesDir);
        choice->name       = RLStd(game.name);
        choice->legacyRoot = game.isRoot;
        choice->engine     = game.engine;
        choice->origins    = game.originsEffective;

        if (nav.presentedViewController)
            [nav dismissViewControllerAnimated:NO completion:nil];
        // the library window must not sit over the engine's SDL window: hide it, drop it below normal level and stop
        // it from taking touches (the engine's window becomes key when SDL shows it)
        window.userInteractionEnabled = NO;
        window.hidden                 = YES;
        window.windowLevel            = UIWindowLevelNormal - 1;
        window.rootViewController     = nil;
    }
    return true;
}
