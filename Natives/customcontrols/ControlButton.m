#import "ControlButton.h"
#import "ControlJoystick.h"
#import "ControlLayout.h"
#import "CustomControlsUtils.h"
#import "NSPredicateUtilitiesExternal.h"
#import "../LauncherPreferences.h"
#import "../utils.h"

#import <objc/runtime.h>
#import <CoreText/CoreText.h>

#define MIN_DISTANCE 8.0

#define INSERT_VALUE(KEY, VALUE) \
  string = [string stringByReplacingOccurrencesOfString:[NSString stringWithFormat:@"${%@}", @(KEY)] withString:VALUE];

#pragma mark - Pokefree "Minecraft mobile" look

static const int kPFDefaultAccent = (int)0xFF5FD35B; // Bedrock green

/// Minecraft font shipped in the app bundle (fonts/minecraft_ten.ttf), registered once.
static UIFont *PFMinecraftFont(CGFloat size) {
    static NSString *fontName;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *path = [NSBundle.mainBundle pathForResource:@"minecraft_ten" ofType:@"ttf" inDirectory:@"fonts"];
        if (!path) return;
        CGDataProviderRef provider = CGDataProviderCreateWithFilename(path.fileSystemRepresentation);
        if (!provider) return;
        CGFontRef font = CGFontCreateWithDataProvider(provider);
        CGDataProviderRelease(provider);
        if (!font) return;
        CFErrorRef error = NULL;
        CTFontManagerRegisterGraphicsFont(font, &error);
        if (error) CFRelease(error);
        CFStringRef psName = CGFontCopyPostScriptName(font);
        if (psName) fontName = (__bridge_transfer NSString *)psName;
        CGFontRelease(font);
    });
    UIFont *font = fontName ? [UIFont fontWithName:fontName size:size] : nil;
    return font ?: [UIFont boldSystemFontOfSize:size];
}

/// Icons shipped in the app bundle (controlicons/<name>.png). Coloured icons keep their colours.
static UIImage *PFIcon(NSString *name) {
    if (![name isKindOfClass:NSString.class] || name.length == 0) return nil;
    static NSCache *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSCache new]; });
    UIImage *image = [cache objectForKey:name];
    if (image) return image;
    NSString *path = [NSBundle.mainBundle pathForResource:name ofType:@"png" inDirectory:@"controlicons"];
    image = path ? [UIImage imageWithContentsOfFile:path] : nil;
    if (image) [cache setObject:image forKey:name];
    return image;
}

static UIColor *PFColorWithAlpha(UIColor *color, CGFloat alpha) {
    return [color colorWithAlphaComponent:alpha];
}

@implementation ControlButton

+ (void)load {
    Class NSPredicateUtilities = objc_getMetaClass("_NSPredicateUtilities");

    unsigned int count;
    Method *list = class_copyMethodList(object_getClass(NSPredicateUtilitiesExternal.class), &count);
    for (int i = 0; i < count; i++) {
        Method method = list[i];
        class_addMethod(NSPredicateUtilities, method_getName(method), method_getImplementation(method), method_getTypeEncoding(method));
    }
}

+ (id)buttonWithProperties:(NSMutableDictionary *)propArray {
    //NSLog(@"DBG button prop = %@", propArray);
    ControlButton *instance = [self buttonWithType:UIButtonTypeSystem];
    instance.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    instance.clipsToBounds = YES;
    instance.tintColor = [UIColor whiteColor];
    instance.titleLabel.adjustsFontSizeToFitWidth = YES;
    instance.titleLabel.lineBreakMode = NSLineBreakByCharWrapping;
    instance.titleLabel.numberOfLines = 0;
    instance.titleLabel.textAlignment = NSTextAlignmentCenter;
    instance.properties = propArray;

    return instance;
}

