#import <UIKit/UIKit.h>

/**
 * Custom controls have similar format as Android.
 *
 * Android       - iOS:
 * ControlButton - same
 * ControlData   - NSDictionary
 */

@interface ControlButton : UIButton {
}

@property BOOL canBeHidden, displayInGame, displayInMenu;
@property(nonatomic) BOOL isToggleOn;
@property(nonatomic) NSMutableDictionary* properties;
@property(nonatomic) UIColor* savedBackgroundColor;
/// Pokefree: pixel/Material icon drawn on the button (properties "icon")
@property(nonatomic) UIImage* iconImage;

+ (id)buttonWithProperties:(NSMutableDictionary *)propArray;

- (CGFloat)calculateDynamicPos:(NSString *)string;
- (BOOL)canSnap:(ControlButton *)button;
- (NSString *)generateDynamicX:(CGFloat)x;
- (NSString *)generateDynamicY:(CGFloat)y;
- (void)snapAndAlignX:(CGFloat)x Y:(CGFloat)y;
- (void)preProcessProperties;
- (void)update;

@end
