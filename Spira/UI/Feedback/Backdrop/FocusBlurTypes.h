#import <QuartzCore/QuartzCore.h>

// Private Core Animation classes used only by the optional focus backdrop.
// Visible controls continue to use public SwiftUI glass APIs.
@interface CABackdropLayer : CALayer
@property BOOL windowServerAware;
@property BOOL allowsSubstituteColor;
@property CGFloat scale;
@property CGFloat bleedAmount;
@end

@interface CAFilter : NSObject
+ (instancetype)filterWithType:(NSString *)type;
@end
