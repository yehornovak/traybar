#import <Foundation/Foundation.h>
BOOL supported(void);
NSObject * _Nullable beginFilter(NSArray<NSString *> * _Nonnull visible, void (^ _Nonnull reply)(BOOL));
void endFilter(NSObject * _Nullable handle);
BOOL camerasIdle(void);