/*
- (id)initWithName:(NSString *)name keycode:(int)keycode rect:(CGRect)rect transparency:(float)transparency {
    CGRect screenBounds = [[UIScreen mainScreen] bounds];
    UIEdgeInsets insets = UIApplication.sharedApplication.windows.firstObject.safeAreaInsets;

    NSMutableDictionary *localProp = [[NSMutableDictionary alloc] init];
    localProp[@"name"] = name;
    localProp[@"dynamicX"] = @((screenBounds.size.width - insets.left - insets.right) / rect.origin.x);
    localProp[@"dynamicY"] = @(screenBounds.size.height / rect.origin.y);
    localProp[@"width"] = @(rect.size.width);
    localProp[@"height"] = @(rect.size.height);
    localProp[@"keycode"] = @(keycode);
    localProp[@"opacity"] = @((100.0 - transparency) / 100.0);
    localProp[@"cornerRadius"] = @(0);

    return [self initWithProperties:localProp];
}
*/

- (void)touchesBegan:(NSSet *)touches withEvent:(UIEvent *)event {
    [super touchesBegan:touches withEvent:event];
    if (!isControlModifiable && [self.properties[@"passThruEnabled"] boolValue]) {
        [currentVC() touchesBegan:touches withEvent:event];
    }
}

- (void)touchesMoved:(NSSet *)touches withEvent:(UIEvent *)event {
    [super touchesMoved:touches withEvent:event];
    if (!isControlModifiable && [self.properties[@"passThruEnabled"] boolValue]) {
        [currentVC() touchesMoved:touches withEvent:event];
    }
}

- (void)touchesEnded:(NSSet *)touches withEvent:(UIEvent *)event {
    [super touchesEnded:touches withEvent:event];
    if (!isControlModifiable && [self.properties[@"passThruEnabled"] boolValue]) {
        [currentVC() touchesEnded:touches withEvent:event];
    }
}

- (void)touchesCancelled:(NSSet *)touches withEvent:(UIEvent *)event {
    [super touchesCancelled:touches withEvent:event];
    if (!isControlModifiable && [self.properties[@"passThruEnabled"] boolValue]) {
        [currentVC() touchesCancelled:touches withEvent:event];
    }
}

- (void)preProcessProperties {
    CGFloat currentScale = [((ControlLayout *)self.superview).layoutDictionary[@"scaledAt"] floatValue];
    CGFloat savedScale = getPrefFloat(@"control.button_scale");
    if (currentScale != savedScale) {
        self.properties[@"width"] = @([self.properties[@"width"] floatValue] * savedScale / currentScale);
        self.properties[@"height"] = @([self.properties[@"height"] floatValue] * savedScale / currentScale);
    }
}

- (NSString *)processFunctions:(NSString *)string {
    NSString *tmpStr;
    CGFloat screenScale = UIScreen.mainScreen.scale;

    // FIXME: on certain iOS versions, we cannot invoke dp: and px: in _NSPredicateUtilities
    // we gotta do direct replaces here

    // float dp(float px) => px / screenScale
    tmpStr = [string stringByReplacingOccurrencesOfString:@"dp(" withString:[NSString stringWithFormat:@"(1.0 / %f * ", screenScale]];

    // float px(float dp) => screenScale * dp
    tmpStr = [tmpStr stringByReplacingOccurrencesOfString:@"px(" withString:[NSString stringWithFormat:@"(%f * ", screenScale]];
    return tmpStr;
}

