#import <Cocoa/Cocoa.h>
#import "LegacyBridge.h"

@interface AutoOCLegacyAppDelegate : NSObject <NSApplicationDelegate>
@property(nonatomic,strong) NSWindow *window;
@end
@implementation AutoOCLegacyAppDelegate
- (void)applicationDidFinishLaunching:(NSNotification *)n {
    LegacyBridgeController *controller=[[LegacyBridgeController alloc] init];
    self.window=[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,1000,700)
        styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskMiniaturizable|NSWindowStyleMaskResizable
        backing:NSBackingStoreBuffered defer:NO];
    self.window.title=@"AutoOC 1.0";self.window.minSize=NSMakeSize(660,500);
    self.window.contentViewController=controller;
    [self.window center];[self.window makeKeyAndOrderFront:nil];[NSApp activateIgnoringOtherApps:YES];
}
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender {return YES;}
@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSApplication *app=[NSApplication sharedApplication];
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];
        AutoOCLegacyAppDelegate *delegate=[AutoOCLegacyAppDelegate new];app.delegate=delegate;
        NSMenu *bar=[NSMenu new];NSMenuItem *appItem=[NSMenuItem new];[bar addItem:appItem];
        NSMenu *menu=[NSMenu new];[menu addItemWithTitle:@"Quit AutoOC" action:@selector(terminate:) keyEquivalent:@"q"];
        appItem.submenu=menu;app.mainMenu=bar;[app run];
    }return 0;
}
