// vdisplay — a headless virtual display for background UI checks.
//
// Creates a display with the private CGVirtualDisplay API. The display exists
// only while this process runs, and the process exits by itself after
// --timeout seconds, so a forgotten run cannot keep the display (and anything
// macOS moved onto it) around. Developer tool only: never link this into the app.
//
// Build: clang -fobjc-arc -framework Foundation -framework CoreGraphics \
//          .claude/skills/headless-ui-test/vdisplay.m -o <out>/vdisplay
// Usage: vdisplay [--width 1440] [--height 900] [--timeout 600]
// Prints one line: pid=<pid> displayID=<id> index=<n> origin=<x>,<y> size=<w>x<h>
// `index` is the number for `screencapture -D` at that moment. Other sessions
// can add or remove displays, which shifts it, so look it up again before each
// capture: `vdisplay --index <displayID>` prints the current index, or exits 1
// when the display is gone.
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#include <fcntl.h>
#include <sys/file.h>
#include <sys/stat.h>

@class CGVirtualDisplay;

@interface CGVirtualDisplayDescriptor : NSObject
@property (retain, nonatomic) dispatch_queue_t queue;
@property (retain, nonatomic) NSString *name;
@property (nonatomic) unsigned int maxPixelsHigh;
@property (nonatomic) unsigned int maxPixelsWide;
@property (nonatomic) CGSize sizeInMillimeters;
@property (nonatomic) unsigned int productID;
@property (nonatomic) unsigned int vendorID;
@property (nonatomic) unsigned int serialNum;
@property (copy, nonatomic) void (^terminationHandler)(id, CGVirtualDisplay *);
@end

@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(unsigned int)width height:(unsigned int)height refreshRate:(double)refreshRate;
@end

@interface CGVirtualDisplaySettings : NSObject
@property (retain, nonatomic) NSArray<CGVirtualDisplayMode *> *modes;
@property (nonatomic) unsigned int hiDPI;
@end

@interface CGVirtualDisplay : NSObject
@property (readonly, nonatomic) CGDirectDisplayID displayID;
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)descriptor;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)settings;
@end

static const char *argValue(int argc, const char *argv[], const char *name, const char *fallback) {
    for (int i = 1; i + 1 < argc; i++) {
        if (strcmp(argv[i], name) == 0) return argv[i + 1];
    }
    return fallback;
}

static uint32_t activeDisplays(CGDirectDisplayID ids[32]) {
    uint32_t count = 0;
    CGGetActiveDisplayList(32, ids, &count);
    return count;
}

// 1-based position in the active display list (the `screencapture -D` number), or 0.
static int displayIndex(CGDirectDisplayID did) {
    CGDirectDisplayID list[32];
    uint32_t count = activeDisplays(list);
    for (uint32_t i = 0; i < count; i++) if (list[i] == did) return (int)i + 1;
    return 0;
}

// The serial number is a slot from a small fixed pool, never a value that
// changes per run. macOS keys a display's identity on vendor, product, and
// serial, and writes a color profile to /Library/ColorSync/Profiles/Displays
// for each new identity, which it never deletes. A serial per run (the PID)
// left hundreds of profiles there, and ColorSync rereads all of them on every
// display change, which kept its processes at high CPU for hours.
//
// Each slot is a lock file that this process holds until it exits (the kernel
// drops the lock even after a crash or a kill), so parallel sessions get
// different serials and therefore separate displays. The file is opened
// read-only: flock needs no write access, so a file that another account
// created (mode 0644 under the usual umask) still works for every account.
static const int kSlotCount = 8;

