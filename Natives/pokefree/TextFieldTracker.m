#import "TextFieldTracker.h"

// Extra touch margin around a text field, in GUI pixels
static const CGFloat kMarginGui = 4;

@implementation TextFieldTracker

+ (NSString *)stateFilePath {
    return [NSTemporaryDirectory() stringByAppendingPathComponent:@"pokefree_textfields.txt"];
}

/// Same rule as Minecraft's automatic GUI scale
+ (CGFloat)autoGuiScaleForWidth:(int)width height:(int)height {
    int scale = 1;
    while (width / (scale + 1) >= 320 && height / (scale + 1) >= 240) scale++;
    return scale;
}

+ (BOOL)isOnTextFieldX:(CGFloat)x y:(CGFloat)y windowWidth:(int)width windowHeight:(int)height {
    NSString *body = [NSString stringWithContentsOfFile:[self stateFilePath] encoding:NSUTF8StringEncoding error:nil];
    if (body.length == 0) return NO;
    body = [body stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSRange bar = [body rangeOfString:@"|"];
    if (bar.location == NSNotFound) return NO;

    CGFloat scale = [[body substringToIndex:bar.location] doubleValue];
    NSString *list = [body substringFromIndex:bar.location + 1];
    if (list.length == 0) return NO;
    if (scale <= 0) scale = [self autoGuiScaleForWidth:width height:height];

    for (NSString *item in [list componentsSeparatedByString:@";"]) {
        NSArray<NSString *> *p = [item componentsSeparatedByString:@","];
        if (p.count != 4) continue;
        CGFloat rx = (p[0].doubleValue - kMarginGui) * scale;
        CGFloat ry = (p[1].doubleValue - kMarginGui) * scale;
        CGFloat rw = (p[2].doubleValue + 2 * kMarginGui) * scale;
        CGFloat rh = (p[3].doubleValue + 2 * kMarginGui) * scale;
        if (x >= rx && y >= ry && x <= rx + rw && y <= ry + rh) return YES;
    }
    return NO;
}

@end