- (CGFloat)calculateDynamicPos:(NSString *)string {
    CGRect screenBounds = self.superview.bounds;
    NSAssert(self.superview, @"Why is it null");
    CGFloat screenScale = [[UIScreen mainScreen] scale];

    CGFloat screenWidth = dpToPx(screenBounds.size.width);
    CGFloat screenHeight = dpToPx(screenBounds.size.height);
    
    CGFloat width = [self.properties[@"width"] floatValue];
    CGFloat height = [self.properties[@"height"] floatValue];

    // Insert value to ${variable}
    INSERT_VALUE("top", @"0");
    INSERT_VALUE("left", @"0");
    INSERT_VALUE("right", ([NSString stringWithFormat:@"%f", screenWidth - dpToPx(width)]));
    INSERT_VALUE("bottom", ([NSString stringWithFormat:@"%f", screenHeight - dpToPx(height)]));
    INSERT_VALUE("width", ([NSString stringWithFormat:@"%f", width * screenScale]));
    INSERT_VALUE("height", ([NSString stringWithFormat:@"%f", height * screenScale]));
    INSERT_VALUE("screen_width", ([NSString stringWithFormat:@"%f", screenWidth]));
    INSERT_VALUE("screen_height", ([NSString stringWithFormat:@"%f", screenHeight]));
    INSERT_VALUE("margin", ([NSString stringWithFormat:@"%f", 2.0 * screenScale]));
    INSERT_VALUE("preferred_scale", ([NSString stringWithFormat:@"%f", getPrefFloat(@"control.button_scale")]));

    string = [self processFunctions:string];
    // NSLog(@"After insert: %@", string);

    // Calculate, since the dynamic position contains some math equations
    NSExpression *expression = [NSExpression expressionWithFormat:string];
    NSDictionary<NSString*, NSNumber*> *variables = @{@"pi": @(M_PI)};
    return [[expression expressionValueWithObject:variables context:nil] floatValue] / screenScale;
}

// NOTE: Unlike Android's impl, this method uses dp instead of px (no call to dpToPx)
- (NSString *)generateDynamicX:(CGFloat)x {
    CGFloat physicalWidth = self.superview.bounds.size.width;

    if (x + ([self.properties[@"width"] floatValue] / 2.0) > physicalWidth / 2.0) {
        return [NSString stringWithFormat:@"%f  * ${screen_width} - ${width}", (x + [self.properties[@"width"] floatValue]) / physicalWidth];
    } else {
        return [NSString stringWithFormat:@"%f  * ${screen_width}", x / physicalWidth];
    }
}

// NOTE: Unlike Android's impl, this method uses dp instead of px (no call to dpToPx)
- (NSString *)generateDynamicY:(CGFloat)y {
    CGFloat physicalHeight = self.superview.bounds.size.height;

    if (y + ([self.properties[@"height"] floatValue] / 2.0) > physicalHeight / 2.0) {
        return [NSString stringWithFormat:@"%f  * ${screen_height} - ${height}", (y + [self.properties[@"height"] floatValue]) / physicalHeight];
    } else {
        return [NSString stringWithFormat:@"%f  * ${screen_height}", y / physicalHeight];
    }
}

