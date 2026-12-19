#import "RDLPStatusBarView.h"

/* Keep ENIL's 30pt toolbar height. Adaptive transfers share the bottom row
 * side by side so the phase and both tracks fit next to the Queue button. */
static const CGFloat kAdaptiveWidth=166;

static UILabel *newTrackLabel(UILabel *style,NSString *title) {
  UILabel *label=[[UILabel alloc] initWithFrame:CGRectZero];
  [label setFont:[UIFont boldSystemFontOfSize:10]];
  [label setBackgroundColor:[UIColor clearColor]]; [label setTextColor:[style textColor]];
  [label setShadowColor:[style shadowColor]]; [label setShadowOffset:[style shadowOffset]];
  [label setText:title]; [label setIsAccessibilityElement:NO];
  return label;
}
static void showTrackProgress(UIProgressView *view,NSDictionary *progress) {
  double completed=[[progress objectForKey:@"completed"] doubleValue];
  double expected=[[progress objectForKey:@"expected"] doubleValue];
  [view setProgress:expected>0?(float)MAX(0,MIN(1.0,completed/expected)):0];
}
static void layoutTrack(UILabel *label,UIProgressView *bar,CGFloat left,CGFloat width,CGFloat centerY) {
  CGFloat textWidth=MIN(ceil([label sizeThatFits:CGSizeMake(width,12)].width),width*0.55f);
  CGFloat barHeight=[bar bounds].size.height;
  [label setFrame:CGRectMake(left,centerY-6,textWidth,12)];
  [bar setFrame:CGRectMake(left+textWidth+3,centerY-barHeight*0.5f,MAX(0,width-textWidth-3),barHeight)];
}

@implementation RDLPStatusBarView
@synthesize maximumWidth=maximumWidth_;
- (id)initWithFrame:(CGRect)frame;
{
  self=[super initWithFrame:frame]; if(!self) return nil;
  [self setBackgroundColor:[UIColor clearColor]]; maximumWidth_=240;
  label_=[[UILabel alloc] initWithFrame:CGRectZero];
  [label_ setBackgroundColor:[UIColor clearColor]]; [label_ setTextAlignment:1];
  [label_ setFont:[UIFont boldSystemFontOfSize:15]];
  /* Middle truncation is value 5 in both the iOS 5 and iOS 6+ enums. */
  [label_ setLineBreakMode:5];
  BOOL modern=[self respondsToSelector:@selector(tintColor)];
  [label_ setTextColor:modern?[UIColor blackColor]:[UIColor whiteColor]];
  if(!modern) {
    [label_ setShadowColor:[UIColor colorWithWhite:0 alpha:0.5f]];
    [label_ setShadowOffset:CGSizeMake(0,-1)];
  }
  [self addSubview:label_];
  progress_=[[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
  [progress_ setHidden:YES]; [self addSubview:progress_];
  videoLabel_=newTrackLabel(label_,NSLocalizedString(@"Downloading video", nil));
  audioLabel_=newTrackLabel(label_,NSLocalizedString(@"Downloading audio", nil));
  video_=[[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
  audio_=[[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
  [video_ setAccessibilityLabel:[videoLabel_ text]]; [video_ setIsAccessibilityElement:YES];
  [audio_ setAccessibilityLabel:[audioLabel_ text]]; [audio_ setIsAccessibilityElement:YES];
  [videoLabel_ setHidden:YES]; [self addSubview:videoLabel_]; [video_ setHidden:YES]; [self addSubview:video_];
  [audioLabel_ setHidden:YES]; [self addSubview:audioLabel_]; [audio_ setHidden:YES]; [self addSubview:audio_];
  return self;
}
- (void)dealloc;
{
  [label_ release]; [progress_ release];
  [videoLabel_ release]; [audioLabel_ release]; [video_ release]; [audio_ release];
  [super dealloc];
}
- (void)resizeToContent;
{
  [label_ sizeToFit];
  CGFloat width=[label_ bounds].size.width;
  if(![video_ isHidden]) width=MAX(width,kAdaptiveWidth);
  else if(![progress_ isHidden]) width=MAX(width,100);
  width=MIN(width,maximumWidth_);
  BOOL changed=[self frame].size.width!=width;
  CGRect frame=[self frame]; frame.size=CGSizeMake(width,30); [self setFrame:frame];
  [self setNeedsLayout];
  if(changed) {
    UIView *view=[self superview];
    while(view && ![view isKindOfClass:[UIToolbar class]]) view=[view superview];
    /* Like ENIL, remeasure the custom item when its content width changes. */
    if(view) [(UIToolbar *)view setItems:[(UIToolbar *)view items] animated:NO];
  }
}
- (void)setMaximumWidth:(CGFloat)width;
{
  width=MAX(0,width); if(maximumWidth_==width) return;
  maximumWidth_=width; [self resizeToContent];
}
- (BOOL)hasStatus; { return [[label_ text] length]>0; }
- (void)setStatus:(NSString *)status progress:(NSDictionary *)progress busy:(BOOL)busy;
{
  (void)busy;
  [label_ setText:status?status:@""];
  BOOL active=[[progress objectForKey:@"active"] boolValue] && [[label_ text] length]>0;
  NSDictionary *tracks=[progress objectForKey:@"tracks"];
  BOOL adaptive=active && tracks!=nil;
  [label_ setFont:[UIFont boldSystemFontOfSize:active?13:15]];
  [progress_ setHidden:!active || adaptive];
  [videoLabel_ setHidden:!adaptive]; [video_ setHidden:!adaptive];
  [audioLabel_ setHidden:!adaptive]; [audio_ setHidden:!adaptive];
  if(adaptive) {
    showTrackProgress(video_,[tracks objectForKey:@"video"]);
    showTrackProgress(audio_,[tracks objectForKey:@"audio"]);
  } else if(active) {
    showTrackProgress(progress_,progress);
    [progress_ setAccessibilityLabel:[label_ text]];
  }
  [self resizeToContent];
}
- (void)layoutSubviews;
{
  [super layoutSubviews];
  CGFloat width=[self bounds].size.width, height=[self bounds].size.height;
  CGFloat labelHeight=[[label_ font] lineHeight];
  CGFloat descender=[[label_ font] descender];
  if(![video_ isHidden]) {
    CGFloat row=MIN(kAdaptiveWidth,width), gap=MIN(10,row), half=(row-gap)*0.5f;
    CGFloat left=(width-row)*0.5f;
    [label_ setFrame:CGRectMake(0,0,width,labelHeight)];
    layoutTrack(videoLabel_,video_,left,half,height-8);
    layoutTrack(audioLabel_,audio_,left+half+gap,half,height-8);
  } else if([progress_ isHidden]) {
    [label_ setFrame:CGRectMake(0,(height-labelHeight)*0.5f+descender*0.3f,width,labelHeight)];
  } else {
    CGFloat progressHeight=[progress_ bounds].size.height;
    CGFloat top=(height-(labelHeight+2+progressHeight))*0.5f;
    [label_ setFrame:CGRectMake(0,top+descender*0.8f,width,labelHeight)];
    CGFloat trackWidth=MIN(100,width);
    [progress_ setFrame:CGRectMake((width-trackWidth)*0.5f,top+labelHeight+2,trackWidth,progressHeight)];
  }
}
@end
