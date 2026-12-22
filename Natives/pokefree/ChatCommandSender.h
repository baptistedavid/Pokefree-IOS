#import <Foundation/Foundation.h>

/// Types a chat command in Minecraft like a player would:
/// open the chat (T), type the text, press Enter.
@interface ChatCommandSender : NSObject
+ (void)send:(NSString *)command;
@end