- (void)update {
    NSAssert(self.superview != nil, @"should not be nil");

    self.displayInGame = [self.properties[@"displayInGame"] boolValue];
    self.displayInMenu = [self.properties[@"displayInMenu"] boolValue];

    // net/kdt/pojavlaunch/customcontrols/ControlData.update()
    [self preProcessProperties];

    NSString *propDynamicX = (NSString *) self.properties[@"dynamicX"];
    NSString *propDynamicY = (NSString *) self.properties[@"dynamicY"];

    CGFloat propW = [self.properties[@"width"] floatValue];
    CGFloat propH = [self.properties[@"height"] floatValue];
    float propCornerRadius = [self.properties[@"cornerRadius"] floatValue];
    float propStrokeWidth = [self.properties[@"strokeWidth"] floatValue];
    int propBackgroundColor = [self.properties[@"bgColor"] intValue];
    int propStrokeColor = [self.properties[@"strokeColor"] intValue];

    // Calculate dynamic position
    CGFloat propX = [self calculateDynamicPos:propDynamicX];
    CGFloat propY = [self calculateDynamicPos:propDynamicY];

    // Update other properties
    self.frame = CGRectMake(propX, propY, propW, propH);
    self.alpha = [self.properties[@"opacity"] floatValue];
    self.alpha = MAX(self.alpha, isControlModifiable ? 0.1 : 0.01);
    self.backgroundColor = convertARGB2UIColor(propBackgroundColor);
    if ([self.properties[@"isToggle"] boolValue]) {
        self.savedBackgroundColor = self.backgroundColor;
    }

    self.layer.borderColor = [convertARGB2UIColor(propStrokeColor) CGColor];
    self.layer.cornerRadius = MIN(self.frame.size.width, self.frame.size.height) / 200.0 * propCornerRadius;
    self.layer.borderWidth = propStrokeWidth;

    // Pokefree: the button is drawn in drawRect: (Minecraft mobile look)
    if ([self usesMobileStyle]) {
        self.backgroundColor = UIColor.clearColor;
        self.layer.borderWidth = 0;
        self.layer.cornerRadius = 0;
        self.opaque = NO;
        self.contentMode = UIViewContentModeRedraw;
        self.iconImage = PFIcon(self.properties[@"icon"]);
        self.titleLabel.font = PFMinecraftFont(14);
        self.titleLabel.shadowOffset = CGSizeMake(1, 1);
        [self setTitleShadowColor:[UIColor colorWithWhite:0.23 alpha:1] forState:UIControlStateNormal];
        [self updateContentInsets];
        [self setNeedsDisplay];
    }

    [UIView performWithoutAnimation:^{
        // With an icon, the label is drawn by hand (beside the icon on wide buttons)
        [self setTitle:(self.iconImage && [self usesMobileStyle]) ? @"" : self.properties[@"name"] forState:UIControlStateNormal];
        [self layoutIfNeeded];
    }];
}

#pragma mark - Pokefree drawing

- (BOOL)usesMobileStyle {
    return ![self isKindOfClass:ControlJoystick.class];
}

- (BOOL)isPressedVisual {
    return self.isToggleOn || (self.savedBackgroundColor == nil && self.highlighted);
}

- (CGFloat)depth {
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    return MAX(2.0, MIN(w, h) * 0.07);
}

- (void)updateContentInsets {
    CGFloat d = [self depth];
    // Keep the title centered on the face, which moves down when pressed
    self.contentEdgeInsets = [self isPressedVisual] ? UIEdgeInsetsMake(d, 0, 0, 0) : UIEdgeInsetsMake(0, 0, d, 0);
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    if ([self usesMobileStyle]) {
        [self updateContentInsets];
        [self setNeedsDisplay];
    }
}

- (void)setIsToggleOn:(BOOL)isToggleOn {
    _isToggleOn = isToggleOn;
    if ([self usesMobileStyle]) {
        [self updateContentInsets];
        [self setNeedsDisplay];
    }
}

