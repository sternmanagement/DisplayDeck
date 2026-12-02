#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
@interface CGVirtualDisplayDescriptor : NSObject
@property (retain, nullable) dispatch_queue_t queue;
@property (retain, nullable) NSString *name;
@property unsigned int maxPixelsWide;
@property unsigned int maxPixelsHigh;
@property CGSize sizeInMillimeters;
@property unsigned int productID;
@property unsigned int vendorID;
@property unsigned int serialNum;
@property (copy, nullable) void (^terminationHandler)(id _Nullable, id _Nullable);
@end
@interface CGVirtualDisplayMode : NSObject
- (instancetype _Nonnull)initWithWidth:(unsigned int)w height:(unsigned int)h refreshRate:(double)r;
@property(readonly) unsigned int width; @property(readonly) unsigned int height; @property(readonly) double refreshRate;
@end
@interface CGVirtualDisplaySettings : NSObject
@property (retain, nonnull) NSArray<CGVirtualDisplayMode*> *modes;
@property unsigned int hiDPI;
@end
@interface CGVirtualDisplay : NSObject
- (instancetype _Nullable)initWithDescriptor:(CGVirtualDisplayDescriptor * _Nonnull)d;
@property(readonly) CGDirectDisplayID displayID;
- (BOOL)applySettings:(CGVirtualDisplaySettings * _Nonnull)s;
@end
