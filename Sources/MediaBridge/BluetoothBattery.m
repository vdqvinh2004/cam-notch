#import "MediaBridge.h"
#import <string.h>

static NSNumber *readByte(id device, NSString *name) {
    @try {
        SEL selector = NSSelectorFromString(name);
        if (![device respondsToSelector:selector]) return nil;
        NSMethodSignature *signature = [device methodSignatureForSelector:selector];
        if (!signature || signature.numberOfArguments != 2 ||
            strcmp(signature.methodReturnType, @encode(unsigned char)) != 0) return nil;
        NSInvocation *invocation = [NSInvocation invocationWithMethodSignature:signature];
        invocation.selector = selector;
        unsigned char value = 0;
        [invocation invokeWithTarget:device];
        [invocation getReturnValue:&value];
        // Zero is ambiguous on this private ABI; 255/other sentinels must not become a percentage.
        return value >= 1 && value <= 100 ? @(value) : nil;
    } @catch (__unused NSException *exception) { return nil; }
}

NSDictionary<NSString *, NSNumber *> *CNReadBluetoothBattery(id device) {
    // shortcut: private cached getter ABI, requalify on OS changes; no discovery or battery request.
    NSDictionary<NSString *, NSString *> *selectors = @{
        @"single": @"batteryPercentSingle", @"left": @"batteryPercentLeft",
        @"right": @"batteryPercentRight", @"case": @"batteryPercentCase"
    };
    NSMutableDictionary<NSString *, NSNumber *> *result = [NSMutableDictionary dictionary];
    for (NSString *key in selectors) {
        NSNumber *value = readByte(device, selectors[key]);
        if (value) result[key] = value;
    }
    return result;
}