- (void)drawRect:(CGRect)rect {
    if (![self usesMobileStyle]) {
        [super drawRect:rect];
        return;
    }
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    if (w <= 0 || h <= 0) return;

    BOOL pressed = [self isPressedVisual];
    CGFloat depth = [self depth];
    CGFloat faceTop = pressed ? depth : 0;
    CGFloat faceBottom = h - (pressed ? 0 : depth);
    CGFloat faceH = faceBottom - faceTop;
    CGFloat radius = MIN(MIN(w, h) / 200.0 * [self.properties[@"cornerRadius"] floatValue], MIN(w, faceH) / 2.0);
    BOOL round = radius >= MIN(w, faceH) / 2.0 * 0.8;

    int accentARGB = [self.properties[@"accentColor"] intValue];
    UIColor *accent = convertARGB2UIColor(accentARGB != 0 ? accentARGB : kPFDefaultAccent);
    UIColor *body = convertARGB2UIColor([self.properties[@"bgColor"] intValue]);
    CGFloat bodyAlpha = 0;
    [body getRed:nil green:nil blue:nil alpha:&bodyAlpha];
    if (bodyAlpha < 0.25) body = PFColorWithAlpha(body, 0.25);

    // 1. Thickness under the face
    if (!pressed) {
        [[UIColor colorWithWhite:0.06 alpha:0.6] setFill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, depth, w, h - depth) cornerRadius:radius] fill];
    }

    // 2. Face
    CGRect face = CGRectMake(0, faceTop, w, faceH);
    UIBezierPath *facePath = [UIBezierPath bezierPathWithRoundedRect:face cornerRadius:radius];
    [body setFill];
    [facePath fill];

    // 3. Pressed / toggled glow
    if (pressed) {
        [PFColorWithAlpha(accent, self.isToggleOn ? 0.5 : 0.38) setFill];
        [facePath fill];
    }

    // 4. Bevel (not on round buttons: a straight line would stick out of the circle)
    if (!round) {
        CGFloat bevel = 1.5;
        CGFloat inset = MAX(radius * 0.6, bevel);
        CGContextRef ctx = UIGraphicsGetCurrentContext();
        CGContextSaveGState(ctx);
        [facePath addClip];
        UIBezierPath *line = [UIBezierPath bezierPath];
        line.lineWidth = bevel;
        [line moveToPoint:CGPointMake(inset, faceTop + bevel / 2)];
        [line addLineToPoint:CGPointMake(w - inset, faceTop + bevel / 2)];
        [[UIColor colorWithWhite:1 alpha:pressed ? 0.2 : 0.4] setStroke];
        [line stroke];
        UIBezierPath *bottom = [UIBezierPath bezierPath];
        bottom.lineWidth = bevel;
        [bottom moveToPoint:CGPointMake(inset, faceBottom - bevel / 2)];
        [bottom addLineToPoint:CGPointMake(w - inset, faceBottom - bevel / 2)];
        [[UIColor colorWithWhite:0 alpha:0.33] setStroke];
        [bottom stroke];
        CGContextRestoreGState(ctx);
    }

    // 5. Outline: user stroke if set, else thin dark border (accent when toggled)
    CGFloat userStroke = [self.properties[@"strokeWidth"] floatValue];
    CGFloat stroke = userStroke > 0 ? userStroke : 1.0;
    UIColor *strokeColor = self.isToggleOn ? accent
        : (userStroke > 0 ? convertARGB2UIColor([self.properties[@"strokeColor"] intValue]) : [UIColor colorWithWhite:0 alpha:0.5]);
    UIBezierPath *outline = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(face, stroke / 2, stroke / 2) cornerRadius:MAX(0, radius - stroke / 2)];
    outline.lineWidth = stroke;
    [strokeColor setStroke];
    [outline stroke];

    // 6. Icon (+ label beside it on wide buttons)
    if (self.iconImage) {
        [self drawIconInFace:face pressed:pressed];
    }
}

- (void)drawIconInFace:(CGRect)face pressed:(BOOL)pressed {
    CGFloat w = face.size.width, faceH = face.size.height;
    CGFloat scale = pressed ? 0.92 : 1.0;
    BOOL colored = [self.properties[@"icon"] isEqual:@"pokeball"] || [self.properties[@"icon"] isEqual:@"cobblemon"];
    NSString *label = [self.properties[@"name"] description] ?: @"";
    BOOL wide = w > faceH * 1.6;

    if (wide && label.length > 0) {
        CGFloat iconSize = faceH * 0.58 * scale;
        CGFloat gap = faceH * 0.18;
        NSShadow *shadow = [NSShadow new];
        shadow.shadowOffset = CGSizeMake(1, 1);
        shadow.shadowColor = [UIColor colorWithWhite:0.23 alpha:1];
        NSDictionary *attrs = @{
            NSFontAttributeName: PFMinecraftFont(faceH * 0.36),
            NSForegroundColorAttributeName: UIColor.whiteColor,
            NSShadowAttributeName: shadow
        };
        CGSize textSize = [label sizeWithAttributes:attrs];
        CGFloat maxText = w - iconSize - gap - faceH * 0.5;
        textSize.width = MIN(textSize.width, MAX(0, maxText));
        CGFloat x = (w - iconSize - gap - textSize.width) / 2.0;
        CGFloat cy = CGRectGetMidY(face);
        [self.iconImage drawInRect:CGRectMake(x, cy - iconSize / 2, iconSize, iconSize)];
        [label drawWithRect:CGRectMake(x + iconSize + gap, cy - textSize.height / 2, textSize.width, textSize.height)
                    options:NSStringDrawingTruncatesLastVisibleLine | NSStringDrawingUsesLineFragmentOrigin
                 attributes:attrs context:nil];
    } else {
        CGFloat iconSize = MIN(w, faceH) * (colored ? 0.80 : 0.62) * scale;
        [self.iconImage drawInRect:CGRectMake((w - iconSize) / 2.0, CGRectGetMidY(face) - iconSize / 2.0, iconSize, iconSize)];
    }
}

