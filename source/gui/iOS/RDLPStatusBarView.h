#import <UIKit/UIKit.h>

/* Adapted from ENIL's SyncMiniBarView. Hosted in a real UIToolbar so UIKit
 * supplies the appropriate iOS 5/6 or iOS 7+ chrome. */
@interface RDLPStatusBarView : UIView {
  UILabel *label_, *videoLabel_, *audioLabel_;
  UIProgressView *progress_, *video_, *audio_;
  CGFloat maximumWidth_;
}
@property(nonatomic,assign) CGFloat maximumWidth;
@property(nonatomic,readonly) BOOL hasStatus;
- (void)setStatus:(NSString *)status progress:(NSDictionary *)progress busy:(BOOL)busy;
@end
