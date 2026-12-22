#import "ChatCommandSender.h"
#import "utils.h"
#include "glfw_keycodes.h"

// Time given to Minecraft to open the chat screen (slow devices need more)
static const double kChatOpenDelay = 0.28;
static const double kKeyHold = 0.035;
static const double kCharDelay = 0.006;
static const double kBeforeEnter = 0.09;

static BOOL sBusy = NO;

@implementation ChatCommandSender

+ (void)after:(double)seconds run:(dispatch_block_t)block {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), block);
}

+ (void)send:(NSString *)command {
    NSString *text = [command stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (text.length == 0 || sBusy) return;
    sBusy = YES;

    double t = 0;
    // In game: open the chat first. If a screen (ex: the chat) is already open, type directly.
    if (isGrabbing == JNI_TRUE) {
        [self after:t run:^{ CallbackBridge_nativeSendKey(GLFW_KEY_T, 0, 1, 0); }];
        t += kKeyHold;
        [self after:t run:^{ CallbackBridge_nativeSendKey(GLFW_KEY_T, 0, 0, 0); }];
        t += kChatOpenDelay;
    }

    for (NSUInteger i = 0; i < text.length; i++) {
        unichar c = [text characterAtIndex:i];
        [self after:t run:^{ CallbackBridge_nativeSendChar(c); }];
        t += kCharDelay;
    }

    t += kBeforeEnter;
    [self after:t run:^{ CallbackBridge_nativeSendKey(GLFW_KEY_ENTER, 0, 1, 0); }];
    t += kKeyHold;
    [self after:t run:^{
        CallbackBridge_nativeSendKey(GLFW_KEY_ENTER, 0, 0, 0);
        sBusy = NO;
    }];
}

@end