// NOTE: Unlike Android's impl, this method uses dp instead of px (no call to dpToPx), "view.center" instead of "view.pos + view.size/2"
- (BOOL)canSnap:(ControlButton *)button {
    return button != self &&
      MathUtils_dist(button.center.x, button.center.y, self.center.x, self.center.y)
        <= MAX(button.frame.size.width/2.0 + self.frame.size.width/2.0,
               button.frame.size.height/2.0 + self.frame.size.height/2.0) + MIN_DISTANCE;
}

/**
 * Try to snap, then align to neighboring buttons, given the provided coordinates.
 * The new position is automatically applied to the View,
 * regardless of if the View snapped or not.
 *
 * The new position is always dynamic, thus replacing previous dynamic positions
 *
 * @param x Coordinate on the x axis
 * @param y Coordinate on the y axis
 */
- (void)snapAndAlignX:(CGFloat)x Y:(CGFloat)y {
    NSString *dynamicX = [self generateDynamicX:x];
    NSString *dynamicY = [self generateDynamicY:y];

    CGRect frame = self.frame;
    frame.origin.x = x;
    frame.origin.y = y;
    self.frame = frame;

    for (ControlButton *button in self.superview.subviews) {
        //Step 1: Filter unwanted buttons
        if (![self canSnap:button]) continue;
        
        //Step 2: Get Coordinates
        CGFloat button_top = button.frame.origin.y;
        CGFloat button_bottom = button_top + button.frame.size.height;
        CGFloat button_left = button.frame.origin.x;
        CGFloat button_right = button_left + button.frame.size.width;

        CGFloat top = y;
        CGFloat bottom = y + frame.size.height;
        CGFloat left = x;
        CGFloat right = x + frame.size.width;

        //Step 3: For each axis, we try to snap to the nearest
        if(fabs(top - button_bottom) < MIN_DISTANCE){ // Bottom snap
            // dynamicY = applySize(button.properties[@"dynamicY"], button) + applySize(" + ${height}", button) + " + ${margin}" ;
            dynamicY = [NSString stringWithFormat:@"%@%@%@",
                [self applySize:button.properties[@"dynamicY"] button:button],
                [self applySize:@" + ${height}" button:button],
                @" + ${margin}"
            ];
        } else if(fabs(button_top - bottom) < MIN_DISTANCE){ //Top snap
            // dynamicY = applySize(button.properties[@"dynamicY"], button) + " - ${height} - ${margin}";
            dynamicY = [NSString stringWithFormat:@"%@%@",
                [self applySize:button.properties[@"dynamicY"] button:button],
                @" - ${height} - ${margin}"
            ];
        }
        if(![dynamicY isEqualToString:[self generateDynamicY:y]]){ //If we snapped
            if(fabs(button_left - left) < MIN_DISTANCE){ //Left align snap
                dynamicX = [self applySize:button.properties[@"dynamicX"] button:button];
            } else if(fabs(button_right - right) < MIN_DISTANCE){ //Right align snap
                // dynamicX = applySize(button.getProperties().dynamicX, button) + applySize(" + ${width}", button) + " - ${width}";
                dynamicX = [NSString stringWithFormat:@"%@%@%@",
                    [self applySize:button.properties[@"dynamicX"] button:button],
                    [self applySize:@" + ${width}" button:button],
                    @" - ${width}"
                ];
            }
        }

        if(fabs(button_left - right) < MIN_DISTANCE){ //Left snap
            // dynamicX = applySize(button.getProperties().dynamicX, button) + " - ${width} - ${margin}";
            dynamicX = [NSString stringWithFormat:@"%@%@",
                [self applySize:button.properties[@"dynamicX"] button:button],
                @" - ${width} - ${margin}"
            ];
        } else if(fabs(left - button_right) < MIN_DISTANCE){ //Right snap
            // dynamicX = applySize(button.getProperties().dynamicX, button) + applySize(" + ${width}", button) + " + ${margin}";
            dynamicX = [NSString stringWithFormat:@"%@%@%@",
                [self applySize:button.properties[@"dynamicX"] button:button],
                [self applySize:@" + ${width}" button:button],
                @" + ${margin}"
            ];
        }
        if(![dynamicX isEqualToString:[self generateDynamicX:x]]){ //If we snapped
            if(fabs(button_top - top) < MIN_DISTANCE){ //Top align snap
                // dynamicY = applySize(button.getProperties().dynamicY, button);
                dynamicY = [self applySize:button.properties[@"dynamicY"] button:button];
            } else if(fabs(button_bottom - bottom) < MIN_DISTANCE){ //Bottom align snap
                // dynamicY = applySize(button.getProperties().dynamicY, button) + applySize(" + ${height}", button) + " - ${height}";
                dynamicY = [NSString stringWithFormat:@"%@%@%@",
                    [self applySize:button.properties[@"dynamicY"] button:button],
                    [self applySize:@" + ${height}" button:button],
                    @" - ${height}"
                ];
            }
        }
    }

    self.properties[@"dynamicX"] = dynamicX;
    self.properties[@"dynamicY"] = dynamicY;
    frame.origin.x = [self calculateDynamicPos:dynamicX];
    frame.origin.y = [self calculateDynamicPos:dynamicY];
    self.frame = frame;
}

