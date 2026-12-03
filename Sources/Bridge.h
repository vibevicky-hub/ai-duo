#import <AppKit/AppKit.h>

// Private AppKit API that lets a background app own the Touch Bar
// (same approach as MTMR, Pock and touchbar-claude).

NS_ASSUME_NONNULL_BEGIN

@interface NSTouchBarItem (TouchPetsPrivate)
+ (void)addSystemTrayItem:(NSTouchBarItem *)item NS_SWIFT_NAME(addSystemTrayItem(_:));
+ (void)removeSystemTrayItem:(NSTouchBarItem *)item NS_SWIFT_NAME(removeSystemTrayItem(_:));
@end

@interface NSTouchBar (TouchPetsPrivate)
+ (void)presentSystemModalTouchBar:(NSTouchBar *)touchBar
                         placement:(long long)placement
          systemTrayItemIdentifier:(nullable NSTouchBarItemIdentifier)identifier
    NS_SWIFT_NAME(presentSystemModal(_:placement:systemTrayItemIdentifier:));
+ (void)dismissSystemModalTouchBar:(NSTouchBar *)touchBar NS_SWIFT_NAME(dismissSystemModal(_:));
+ (void)minimizeSystemModalTouchBar:(NSTouchBar *)touchBar NS_SWIFT_NAME(minimizeSystemModal(_:));
@end

NS_ASSUME_NONNULL_END
