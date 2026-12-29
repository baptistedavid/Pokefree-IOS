#import <Foundation/Foundation.h>

/// Positions of the text fields of the screen open in Minecraft, written by the
/// Pokefree text field agent (JavaApp/libs/others/pokefree_textfield.jar), which
/// JavaLauncher loads with the game. Nothing to install in mods/.
@interface TextFieldTracker : NSObject
/// File the agent writes ("<guiScale>|x,y,w,h;..." in GUI coordinates).
+ (NSString *)stateFilePath;
/// YES if (x, y), in game pixels, is on a text field of the open screen.
+ (BOOL)isOnTextFieldX:(CGFloat)x y:(CGFloat)y windowWidth:(int)width windowHeight:(int)height;
@end
