#import "RDLPLibraryViews.h"
#import "RDLPLibrary.h"

@implementation RDLPLibrarySplitView
- (CGFloat)dividerThickness; { return 1; }
- (void)drawDividerInRect:(NSRect)rect;
{ [[NSColor grayColor] set]; NSRectFill(rect); }
@end

/* Preserve spoken status text even though the visible cell contains only an icon. */

@implementation RDLPStatusCell
- (id)accessibilityAttributeValue:(NSString *)attribute;
{
  if([attribute isEqualToString:NSAccessibilityDescriptionAttribute] || [attribute isEqualToString:NSAccessibilityValueAttribute]) return [self representedObject];
  return [super accessibilityAttributeValue:attribute];
}
@end

/* AltivecCocoa may resize a pane through a zero-sized intermediate frame.
   Recompute from design rectangles so AppKit's clamped intermediate sizes do
   not permanently displace the toolbar or scroll view on Tiger. */

@implementation RDLPLayoutView
- (id)initWithFrame:(NSRect)frame;
{
  self=[super initWithFrame:frame];
  if(self) { designSize_=frame.size; designFrames_=[[NSMutableArray alloc] init]; }
  return self;
}
- (void)dealloc; { [designFrames_ release]; [super dealloc]; }
- (void)addSubview:(NSView *)view;
{
  [designFrames_ addObject:[NSValue valueWithRect:[view frame]]];
  [super addSubview:view];
}
- (void)resizeSubviewsWithOldSize:(NSSize)oldSize;
{
  (void)oldSize;
  NSArray *children=[self subviews]; unsigned int i;
  CGFloat dx=[self bounds].size.width-designSize_.width;
  CGFloat dy=[self bounds].size.height-designSize_.height;
  for(i=0;i<[children count] && i<[designFrames_ count];++i) {
    NSView *view=[children objectAtIndex:i];
    NSRect frame=[[designFrames_ objectAtIndex:i] rectValue];
    NSUInteger mask=[view autoresizingMask];
    if(mask & NSViewWidthSizable) frame.size.width=MAX(0,frame.size.width+dx);
    if(mask & NSViewHeightSizable) frame.size.height=MAX(0,frame.size.height+dy);
    if(mask & NSViewMinXMargin) frame.origin.x+=dx;
    if(mask & NSViewMinYMargin) frame.origin.y+=dy;
    [view setFrame:frame];
  }
}
@end
/* Keep a selected group when opening its menu; an unselected row stands alone. */

@interface NSObject (RDLPTableSelection)
- (NSIndexSet *)nonselectableRowsInTableView:(NSTableView *)view;
@end
@implementation RDLPTableView
- (void)selectRowIndexes:(NSIndexSet *)indexes byExtendingSelection:(BOOL)extend;
{
  if([[self delegate] respondsToSelector:@selector(nonselectableRowsInTableView:)]) {
    NSMutableIndexSet *selectable=[[indexes mutableCopy] autorelease];
    NSIndexSet *headers=[[self delegate] nonselectableRowsInTableView:self];
    if(headers) [selectable removeIndexes:headers];
    [super selectRowIndexes:selectable byExtendingSelection:extend];
  } else [super selectRowIndexes:indexes byExtendingSelection:extend];
}
- (void)selectAll:(id)sender;
{
  if([[self delegate] respondsToSelector:@selector(nonselectableRowsInTableView:)] &&
     [[[self delegate] nonselectableRowsInTableView:self] count])
    [self selectRowIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0,(NSUInteger)[self numberOfRows])] byExtendingSelection:NO];
  else [super selectAll:sender];
}

- (void)drawRow:(NSInteger)row clipRect:(NSRect)clip;
{ if(![self RDLP_drawLegacySectionRow:row]) [super drawRow:row clipRect:clip]; }

- (void)mouseDown:(NSEvent *)event;
{
  [[self delegate] performSelector:@selector(tableWasUsed:) withObject:self];
  NSInteger row=[self rowAtPoint:[self convertPoint:[event locationInWindow] fromView:nil]];
  if(row>=0 && [[self delegate] respondsToSelector:@selector(tableView:shouldSelectRow:)] &&
     ![[self delegate] tableView:self shouldSelectRow:row]) return;
  [super mouseDown:event];
  [[self delegate] performSelector:@selector(tableWasUsed:) withObject:self];
}
- (BOOL)becomeFirstResponder;
{
  BOOL result=[super becomeFirstResponder];
  if(result) [[self delegate] performSelector:@selector(tableWasUsed:) withObject:self];
  return result;
}
- (NSMenu *)menuForEvent:(NSEvent *)event;
{
  [[self delegate] performSelector:@selector(tableWasUsed:) withObject:self];
  NSInteger row=[self rowAtPoint:[self convertPoint:[event locationInWindow] fromView:nil]];
  if(row>=0) {
    if([[self delegate] respondsToSelector:@selector(tableView:shouldSelectRow:)] &&
       ![[self delegate] tableView:self shouldSelectRow:row]) return nil;
    if(![[self selectedRowIndexes] containsIndex:(NSUInteger)row])
      [self selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)row] byExtendingSelection:NO];
  } else [self deselectAll:nil];
  return [super menuForEvent:event];
}
@end

