#import "page.h"
#import <Quartz/Quartz.h>

@interface Preview : NSResponder <NSApplicationDelegate, QLPreviewPanelDataSource>
@property NSArray<NSURL *> *files;
@property NSInteger first;
@end

@implementation Preview
- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    NSApp.nextResponder = self;
    [NSApp activateIgnoringOtherApps:YES];
    QLPreviewPanel *panel = QLPreviewPanel.sharedPreviewPanel;
    [NSNotificationCenter.defaultCenter addObserverForName:NSWindowWillCloseNotification object:panel queue:nil usingBlock:^(NSNotification *closed) {
        [NSApp hide:nil];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 300 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ [NSApp terminate:nil]; });
    }];
    [panel updateController];
    [panel makeKeyAndOrderFront:nil];
}
- (BOOL)acceptsPreviewPanelControl:(QLPreviewPanel *)panel { return YES; }
- (void)beginPreviewPanelControl:(QLPreviewPanel *)panel {
    panel.dataSource = self;
    panel.currentPreviewItemIndex = self.first;
}
- (void)endPreviewPanelControl:(QLPreviewPanel *)panel { panel.dataSource = nil; }
- (NSInteger)numberOfPreviewItemsInPreviewPanel:(QLPreviewPanel *)panel { return (NSInteger)self.files.count; }
- (id<QLPreviewItem>)previewPanel:(QLPreviewPanel *)panel previewItemAtIndex:(NSInteger)index { return self.files[(NSUInteger)index]; }
@end

int run_preview(int count, char **words) {
    Preview *preview = [Preview new];
    NSMutableArray<NSURL *> *files = [NSMutableArray array];
    for (int i = 1; i < count; i++) [files addObject:[NSURL fileURLWithFileSystemRepresentation:words[i] isDirectory:NO relativeToURL:nil]];
    if (files.count == 0) return 1;
    preview.files = files;
    preview.first = MAX(0, MIN(atoi(words[0]), (int)files.count - 1));
    NSApplication.sharedApplication.activationPolicy = NSApplicationActivationPolicyAccessory;
    NSApp.delegate = preview;
    [NSApp run];
    return 0;
}

static NSTask *task;

static void close_preview(void) {
    if (task.running) [task terminate];
}

bool open_preview(NSArray<NSString *> *files, NSUInteger first) {
    if (task) close_preview();
    else atexit(close_preview);
    task = [NSTask new];
    task.executableURL = NSBundle.mainBundle.executableURL;
    task.arguments = [@[@"--preview", @(first).stringValue] arrayByAddingObjectsFromArray:files];
    task.standardInput = task.standardOutput = task.standardError = NSFileHandle.fileHandleWithNullDevice;
    return [task launchAndReturnError:nil];
}