static int claimSlot(void) {
    for (int slot = 1; slot <= kSlotCount; slot++) {
        char path[64];
        snprintf(path, sizeof path, "/tmp/vdisplay-slot-%d.lock", slot);
        // O_NONBLOCK and O_NOFOLLOW: a pipe or a link at this path must not
        // stop or redirect the open. Use only a regular file.
        int fd = open(path, O_RDONLY | O_CREAT | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW, 0644);
        if (fd < 0) {
            fprintf(stderr, "vdisplay: cannot open %s: %s\n", path, strerror(errno));
            continue;
        }
        struct stat st;
        if (fstat(fd, &st) != 0 || !S_ISREG(st.st_mode)) {
            fprintf(stderr, "vdisplay: cannot open %s: not a regular file\n", path);
            close(fd);
            continue;
        }
        if (flock(fd, LOCK_EX | LOCK_NB) == 0) return slot; // keep fd open: it holds the lock
        close(fd);
    }
    return 0;
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        const char *lookup = argValue(argc, argv, "--index", NULL);
        if (lookup) {
            int index = displayIndex((CGDirectDisplayID)strtoul(lookup, NULL, 10));
            if (!index) { fprintf(stderr, "vdisplay: display %s is gone\n", lookup); return 1; }
            printf("%d\n", index);
            return 0;
        }

        unsigned int w = (unsigned int)atoi(argValue(argc, argv, "--width", "1440"));
        unsigned int h = (unsigned int)atoi(argValue(argc, argv, "--height", "900"));
        int timeout = atoi(argValue(argc, argv, "--timeout", "600"));
        if (timeout <= 0) { fprintf(stderr, "vdisplay: --timeout must be > 0\n"); return 1; }

        int slot = claimSlot();
        if (!slot) {
            fprintf(stderr, "vdisplay: no free display slot (all %d are in use or cannot be opened)\n", kSlotCount);
            return 1;
        }

        CGVirtualDisplayDescriptor *d = [CGVirtualDisplayDescriptor new];
        d.queue = dispatch_get_main_queue();
        d.name = @"Headless Test Display";
        d.maxPixelsWide = w * 2;
        d.maxPixelsHigh = h * 2;
        d.sizeInMillimeters = CGSizeMake(w * 25.4 / 110.0, h * 25.4 / 110.0);
        d.vendorID = 0xEEEE;
        d.productID = 0x1234;
        d.serialNum = (unsigned int)slot;
        d.terminationHandler = ^(id a, CGVirtualDisplay *b) { exit(0); };

        CGVirtualDisplay *display = [[CGVirtualDisplay alloc] initWithDescriptor:d];
        if (!display) { fprintf(stderr, "vdisplay: could not create display\n"); return 1; }

        CGVirtualDisplaySettings *s = [CGVirtualDisplaySettings new];
        s.hiDPI = 1;
        s.modes = @[[[CGVirtualDisplayMode alloc] initWithWidth:w height:h refreshRate:60]];
        if (![display applySettings:s]) { fprintf(stderr, "vdisplay: could not apply settings\n"); return 1; }

        CGDirectDisplayID did = display.displayID;

        // Put the display on the side of the screen layout the Dock does not
        // use. The Dock moves to an outer display on its own edge, so a display
        // below a bottom Dock (or right of a right-side Dock) takes it.
        CGRect all = CGRectNull;
        CGDirectDisplayID ids[32];
        uint32_t n = activeDisplays(ids);
        for (uint32_t i = 0; i < n; i++) {
            if (ids[i] != did) all = CGRectUnion(all, CGDisplayBounds(ids[i]));
        }
        NSString *dock = [[NSUserDefaults alloc] initWithSuiteName:@"com.apple.dock"].dictionaryRepresentation[@"orientation"];
        int32_t x = [dock isEqualToString:@"right"] ? (int32_t)(CGRectGetMinX(all) - w) : (int32_t)CGRectGetMaxX(all);
        int32_t y = (int32_t)CGDisplayBounds(CGMainDisplayID()).origin.y;

        // If macOS rejects the placement, stop: a display left where macOS put
        // it can take the Dock.
        CGDisplayConfigRef cfg;
        if (CGBeginDisplayConfiguration(&cfg) != kCGErrorSuccess) {
            fprintf(stderr, "vdisplay: could not configure the display layout\n");
            return 1;
        }
        if (CGConfigureDisplayOrigin(cfg, did, x, y) != kCGErrorSuccess) {
            CGCancelDisplayConfiguration(cfg);
            fprintf(stderr, "vdisplay: could not place the display\n");
            return 1;
        }
        if (CGCompleteDisplayConfiguration(cfg, kCGConfigureForSession) != kCGErrorSuccess) {
            fprintf(stderr, "vdisplay: could not apply the display layout\n");
            return 1;
        }

        // Report the screencapture -D index after macOS settles the layout.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            CGRect b = CGDisplayBounds(did);
            printf("pid=%d displayID=%u index=%d origin=%d,%d size=%dx%d\n", getpid(), did, displayIndex(did),
                   (int)b.origin.x, (int)b.origin.y, (int)b.size.width, (int)b.size.height);
            fflush(stdout);
        });

        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)timeout * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            fprintf(stderr, "vdisplay: timeout after %d s, removing display\n", timeout);
            exit(0);
        });
        dispatch_main();
    }
}
