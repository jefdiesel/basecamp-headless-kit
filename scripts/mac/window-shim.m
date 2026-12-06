// window-shim.m: resize the test Basecamp's window from inside the process, so resizing needs no
// Accessibility permission (System Events shows an untrusted script zero windows on macOS 15).
// Loaded with prefs-shim.c into one dylib (bc-run-mac.sh builds it). Polls $BHK_WINDOW_FILE twice a
// second; when its "W H" (points) changes, the largest visible window gets that size, top-left at 20,40.
// Without BHK_WINDOW_FILE it does nothing.
#import <AppKit/AppKit.h>

static NSString *lastSpec;

static void apply(void) {
    const char *path = getenv("BHK_WINDOW_FILE");
    if (!path) return;
    NSString *spec = [[NSString stringWithContentsOfFile:@(path) encoding:NSUTF8StringEncoding error:nil]
                         stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (spec.length == 0 || [spec isEqualToString:lastSpec]) return;
    NSArray *parts = [spec componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if (parts.count < 2) return;
    CGFloat w = [parts[0] doubleValue], h = [parts[1] doubleValue];
    if (w < 1 || h < 1) return;
    NSWindow *best = nil;   // the main window: the largest visible one (Basecamp's other windows are small)
    for (NSWindow *win in NSApp.windows)
        if (win.visible && (!best || win.frame.size.width * win.frame.size.height >
                                     best.frame.size.width * best.frame.size.height)) best = win;
    if (!best) return;      // not shown yet: try again next tick
    NSRect screen = (best.screen ?: NSScreen.mainScreen).frame;   // AppKit origin is bottom-left
    [best setFrame:NSMakeRect(screen.origin.x + 20, NSMaxY(screen) - 40 - h, w, h) display:YES];
    lastSpec = spec;
    NSLog(@"[window-shim] resized to %@", spec);
}

static void tick(void) {
    apply();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 500 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ tick(); });
}

__attribute__((constructor)) static void start(void) {
    if (!getenv("BHK_WINDOW_FILE")) return;
    dispatch_async(dispatch_get_main_queue(), ^{ tick(); });   // runs once Qt's event loop is up
}
