#import "Bridge.h"
#import <dlfcn.h>
#import <CoreMediaIO/CMIOHardware.h>

// Undocumented MenuBarClientCore ABI. No persistent preference changes.
@protocol Configuration
- (id)initWithAllowedSystemItems:(NSArray *)numbers allowedBundleIdentifiers:(NSArray *)ids;
@end
@protocol Filter
- (void)activateWithConfiguration:(id)config completionHandler:(void (^)(NSError *))done;
- (void)invalidate;
@end
static Class configClass, filterClass;
BOOL supported(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        if (!dlopen("/System/Library/PrivateFrameworks/MenuBarClientCore.framework/MenuBarClientCore", RTLD_LAZY)) return;
        configClass = NSClassFromString(@"MBAssessmentModeConfiguration");
        filterClass = NSClassFromString(@"MBAssessmentModeAssertion");
    });
    return NSProcessInfo.processInfo.operatingSystemVersion.majorVersion == 27 &&
        [configClass instancesRespondToSelector:@selector(initWithAllowedSystemItems:allowedBundleIdentifiers:)] &&
        [filterClass instancesRespondToSelector:@selector(activateWithConfiguration:completionHandler:)] &&
        [filterClass instancesRespondToSelector:@selector(invalidate)];
}
void endFilter(NSObject *handle) {
    @try { [(id<Filter>)handle invalidate]; }
    @catch (NSException *exception) { NSLog(@"Traybar: invalidate failed"); }
}
NSObject *beginFilter(NSArray *visible, void (^reply)(BOOL)) {
    if (!supported()) return nil;
    NSObject *handle = nil;
    @try {
        id settings = [(id<Configuration>)[configClass alloc]
            initWithAllowedSystemItems:@[@0,@1,@2,@3,@4,@5,@6,@7,@8] allowedBundleIdentifiers:visible];
        if (!settings) return nil;
        handle = [filterClass new];
        [(id<Filter>)handle activateWithConfiguration:settings completionHandler:^(NSError *error){
            dispatch_async(dispatch_get_main_queue(), ^{ reply(error == nil); });
        }];
        return handle;
    } @catch (NSException *exception) {
        endFilter(handle);
        return nil;
    }
}

// Assessment mode may suppress video controls. Never open a capture session.
BOOL camerasIdle(void) {
    CMIOObjectPropertyAddress address = {kCMIOHardwarePropertyDevices,kCMIOObjectPropertyScopeGlobal,0};
    UInt32 length = 0, read = 0;
    if (CMIOObjectGetPropertyDataSize(kCMIOObjectSystemObject,&address,0,NULL,&length)) return NO;
    if (!length) return YES;
    CMIOObjectID devices[64];
    if (length > sizeof(devices) || CMIOObjectGetPropertyData(kCMIOObjectSystemObject,&address,0,NULL,length,&read,devices) || read != length) return NO;
    address.mSelector = kCMIODevicePropertyDeviceIsRunningSomewhere;
    for (unsigned i=0; i<length/sizeof(CMIOObjectID); i++) {
        UInt32 busy = 0;
        if (CMIOObjectGetPropertyData(devices[i],&address,0,NULL,sizeof(busy),&read,&busy) || busy || read != sizeof(busy)) return NO;
    }
    return YES;
}
