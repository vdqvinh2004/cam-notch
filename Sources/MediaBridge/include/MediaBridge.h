#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
// Read-only, signature-checked private Bluetooth getters; missing/ambiguous values stay absent.
NSDictionary<NSString *, NSNumber *> *CNReadBluetoothBattery(id device);
NS_ASSUME_NONNULL_END