@implementation RDLPOutlineView
- (void)mouseDown:(NSEvent *)event;
{
  [super mouseDown:event];
  [[self delegate] performSelector:@selector(tableWasUsed:) withObject:self];
}
- (BOOL)becomeFirstResponder;
{
  BOOL result=[super becomeFirstResponder];
  if(result) [[self delegate] performSelector:@selector(tableWasUsed:) withObject:self];
  return result;
}
@end

@implementation RDLPActivityView
static NSProgressIndicator *footerBar(NSView *parent,NSRect frame,BOOL small) {
  NSProgressIndicator *bar=[[[NSProgressIndicator alloc] initWithFrame:frame] autorelease];
  if(small) [bar setControlSize:NSSmallControlSize];
  [bar setIndeterminate:NO]; [bar setMinValue:0]; [parent addSubview:bar];
  return bar;
}
static NSTextField *footerLabel(NSView *parent,NSString *title,CGFloat y) {
  NSTextField *label=[RDLPLibraryViews fieldInView:parent frame:NSMakeRect(0,y,53,14) editable:NO];
  [label setSelectable:NO]; [label setFont:[NSFont systemFontOfSize:10]];
  [[label cell] setLineBreakMode:NSLineBreakByTruncatingTail];
  [label setStringValue:title]; [label setToolTip:title];
  return label;
}
static void showFooterProgress(NSProgressIndicator *bar,NSDictionary *progress) {
  double expected=[[progress objectForKey:@"expected"] doubleValue];
  [bar setMaxValue:MAX(expected,1)];
  [bar setDoubleValue:expected>0?MAX(0,MIN(expected,[[progress objectForKey:@"completed"] doubleValue])):0];
}
+ (RDLPActivityView *)inFooterOfView:(NSView *)view;
{
  RDLPActivityView *activity=[[[self alloc] initWithFrame:NSMakeRect([view bounds].size.width-180,0,160,32)] autorelease];
  [activity setAutoresizingMask:NSViewMinXMargin]; [view addSubview:activity];
  return activity;
}
- (id)initWithFrame:(NSRect)frame;
{
  self=[super initWithFrame:frame]; if(!self) return nil;
  single_=footerBar(self,NSMakeRect(20,10,140,12),NO);
  video_=footerBar(self,NSMakeRect(55,17,105,11),YES);
  audio_=footerBar(self,NSMakeRect(55,3,105,11),YES);
  videoLabel_=footerLabel(self,NSLocalizedString(@"Downloading video", nil),16);
  audioLabel_=footerLabel(self,NSLocalizedString(@"Downloading audio", nil),2);
  [video_ setToolTip:[videoLabel_ stringValue]]; [audio_ setToolTip:[audioLabel_ stringValue]];
  [self setHidden:YES];
  return self;
}
- (void)setProgress:(NSDictionary *)progress status:(NSString *)status;
{
  BOOL active=[[progress objectForKey:@"active"] boolValue];
  NSDictionary *tracks=[progress objectForKey:@"tracks"];
  BOOL adaptive=active && tracks!=nil;
  [self setHidden:!active]; [single_ setHidden:adaptive];
  [video_ setHidden:!adaptive]; [videoLabel_ setHidden:!adaptive];
  [audio_ setHidden:!adaptive]; [audioLabel_ setHidden:!adaptive];
  if(adaptive) {
    showFooterProgress(video_,[tracks objectForKey:@"video"]);
    showFooterProgress(audio_,[tracks objectForKey:@"audio"]);
  } else if(active) {
    showFooterProgress(single_,progress); [single_ setToolTip:status];
  }
}
@end