/**
 * Do a pre-conversion of an equation using values from a button,
 * so the variables can be used for another button
 *
 * Internal use only.
 * @param equation The dynamic position as a String
 * @param button The button to get the values from.
 * @return The pre-processed equation as a String.
 */
- (NSString *)applySize:(NSString *)equation button:(ControlButton *)button {
    NSString *str = [equation stringByReplacingOccurrencesOfString:@"${right}" withString:@"(${screen_width} - ${width})"];
    str = [str stringByReplacingOccurrencesOfString:@"${bottom}" withString:@"(${screen_height} - ${height})"];
    // "(px(" + Tools.pxToDp(button.getProperties().getHeight()) + ") /" + PREF_BUTTONSIZE + " * ${preferred_scale})"
    str = [str stringByReplacingOccurrencesOfString:@"${height}" withString:[NSString stringWithFormat:@"(px(%f) / %f * ${preferred_scale})", button.frame.size.height, getPrefFloat(@"control.button_scale")]];
    // "(px(" + Tools.pxToDp(button.getProperties().getWidth()) + ") / " + PREF_BUTTONSIZE + " * ${preferred_scale})"
    str = [str stringByReplacingOccurrencesOfString:@"${width}" withString:[NSString stringWithFormat:@"(px(%f) / %f * ${preferred_scale})", button.frame.size.width, getPrefFloat(@"control.button_scale")]];
    return str;
}

@end