@implementation RDLPLibraryViews
+ (BOOL)isSidebarGroup:(id)item {
  return [item isEqual:@"System"] || [item isEqual:@"Added Playlists"] || [item isEqual:@"My Playlists"] || [item isEqual:@"Unsupported Playlists"];
}
+ (NSString *)groupForPlaylist:(NSDictionary *)playlist {
  if([[playlist objectForKey:@"service_id"] isEqualToString:@RDAPP_ADHOC_PLAYLIST_ID]) return @"System";
  if(![RDLPLibrary canSyncPlaylist:playlist]) return @"Unsupported Playlists";
  return [[playlist objectForKey:@"source"] isEqualToString:@"account"]?@"My Playlists":@"Added Playlists";
}
+ (NSOutlineView *)sidebarInView:(NSView *)view owner:(id)owner {
  NSScrollView *scroll=[[[NSScrollView alloc] initWithFrame:[view bounds]] autorelease];
  NSOutlineView *outline=[[[RDLPOutlineView alloc] initWithFrame:[scroll bounds]] autorelease];
  NSTableColumn *column=[[[NSTableColumn alloc] initWithIdentifier:@"title"] autorelease];
  [column setMinWidth:0]; [column setResizingMask:NSTableColumnAutoresizingMask];
  [column setEditable:NO]; [[column dataCell] setLineBreakMode:NSLineBreakByTruncatingTail];
  [outline addTableColumn:column];
  [outline setColumnAutoresizingStyle:NSTableViewFirstColumnOnlyAutoresizingStyle];
  [outline setOutlineTableColumn:column]; [[column headerCell] setStringValue:NSLocalizedString(@"Playlists", nil)];
  [outline setAllowsMultipleSelection:NO]; [outline setDataSource:owner]; [outline setDelegate:owner];
  [scroll setDocumentView:outline]; [scroll setHasVerticalScroller:YES]; [scroll setHasHorizontalScroller:NO];
  [scroll setAutohidesScrollers:YES];
  [outline sizeToFit];
  [scroll setAutoresizingMask:NSViewWidthSizable|NSViewHeightSizable]; [view addSubview:scroll]; return outline;
}
+ (NSButton *)buttonInView:(NSView *)view title:(NSString *)title action:(SEL)action target:(id)target frame:(NSRect)frame {
  NSButton *b=[[[NSButton alloc] initWithFrame:frame] autorelease];
  [b setTitle:title]; [b setTarget:target]; [b setAction:action]; [RDLPAppKit styleButton:b]; [view addSubview:b]; return b;
}
+ (NSTextField *)fieldInView:(NSView *)view frame:(NSRect)frame editable:(BOOL)editable {
  NSTextField *f=[[[NSTextField alloc] initWithFrame:frame] autorelease];
  [f setEditable:editable]; [f setSelectable:YES];
  if(!editable) { [f setBezeled:NO]; [f setDrawsBackground:NO]; }
  [view addSubview:f]; return f;
}
+ (NSTableView *)tableInView:(NSView *)view frame:(NSRect)frame owner:(id)owner names:(NSArray *)names labels:(NSArray *)labels {
  NSScrollView *scroll=[[[NSScrollView alloc] initWithFrame:frame] autorelease];
  NSTableView *t=[[[RDLPTableView alloc] initWithFrame:[scroll bounds]] autorelease]; unsigned int i;
  for(i=0;i<[names count];++i) {
    NSTableColumn *c=[[[NSTableColumn alloc] initWithIdentifier:[names objectAtIndex:i]] autorelease];
    [[c headerCell] setStringValue:[labels objectAtIndex:i]]; [c setWidth:i==0?240:130]; [c setEditable:NO]; [t addTableColumn:c];
  }
  [t setDataSource:owner]; [t setDelegate:owner]; [t setAllowsMultipleSelection:NO];
  [scroll setDocumentView:t]; [scroll setHasVerticalScroller:YES]; [scroll setHasHorizontalScroller:YES];
  [scroll setAutoresizingMask:NSViewWidthSizable|NSViewHeightSizable]; [view addSubview:scroll]; return t;
}
/* Toolbar glyphs use a 24-point image inside the standard 32-point slot. */
+ (NSImage *)toolbarIcon:(AIFontAwesomeIcon)icon window:(NSWindow *)window {
  return [RDLPAppKit controlIcon:icon style:AIFontAwesomeStyleSolid iconSize:24 canvasSize:32 scale:[RDLPAppKit backingScaleForWindow:window]];
}
+ (void)restoreSelection:(NSTableView *)view rows:(NSArray *)rows key:(NSString *)key value:(NSString *)value {
  [view deselectAll:nil];
  if([rows isKindOfClass:[RDLPLibraryRows class]]) {
    NSUInteger index=[(RDLPLibraryRows *)rows indexForIdentity:value];
    if(index!=NSNotFound) [view selectRowIndexes:[NSIndexSet indexSetWithIndex:index] byExtendingSelection:NO];
    return;
  }
  unsigned int i;
  for(i=0;value && i<[rows count];++i) if([[[rows objectAtIndex:i] objectForKey:key] isEqualToString:value]) {
    [view selectRowIndexes:[NSIndexSet indexSetWithIndex:i] byExtendingSelection:NO]; break;
  }
}
@end
