#import "../RDLPPlaylistsViewController.h"
#import "../RDLPPlaylistViewController.h"
#import "../RDLPDownloadsViewController.h"
#import "../RDLPQueueViewController.h"
/* Native UIKit regressions. All data is synthetic and confined to this bundle.
   The scheduler override below never calls the production worker. */
#import "../RDLPLibraryViewController.h"
#import "../RDLPSettingsViewController.h"
#import "../RDLPAppDelegate.h"
#import "../RDLPUIKit.h"
#import <AIFontAwesome.h>
#import "ios_icon_test.h"
#import "../../shared/rdapp_store.h"
#import <AVFoundation/AVFoundation.h>
#import <MediaPlayer/MediaPlayer.h>
#include <sys/resource.h>
#import "../../shared/tests/shared_status_test.h"
#import "../../shared/tests/shared_localization_test.h"
#import "../../shared/tests/shared_worker_test.h"
#import "ios_lifecycle_test.h"
#import "ios_playback_progress_test.h"
#import "../../shared/tests/shared_metadata_test.h"
#import "../../shared/tests/shared_video_rows_test.h"
#import "../../shared/tests/shared_async_list_test.h"
#import "../../shared/tests/shared_download_sections_test.h"

static void require(BOOL condition,NSString *message) {
  if(!condition) [NSException raise:@"RDLPIOSOfflineTest" format:@"%@",message];
}
static int ignoreRow(void *context,int count,const char *const *names,const char *const *values) {
  (void)context; (void)count; (void)names; (void)values; return 1;
}
static void pump(void) { [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.35]]; }
@interface RDLPOfflineLibrary : RDLPLibrary {
  NSDictionary *testProgress_;
  BOOL testBusy_;
}
@property(nonatomic,retain) NSDictionary *testProgress;
@property(nonatomic,assign) BOOL testBusy;
@property(nonatomic,copy) NSString *testStatus;
@end
@implementation RDLPOfflineLibrary
@synthesize testProgress=testProgress_, testBusy=testBusy_;
- (NSString *)testStatus { return [super status]; }
- (void)setTestStatus:(NSString *)status {
  [self showStatus:status];
}
- (NSDictionary *)activityProgress {
  if(!testProgress_ && !testBusy_) return [super activityProgress];
  return [NSDictionary dictionaryWithObjectsAndKeys:
    [NSNumber numberWithBool:[self isBusy] && [[self status] length]>0],@"active",
    [testProgress_ objectForKey:@"processed"]?:@0,@"completed",
    [testProgress_ objectForKey:@"total"]?:@0,@"expected",
    [testProgress_ objectForKey:@"tracks"],@"tracks",nil];
}
- (NSDictionary *)queueProgress { return testProgress_?testProgress_:[super queueProgress]; }
- (BOOL)isBusy { return testBusy_ || [[testProgress_ objectForKey:@"active"] boolValue] || [super isBusy]; }
- (void)dealloc { [testProgress_ release]; [super dealloc]; }
- (void)startNext { /* Deliberately never schedules network or media work. */ }
- (void)work:(NSDictionary *)command {
  (void)command; [NSException raise:@"OfflineViolation" format:@"Worker must never run in this test"];
}
@end
@interface RDLPOfflineNavigationController : UINavigationController {
  BOOL lastToolbarChangeAnimated_;
}
@property(nonatomic,readonly) BOOL lastToolbarChangeAnimated;
@end
@implementation RDLPOfflineNavigationController
@synthesize lastToolbarChangeAnimated=lastToolbarChangeAnimated_;
- (void)setToolbarHidden:(BOOL)hidden animated:(BOOL)animated {
  if(hidden!=[self isToolbarHidden]) lastToolbarChangeAnimated_=animated;
  [super setToolbarHidden:hidden animated:animated];
}
@end
static NSArray *sections(id controller) {
  if(![controller isKindOfClass:[RDLPAsyncTableViewController class]]) return [controller valueForKey:@"sections_"];
  NSDate *deadline=[NSDate dateWithTimeIntervalSinceNow:10];
  while([[controller valueForKey:@"listLoader_"] isLoading] && [deadline timeIntervalSinceNow]>0) pump();
  require(![[controller valueForKey:@"listLoader_"] isLoading],@"Async UIKit list finishes within ten seconds");
  return [controller valueForKey:@"sections_"];
}
static NSDictionary *findRow(id controller,NSString *action) {
  for(NSDictionary *section in sections(controller)) for(NSDictionary *row in [section objectForKey:@"rows"])
    if([[row objectForKey:@"action"] isEqualToString:action]) return row;
  return nil;
}
static NSIndexPath *videoIndex(id controller,NSString *video,NSString *format) {
  NSArray *groups=sections(controller);
  for(NSUInteger section=0;section<[groups count];++section) {
    NSArray *rows=[[groups objectAtIndex:section] objectForKey:@"rows"];
    for(NSUInteger i=0;i<[rows count];++i) {
      NSDictionary *row=[rows objectAtIndex:i];
      if([[[row objectForKey:@"video"] objectForKey:@"video_id"] isEqualToString:video] &&
         (!format || [[[row objectForKey:@"job"] objectForKey:@"format"] isEqualToString:format]))
        return [NSIndexPath indexPathForRow:(NSInteger)i inSection:(NSInteger)section];
    }
  }
  require(NO,[NSString stringWithFormat:@"Missing video row %@ (%@)",video,format]); return nil;
}
/* Exercise UIKit's real confirmation controls, not just delegate calls. The
   * older swipe implementation recursively reloaded during their dismissal. */
static UIControl *editingControl(UIView *view,NSString *classPart) {
  if([view isKindOfClass:[UIControl class]]) {
    if([NSStringFromClass([view class]) rangeOfString:classPart].location!=NSNotFound) return (UIControl *)view;
    if([classPart isEqualToString:@"DeleteConfirmation"] &&
       (([view isKindOfClass:[UIButton class]] && [[(UIButton *)view currentTitle] isEqualToString:@"Delete"]) ||
        [[view accessibilityLabel] isEqualToString:@"Delete"])) return (UIControl *)view;
  }
  for(UIView *child in [view subviews]) { UIControl *found=editingControl(child,classPart); if(found) return found; }
  return nil;
}
static void nativeDelete(UITableViewController *controller,NSIndexPath *index) {
  UITableView *table=[controller tableView];
  [table setEditing:YES animated:NO]; pump();
  [table scrollToRowAtIndexPath:index atScrollPosition:UITableViewScrollPositionNone animated:NO];
  UITableViewCell *cell=[table cellForRowAtIndexPath:index];
  UIControl *edit=editingControl(cell,@"EditControl");
  require(edit!=nil,@"UIKit exposes the native row edit control");
  [edit sendActionsForControlEvents:UIControlEventTouchUpInside]; pump();
  UIControl *button=editingControl(table,@"DeleteConfirmation");
  require(button!=nil,@"UIKit exposes its Delete confirmation button");
  [button sendActionsForControlEvents:UIControlEventTouchUpInside]; pump(); pump();
  [table setEditing:NO animated:NO]; pump(); sections(controller);
}
static void confirmAt(id controller,BOOL accept,int line) {
  UIAlertView *alert=[controller valueForKey:@"alert_"];
  require(alert!=nil,[NSString stringWithFormat:@"Expected confirmation at test line %d",line]); [alert retain]; pump();
  [controller alertView:alert clickedButtonAtIndex:accept?1:0];
  [alert dismissWithClickedButtonIndex:accept?1:0 animated:NO]; [alert release]; pump(); pump();
}
#define confirm(controller,accept) confirmAt(controller,accept,__LINE__)
static void choose(id controller,NSString *title) {
  UIAlertView *alert=[controller valueForKey:@"alert_"]; require(alert!=nil,@"Expected job actions"); [alert retain]; pump();
  NSInteger index=0; for(NSInteger i=1;i<[alert numberOfButtons];++i) if([[alert buttonTitleAtIndex:i] isEqualToString:title]) index=i;
  require(index>0,[NSString stringWithFormat:@"Missing action %@",title]);
  [controller alertView:alert clickedButtonAtIndex:index]; [alert dismissWithClickedButtonIndex:index animated:NO]; [alert release]; pump(); pump();
}
static void screenshot(UIWindow *window,NSString *path) {
  UIGraphicsBeginImageContextWithOptions([window bounds].size,NO,0);
  [[window layer] renderInContext:UIGraphicsGetCurrentContext()];
  [UIImagePNGRepresentation(UIGraphicsGetImageFromCurrentImageContext()) writeToFile:path atomically:YES]; UIGraphicsEndImageContext();
}
static void requirePlaybackToolbar(UIViewController *screen,UIBarButtonItem *message,BOOL hiddenPlayback,BOOL downloading) {
  NSArray *items=[screen toolbarItems];
  require([items objectAtIndex:2]==message,@"Playback transitions preserve the download status item");
  UIBarButtonItem *trailing=[items lastObject];
  require(([trailing action]==@selector(reopenPlayer:))==hiddenPlayback,
    @"Only a hidden playback session shows the reopen button");
  RDLPStatusBarView *bar=(id)[message customView];
  UIProgressView *progress=[bar valueForKey:@"progress_"];
  if(downloading) {
    require([[[bar valueForKey:@"label_"] text] isEqualToString:@"Downloading"] &&
      ![progress isHidden] && fabs([progress progress]-0.6f)<0.01f,
      @"Playback transitions preserve download text and progress");
  }
  UINavigationController *navigation=[screen navigationController];
  if([navigation topViewController]==screen && ![navigation presentedViewController] && ![navigation isToolbarHidden]) {
    require([[[navigation toolbar] items] objectAtIndex:2]==message && [bar isDescendantOfView:[navigation toolbar]],
      @"The visible toolbar still hosts the download status view");
    require([[[navigation toolbar] items] lastObject]==[items lastObject],
      @"Visible playback button matches the current screen state");
    if(hiddenPlayback) {
      UIView *button=[trailing customView];
      UIImageView *icon=nil;
      for(UIView *view in [button subviews])
        if([view isKindOfClass:[UIImageView class]]) icon=(UIImageView *)view;
      CABasicAnimation *rotation=(id)[[icon layer] animationForKey:@"RDLPPlaybackRotation"];
      require(rotation && [[rotation keyPath] isEqualToString:@"transform.rotation.z"] &&
        fabs([rotation duration]-3)<0.001 &&
        fabs([[rotation toValue] doubleValue]-[[rotation fromValue] doubleValue]-2*M_PI)<0.001 &&
        [rotation repeatCount]>1000,@"The visible CD rotates once every three seconds continuously");
      require([[[button layer] animationKeys] count]==0 &&
        [[[[[button subviews] objectAtIndex:0] layer] animationKeys] count]==0,
        @"The playback button and native surround remain stationary");
    }
  }
}
static void testDownloadedPlayback(UIWindow *window,NSString *directory) {
  [[NSFileManager defaultManager] removeItemAtPath:directory error:NULL];
  NSString *support=[directory stringByAppendingPathComponent:@"Support"], *downloads=[directory stringByAppendingPathComponent:@"Downloads"];
  RDLPOfflineLibrary *library=[[RDLPOfflineLibrary alloc] initWithSupportDirectory:support downloadDirectory:downloads];
  rdapp_store *store=NULL;
  require(rdapp_store_open([[support stringByAppendingPathComponent:@"retrodlp.sqlite"] fileSystemRepresentation],&store) &&
    rdapp_store_add_adhoc(store,"AAAAAAAAAAA","Native playback",NULL),@"Create real-player fixture");
  rdapp_store_close(store);
  require([[NSFileManager defaultManager] copyItemAtPath:[[NSBundle mainBundle] pathForResource:@"playback-fixture" ofType:@"mp4"]
    toPath:[downloads stringByAppendingPathComponent:@"fixture.mp4"] error:NULL],@"Copy short playback fixture");
  [library savePlaybackSeconds:10 forVideo:@"AAAAAAAAAAA"];
  NSDictionary *job=[NSDictionary dictionaryWithObjectsAndKeys:@"fixture.mp4",@"path",@"AAAAAAAAAAA",@"video_id",
    @"Native playback",@"title",@"Example Channel",@"channel",nil];
  UIViewController *previousRoot=[[window rootViewController] retain];
  RDLPDownloadsViewController *downloadsScreen=[[[RDLPDownloadsViewController alloc] initWithLibrary:library] autorelease];
  RDLPPlaylistsViewController *home=[[[RDLPPlaylistsViewController alloc] initWithLibrary:library] autorelease];
  UINavigationController *owner=[[[UINavigationController alloc] initWithRootViewController:home] autorelease];
  [window setRootViewController:owner]; pump();
  [owner pushViewController:downloadsScreen animated:NO]; pump();
  RDLPLibraryViewController *legacy=[[[RDLPLibraryViewController alloc] initWithLibrary:library
    mode:RDLPScreenLibrary playlist:nil video:nil] autorelease];
  [legacy view];
  NSArray *screens=[NSArray arrayWithObjects:home,downloadsScreen,legacy,nil];
  NSMutableArray *messages=[NSMutableArray array];
  for(UIViewController *screen in screens) [messages addObject:[[screen toolbarItems] objectAtIndex:2]];
  [library setTestProgress:[NSDictionary dictionaryWithObjectsAndKeys:@YES,@"active",@3,@"processed",@5,@"total",nil]];
  [library setTestStatus:@"Downloading"]; pump();
  for(NSUInteger i=0;i<[screens count];++i) requirePlaybackToolbar([screens objectAtIndex:i],[messages objectAtIndex:i],NO,YES);
  [library setTestProgress:nil]; [library setTestStatus:@""]; pump();
  [RDLPUIKit presentPlayer:owner library:library job:job];
  pump(); pump();
  RDLPDownloadedPlayerViewController *controller=(id)[owner presentedViewController];
  require([controller isKindOfClass:[RDLPDownloadedPlayerViewController class]],@"Downloaded videos use the AVFoundation player");
  RDLPPlayerViewController *presentation=[controller playerViewController];
  require(![controller isKindOfClass:[RDLPPlayerViewController class]] &&
    [presentation class]==[RDLPPlayerViewController class] && [presentation parentViewController]==controller &&
    [controller topViewController]==presentation && [presentation player]==[[controller queue] player],
    @"Session contains an ordinary player controller sharing the queue's AVPlayer");
  playbackWait(controller);
  require([[[controller queue] playlist] count]==1 && [[controller queue] currentIndex]==0,@"Presentation creates a one-item playlist");
  require([[controller player] rate]==1 && CMTimeGetSeconds([[controller player] currentTime])<2,@"Short playback starts at the beginning despite a saved checkpoint");
  RDLPPlayerControls *controls=[presentation valueForKey:@"controls"];
  require(![[controls previousButton] isEnabled] && ![[controls nextButton] isEnabled],@"One-item presentation disables previous and next");
  require([[presentation title] isEqualToString:@"Native playback"] && [[presentation navigationItem] leftBarButtonItem]==[controls audioButton] && [[presentation navigationItem] rightBarButtonItem]==[controls doneButton],@"Title, headphones, and Done occupy the native navigation bar");
  require([[playbackNowPlayingInfo() objectForKey:MPMediaItemPropertyTitle] isEqualToString:@"Native playback"],@"App adapter supplies title metadata");
  screenshot(window,[directory stringByAppendingPathComponent:@"playing.png"]);
  UINavigationController *playerNavigation=controller;
  UIViewController *playlistScreen=[[[UIViewController alloc] init] autorelease];
  [playerNavigation pushViewController:playlistScreen animated:NO]; pump();
  require([[controller player] rate]==1 && ![[controller valueForKey:@"stopped"] boolValue],@"Pushing a player screen preserves the playback session");
  require(![playerNavigation isNavigationBarHidden] && [playerNavigation isToolbarHidden],@"Pushed screens get navigation back without playback controls");
  [presentation setShowsPlaybackControls:NO];
  require(![playerNavigation isNavigationBarHidden],@"Offscreen player does not hide another screen's navigation bar");
  [presentation setShowsPlaybackControls:YES];
  [playerNavigation popViewControllerAnimated:NO]; pump();
  require([[controller player] rate]==1 && ![playerNavigation isToolbarHidden],@"Returning restores controls and keeps playback running");
  [[[controls playButton] target] performSelector:[[controls playButton] action] withObject:[controls playButton]]; pump();
  require([[controller player] rate]==0 && [[[controls playButton] accessibilityLabel] isEqualToString:@"Play"],@"Pause button pauses playback and changes its artwork");
  require([[playbackNowPlayingInfo() objectForKey:MPNowPlayingInfoPropertyPlaybackRate] doubleValue]==0,@"Pause freezes Now Playing time");
  screenshot(window,[directory stringByAppendingPathComponent:@"paused.png"]);
  [[controls slider] sendActionsForControlEvents:UIControlEventTouchDown];
  [[controls slider] setValue:1.0f/3.0f];
  [[controls slider] sendActionsForControlEvents:UIControlEventValueChanged];
  pump(); pump();
  require(fabs(CMTimeGetSeconds([[controller player] currentTime])-20)<1,@"Dragging scrubs the actual video before releasing the slider");
  require([[controller player] rate]==0,@"Scrubbing a paused video preserves pause");
  [[controls slider] sendActionsForControlEvents:UIControlEventTouchUpInside]; pump(); pump();
  require(fabs(CMTimeGetSeconds([[controller player] currentTime])-20)<1,@"Scrubber seeks the actual AVPlayer");
  require(fabs([[playbackNowPlayingInfo() objectForKey:MPNowPlayingInfoPropertyElapsedPlaybackTime] doubleValue]-20)<1,@"Paused scrubs update system metadata");
  [[[controls audioButton] target] performSelector:[[controls audioButton] action] withObject:[controls audioButton]]; pump();
  require([presentation isAudioOnly] && [[controller queue] isAudioOnly],@"Audio Only is wired from the visible control to the queue");
  for(AVPlayerItemTrack *track in [[[controller player] currentItem] tracks])
    if([[[track assetTrack] mediaType] isEqualToString:AVMediaTypeVideo]) require([track isEnabled],@"Audio-only mode preserves track enablement");
  require([presentation valueForKey:@"videoLayer"]==nil,@"Audio-only mode removes the rendering layer");
  screenshot(window,[directory stringByAppendingPathComponent:@"audio-only.png"]);
  [[[controls audioButton] target] performSelector:[[controls audioButton] action] withObject:[controls audioButton]]; pump();
  for(AVPlayerItemTrack *track in [[[controller player] currentItem] tracks])
    if([[[track assetTrack] mediaType] isEqualToString:AVMediaTypeVideo]) require([track isEnabled],@"Show Video preserves enabled video tracks");
  require([[presentation valueForKey:@"videoLayer"] player]==[controller player],@"Show Video restores the rendering layer and its player");
  if([[[NSBundle mainBundle] objectForInfoDictionaryKey:@"RDLPTestNowPlayingHold"] boolValue]) {
    /* Device-only window for locking, headset controls, and background audio. */
    playbackSeek([controller player],5); [[controller player] play];
    for(NSUInteger i=0;i<100;++i) pump();
  }
  [controller retain];
  for(NSUInteger mode=0;mode<2;++mode) {
    if(mode) {
      [library setTestProgress:[NSDictionary dictionaryWithObjectsAndKeys:@YES,@"active",@3,@"processed",@5,@"total",nil]];
      [library setTestStatus:@"Downloading"];
    }
    [controller playerViewController:presentation didRequestAudioOnly:mode!=0];
    playbackSeek([controller player],5); [[controller player] play];
    AVPlayerItem *item=[[controller player] currentItem];
    [[[controls doneButton] target] performSelector:[[controls doneButton] action] withObject:[controls doneButton]]; pump(); pump();
    require(![owner presentedViewController] && [RDLPDownloadedPlayerViewController hiddenPlayback]==controller &&
      [[controller player] rate]==1 && [presentation isAudioOnly] && [presentation valueForKey:@"videoLayer"]==nil,
      @"Done while playing keeps the same session running without a video layer");
    require(![owner isToolbarHidden] && [[playbackNowPlayingInfo() objectForKey:MPMediaItemPropertyTitle] isEqualToString:@"Native playback"],
      @"Hidden playback keeps the toolbar and Now Playing available without a status message");
    for(NSUInteger i=0;i<[screens count];++i) requirePlaybackToolbar([screens objectAtIndex:i],[messages objectAtIndex:i],YES,mode!=0);
    if(mode) {
      [owner popViewControllerAnimated:NO]; pump();
      requirePlaybackToolbar(home,[messages objectAtIndex:0],YES,YES);
      [owner pushViewController:downloadsScreen animated:NO]; pump();
    }
    NSNotificationCenter *center=[NSNotificationCenter defaultCenter];
    [center postNotificationName:UIApplicationWillResignActiveNotification object:nil];
    [center postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
    [center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    require([presentation isAudioOnly] && [[controller player] rate]==1,@"Foregrounding the app leaves a dismissed player in Audio Only");
    playbackRemote(controller,UIEventSubtypeRemoteControlPause); pump();
    UIBarButtonItem *reopen=[[downloadsScreen toolbarItems] lastObject];
    require([reopen image]!=nil && [reopen action]==@selector(reopenPlayer:) && [[controller player] rate]==0,
      @"Remote pause leaves the hidden session accessible from the trailing Play button");
    [[reopen target] performSelector:[reopen action] withObject:reopen]; pump(); pump();
    require([owner presentedViewController]==controller && [[controller player] currentItem]==item &&
      [RDLPDownloadedPlayerViewController hiddenPlayback]==nil && [[controller player] rate]==0 &&
      [presentation isAudioOnly]==(mode!=0),@"Reopen preserves the item and pause, restores temporary video, and preserves explicit Audio Only");
    require([[[downloadsScreen toolbarItems] lastObject] action]==NULL,@"Reopening removes the trailing Play button");
    for(NSUInteger i=0;i<[screens count];++i) requirePlaybackToolbar([screens objectAtIndex:i],[messages objectAtIndex:i],NO,mode!=0);
  }
  [[controller player] pause];
  [[[controls doneButton] target] performSelector:[[controls doneButton] action] withObject:[controls doneButton]]; pump(); pump();
  require(![owner presentedViewController] && [[controller player] rate]==0,@"Done while paused stops playback and returns to the library");
  require(![playbackNowPlayingInfo() count],@"Done while paused clears Now Playing metadata");
  for(NSUInteger i=0;i<[screens count];++i) requirePlaybackToolbar([screens objectAtIndex:i],[messages objectAtIndex:i],NO,YES);
  require(![owner isToolbarHidden],@"Stopping playback keeps the active download toolbar visible");
  [library setTestProgress:nil]; [library setTestStatus:@""]; pump();
  require(![RDLPUIKit hasHiddenPlayback] && [owner isToolbarHidden] &&
    [[[downloadsScreen toolbarItems] lastObject] action]==NULL,@"Done while paused leaves no reopen button or idle toolbar");
  [controller release];
  /* The session belongs to the modal container, including when its player
   * child is already offscreen and receives no further disappearance event. */
  [RDLPUIKit presentPlayer:owner library:library job:job]; pump(); pump();
  controller=[(RDLPDownloadedPlayerViewController *)[owner presentedViewController] retain];
  playbackWait(controller);
  UIViewController *other=[[[UIViewController alloc] init] autorelease];
  [controller pushViewController:other animated:NO]; pump();
  require([[controller player] rate]==1,@"A pushed screen does not end the session");
  [owner dismissViewControllerAnimated:NO completion:nil]; pump();
  require([[controller player] rate]==0 && [[controller valueForKey:@"stopped"] boolValue] &&
    ![controller valueForKey:@"checkpointObserver"],@"Dismissing from a pushed screen stops the container's playback and checkpoint observer");
  require(![playbackNowPlayingInfo() count],@"Container dismissal clears Now Playing even when the player child was hidden");
  [controller release];
  [RDLPUIKit presentPlayer:owner library:library job:job]; pump(); pump();
  controller=[(RDLPDownloadedPlayerViewController *)[owner presentedViewController] retain];
  playbackWait(controller);
  [controller playerViewControllerDidRequestDismissal:[controller playerViewController]]; pump(); pump();
  RDLPAppDelegate *receiver=[[RDLPAppDelegate alloc] init];
  RDLPPlaybackTestEvent *pause=[[RDLPPlaybackTestEvent alloc] initWithSubtype:UIEventSubtypeRemoteControlPause];
  [receiver remoteControlReceivedWithEvent:pause]; [pause release]; [receiver release];
  require([[controller player] rate]==0 && [RDLPDownloadedPlayerViewController hiddenPlayback]==controller,
    @"App delegate forwards legacy remote controls to the retained hidden session");
  [RDLPUIKit presentPlayer:owner library:library job:job]; pump(); pump();
  RDLPDownloadedPlayerViewController *replacement=(id)[owner presentedViewController];
  playbackWait(replacement);
  require(replacement!=controller && [[controller valueForKey:@"stopped"] boolValue] &&
    ![controller valueForKey:@"checkpointObserver"] && ![RDLPUIKit hasHiddenPlayback] &&
    [[replacement player] rate]==1,@"Selecting another download replaces the hidden session and removes its observers");
  [controller release];
  [[replacement player] pause];
  [replacement playerViewControllerDidRequestDismissal:[replacement playerViewController]]; pump(); pump();
  [window setRootViewController:previousRoot]; [previousRoot release];
  [library shutdown]; [library release];
}
static void testPlaylistSelection(UIWindow *window,NSString *directory) {
  [[NSFileManager defaultManager] removeItemAtPath:directory error:NULL];
  NSString *support=[directory stringByAppendingPathComponent:@"Support"], *downloads=[directory stringByAppendingPathComponent:@"Downloads"];
  RDLPLibrary *library=[[RDLPOfflineLibrary alloc] initWithSupportDirectory:support downloadDirectory:downloads];
  rdapp_store *store=NULL; int64_t key=0;
  require(rdapp_store_open([[support stringByAppendingPathComponent:@"retrodlp.sqlite"] fileSystemRepresentation],&store),@"Open playlist playback fixture");
  rdapp_entry entries[]={
    {.video_id="AAAAAAAAAAA",.title="First",.position=0},
    {.video_id="CCCCCCCCCCC",.title="Missing file",.position=1},
    {.video_id="BBBBBBBBBBB",.title="Second",.position=2},
    {.video_id="AAAAAAAAAAA",.title="Repeated first",.position=3},
    {.video_id="DDDDDDDDDDD",.title="Queued",.position=4},
    {.video_id="EEEEEEEEEEE",.title="Not downloaded",.position=5}};
  require(rdapp_store_snapshot(store,"PLplayback","Playback playlist",entries,6,&key) &&
    rdapp_store_enqueue(store,key,"AAAAAAAAAAA","18") &&
    rdapp_store_enqueue(store,key,"AAAAAAAAAAA","137+140") &&
    rdapp_store_enqueue(store,key,"BBBBBBBBBBB","18") &&
    rdapp_store_enqueue(store,key,"CCCCCCCCCCC","18"),@"Create playlist, duplicate entry, and multiple download qualities");
  for(NSUInteger i=0;i<4;++i) require(rdapp_store_claim(store,NULL,NULL),@"Assign fixture paths");
  NSString *pid=[NSString stringWithFormat:@"%lld",(long long)key];
  NSString *fixture=[[NSBundle mainBundle] pathForResource:@"playback-fixture" ofType:@"mp4"];
  for(NSDictionary *job in [library jobsForPlaylist:pid completedOnly:NO]) {
    if([[job objectForKey:@"format"] isEqualToString:@"18"] && ![[job objectForKey:@"video_id"] isEqualToString:@"CCCCCCCCCCC"]) {
      NSString *path=[library fileForJob:job];
      require(rdapp_make_directory([[path stringByDeletingLastPathComponent] fileSystemRepresentation]) &&
        [[NSFileManager defaultManager] copyItemAtPath:fixture toPath:path error:NULL],@"Write available playback fixture");
    }
    require(rdapp_store_finish(store,[[job objectForKey:@"id"] longLongValue],"complete",[[job objectForKey:@"format"] UTF8String],""),@"Complete fixture job, including deliberately missing files");
  }
  require(rdapp_store_enqueue(store,key,"DDDDDDDDDDD","18"),@"Queued video must not enter the playback queue");
  rdapp_store_close(store);
  [library savePlaybackSeconds:12 forVideo:@"AAAAAAAAAAA"];
  [library savePlaybackSeconds:24 forVideo:@"BBBBBBBBBBB"];
  RDLPPlaylistViewController *list=[[RDLPPlaylistViewController alloc] initWithLibrary:library playlist:[library playlistForID:pid]];
  UIViewController *previous=[[window rootViewController] retain];
  UINavigationController *navigation=[[UINavigationController alloc] initWithRootViewController:list];
  [window setRootViewController:navigation]; pump();
  [list tableView:[list tableView] didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:3 inSection:0]];
  pump(); pump();
  RDLPDownloadedPlayerViewController *player=(id)[list presentedViewController];
  require([player isKindOfClass:[RDLPDownloadedPlayerViewController class]],@"Playlist row presents the downloaded player");
  playbackWait(player);
  NSURL *first=[NSURL fileURLWithPath:[library fileForJob:[library jobForPlaylist:pid video:@"AAAAAAAAAAA" format:@"18"]]];
  NSURL *second=[NSURL fileURLWithPath:[library fileForJob:[library jobForPlaylist:pid video:@"BBBBBBBBBBB" format:@"18"]]];
  require([[[player queue] playlist] isEqualToArray:[NSArray arrayWithObjects:first,second,first,nil]] && [[player queue] currentIndex]==2,@"Available files retain playlist order and the tapped duplicate's exact index; missing/newer quality, queued and undownloaded entries are excluded");
  require([[player player] rate]==1 && CMTimeGetSeconds([[player player] currentTime])<2,@"Tapped duplicate autoplays short content from the beginning despite a saved bookmark");
  RDLPPlayerControls *controls=[[player playerViewController] valueForKey:@"controls"];
  require([[controls previousButton] isEnabled] && ![[controls nextButton] isEnabled],@"Transport availability reflects the selected playlist index");
  [[[controls previousButton] target] performSelector:[[controls previousButton] action] withObject:[controls previousButton]]; playbackWait(player);
  require([[player queue] currentIndex]==1 && [[player player] rate]==1 && CMTimeGetSeconds([[player player] currentTime])<2,@"Visible Previous button selects the preceding available short video and starts at the beginning");
  screenshot(window,[directory stringByAppendingPathComponent:@"playlist-player.png"]);
  [list dismissViewControllerAnimated:NO completion:nil]; pump();
  [window setRootViewController:previous]; [previous release]; [navigation release]; [list release];
  [library shutdown]; [library release];
}
static void testDeletedDownloadQuality(NSString *directory) {
  [[NSFileManager defaultManager] removeItemAtPath:directory error:NULL];
  NSString *support=[directory stringByAppendingPathComponent:@"Support"], *downloads=[directory stringByAppendingPathComponent:@"Downloads"];
  NSString *preference=[[RDLPLibrary preferredFormat] copy];
  RDLPLibrary *library=[[RDLPOfflineLibrary alloc] initWithSupportDirectory:support downloadDirectory:downloads];
  [RDLPLibrary savePreferredFormat:@"18"]; [library addVideoInput:@"AAAAAAAAAAA"];
  NSDictionary *playlist=[library adhocPlaylist], *low=[library jobForPlaylist:[playlist objectForKey:@"id"] video:@"AAAAAAAAAAA" format:@"18"];
  rdapp_store *store=NULL;
  require(rdapp_store_open([[support stringByAppendingPathComponent:@"retrodlp.sqlite"] fileSystemRepresentation],&store) &&
    rdapp_store_claim(store,ignoreRow,NULL),@"Claim Low download and assign its file path");
  low=[library jobForID:[low objectForKey:@"id"]];
  NSString *path=[library fileForJob:low];
  require([[NSFileManager defaultManager] createDirectoryAtPath:[path stringByDeletingLastPathComponent] withIntermediateDirectories:YES attributes:nil error:NULL] &&
    [@"completed low media" writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL],@"Create completed Low download");
  require(rdapp_store_finish(store,[[low objectForKey:@"id"] longLongValue],"complete","18",""),@"Record completed Low download");
  rdapp_store_close(store);
  [library removeDownload:[library jobForID:[low objectForKey:@"id"]]];
  require(![[NSFileManager defaultManager] fileExistsAtPath:path],@"Deleting Low removes its saved file");
  [RDLPLibrary savePreferredFormat:@"136+140"];
  RDLPPlaylistViewController *list=[[RDLPPlaylistViewController alloc] initWithLibrary:library playlist:playlist]; [list view];
  NSIndexPath *index=videoIndex(list,@"AAAAAAAAAAA",nil);
  [list tableView:[list tableView] didSelectRowAtIndexPath:index];
  require([[[library jobForPlaylist:[playlist objectForKey:@"id"] video:@"AAAAAAAAAAA" format:@"136+140"] objectForKey:@"state"] isEqualToString:@"queued"] &&
    [[[library jobForID:[low objectForKey:@"id"]] objectForKey:@"state"] isEqualToString:@"removed"],@"Low, delete, Medium, tap queues Medium and leaves Low removed");
  [list tableView:[list tableView] didSelectRowAtIndexPath:index];
  require([[library jobsForPlaylist:nil completedOnly:NO] count]==2,@"Repeated tap does not duplicate the replacement download");
  [list release]; [library shutdown]; [library release];
  [RDLPLibrary savePreferredFormat:preference]; [preference release];
}
static NSIndexPath *playlistIndex(RDLPPlaylistsViewController *controller,NSString *key) {
  NSArray *groups=sections(controller);
  for(NSUInteger section=0;section<[groups count];++section) {
    NSArray *rows=[[groups objectAtIndex:section] objectForKey:@"rows"];
    for(NSUInteger row=0;row<[rows count];++row)
      if([[[[rows objectAtIndex:row] objectForKey:@"playlist"] objectForKey:@"id"] isEqualToString:key])
        return [NSIndexPath indexPathForRow:(NSInteger)row inSection:(NSInteger)section];
  }
  require(NO,@"Find playlist for swipe deletion"); return nil;
}
static void testPlaylistSwipeDeletion(UIWindow *window,NSString *directory) {
  [[NSFileManager defaultManager] removeItemAtPath:directory error:NULL];
  NSString *support=[directory stringByAppendingPathComponent:@"Support"], *downloads=[directory stringByAppendingPathComponent:@"Downloads"];
  RDLPOfflineLibrary *library=[[RDLPOfflineLibrary alloc] initWithSupportDirectory:support downloadDirectory:downloads];
  rdapp_store *store=NULL; int64_t added=0,other=0,account=0,adhoc=0;
  require(rdapp_store_open([[support stringByAppendingPathComponent:@"retrodlp.sqlite"] fileSystemRepresentation],&store),@"Open playlist deletion fixture");
  rdapp_entry entry={0}; entry.video_id="AAAAAAAAAAA"; entry.title="Offline video";
  require(rdapp_store_snapshot(store,"PLswipe","Swipe target",&entry,1,&added) &&
    rdapp_store_snapshot(store,"PLother","Other playlist",NULL,0,&other) &&
    rdapp_store_snapshot(store,"PLaccount","Account playlist",NULL,0,&account) &&
    rdapp_store_discovered_playlist(store,"PLaccount","Account playlist") &&
    rdapp_store_add_adhoc(store,"BBBBBBBBBBB","Ad-Hoc video",&adhoc),@"Create added, account and protected system playlists");
  NSString *key=[NSString stringWithFormat:@"%lld",(long long)added];
  NSString *otherKey=[NSString stringWithFormat:@"%lld",(long long)other];
  NSString *accountKey=[NSString stringWithFormat:@"%lld",(long long)account];
  RDLPPlaylistsViewController *root=[[RDLPPlaylistsViewController alloc] initWithLibrary:library];
  UIViewController *previous=[[window rootViewController] retain];
  UINavigationController *navigation=[[UINavigationController alloc] initWithRootViewController:root];
  [window setRootViewController:navigation]; [root view]; [root refresh:nil]; pump();
  NSIndexPath *index=playlistIndex(root,key);
  require([root tableView:[root tableView] canEditRowAtIndexPath:index] &&
    [root tableView:[root tableView] editingStyleForRowAtIndexPath:index]==UITableViewCellEditingStyleDelete,@"Added playlists expose swipe Delete");
  require(![root tableView:[root tableView] canEditRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]] &&
    ![root tableView:[root tableView] canEditRowAtIndexPath:playlistIndex(root,[NSString stringWithFormat:@"%lld",(long long)adhoc])],@"All Downloads and Ad-Hoc cannot be deleted");
  [root tableView:[root tableView] willBeginEditingRowAtIndexPath:index];
  [root tableView:[root tableView] didEndEditingRowAtIndexPath:index]; pump();
  require([library playlistForID:key]!=nil,@"Dismissing the swipe preserves the playlist");
  index=playlistIndex(root,key);
  [root tableView:[root tableView] willBeginEditingRowAtIndexPath:index];
  [library setValue:[NSNumber numberWithBool:YES] forKey:@"busy_"];
  [library setValue:[NSDictionary dictionaryWithObject:@"sync" forKey:@"type"] forKey:@"activeCommand_"];
  require(![root tableView:[root tableView] canEditRowAtIndexPath:index],@"Active playlist sync disables playlist deletion");
  [root tableView:[root tableView] commitEditingStyle:UITableViewCellEditingStyleDelete forRowAtIndexPath:index]; pump();
  require([library playlistForID:key]!=nil,@"Work beginning during swipe blocks removal");
  [library setValue:[NSNumber numberWithBool:NO] forKey:@"busy_"];
  [library setValue:nil forKey:@"activeCommand_"]; index=playlistIndex(root,key);
  [root tableView:[root tableView] willBeginEditingRowAtIndexPath:index];
  [library enqueuePlaylist:key video:@"AAAAAAAAAAA" format:@"18"];
  require([root tableView:[root tableView] canEditRowAtIndexPath:index],@"Queued downloads allow playlist removal with retained history");
  [root tableView:[root tableView] didEndEditingRowAtIndexPath:index]; pump();
  NSDictionary *job=[library jobForPlaylist:key video:@"AAAAAAAAAAA" format:@"18"];
  require(rdapp_store_finish(store,[[job objectForKey:@"id"] longLongValue],"complete","18",""),@"Record completed download");
  require([root tableView:[root tableView] canEditRowAtIndexPath:playlistIndex(root,key)],@"Completed downloads allow playlist removal with retained history");
  [library removeDownload:job];
  index=playlistIndex(root,key);
  [root tableView:[root tableView] willBeginEditingRowAtIndexPath:index];
  NSArray *snapshot=sections(root);
  require(rdapp_store_discovered_playlist(store,"PLswipe","Promoted target"),@"Move swiped playlist to another section");
  [root refresh:nil]; pump();
  require(sections(root)==snapshot,@"Refresh preserves the swiped section and row");
  [root tableView:[root tableView] commitEditingStyle:UITableViewCellEditingStyleDelete forRowAtIndexPath:index];
  require([library playlistForID:key]!=nil,@"Deletion waits until UIKit's commit callback returns");
  pump();
  require(![library playlistForID:key] && [library playlistForID:otherKey] && [library playlistForID:accountKey],@"Delete uses playlist identity after discovery promotion");
  require([library jobForID:[job objectForKey:@"id"]]!=nil,@"Removing playlist membership retains download history");
  nativeDelete(root,playlistIndex(root,otherKey));
  require(![library playlistForID:otherKey] && [root tableView:[root tableView] numberOfRowsInSection:1]==0,@"Native Delete removes the last Added Playlists row without recursive reload");
  nativeDelete(root,playlistIndex(root,accountKey));
  require(![library playlistForID:accountKey] && [root tableView:[root tableView] numberOfRowsInSection:2]==0 && [library adhocPlaylist],@"Native Delete removes the last My Playlists row and retains Ad-Hoc");
  require(rdapp_store_discovered_playlist(store,"WL","Watch Later") && rdapp_store_discovered_playlist(store,"HL","History"),@"Discover unsupported playlist types");
  [root refresh:nil]; pump();
  require([root tableView:[root tableView] numberOfRowsInSection:3]==2 && [root tableView:[root tableView] numberOfRowsInSection:2]==0,@"Unsupported playlists appear in their own table section");
  NSDictionary *unsupported=[[library unsupportedPlaylists] objectAtIndex:0];
  RDLPPlaylistViewController *detail=[[RDLPPlaylistViewController alloc] initWithLibrary:library playlist:unsupported];
  [detail view]; [detail refresh:nil]; pump();
  require(![[[detail navigationItem] rightBarButtonItem] isEnabled],@"Unsupported playlist disables Sync");
  NSArray *pendingCommands=[[[library valueForKey:@"commands_"] copy] autorelease];
  [detail sync:nil]; [library syncPlaylistInput:@"https://www.youtube.com/playlist?list=WL"]; [library syncAll];
  require([[library valueForKey:@"commands_"] isEqual:pendingCommands] && ![library hasPlaylistsToSync],@"Only unsupported and Ad-Hoc playlists adds no manual or automatic sync work");
  require([root tableView:[root tableView] canEditRowAtIndexPath:playlistIndex(root,[unsupported objectForKey:@"id"])],@"Unsupported playlists remain removable");
  [detail release];
  rdapp_store_close(store);
  [window setRootViewController:previous]; [previous release]; pump();
  [navigation release]; [root release]; [library shutdown]; [library release];
}
#import "ios_collection_test.h"
@class RDLPIOSOfflineTest;
static void captureAdaptiveToolbar(RDLPIOSOfflineTest *test,NSString *documents);
@interface RDLPIOSOfflineTest : UIResponder <UIApplicationDelegate> {
  UIWindow *window_;
  RDLPOfflineLibrary *library_;
  RDLPOfflineNavigationController *navigation_;
  NSString *documents_;
}
@end
static void captureAdaptiveToolbar(RDLPIOSOfflineTest *test,NSString *documents) {
  UIWindow *window=[test valueForKey:@"window_"];
  RDLPOfflineLibrary *library=[[[RDLPOfflineLibrary alloc]
    initWithSupportDirectory:[documents stringByAppendingPathComponent:@"AdaptiveSupport"]
    downloadDirectory:[documents stringByAppendingPathComponent:@"AdaptiveDownloads"]] autorelease];
  UINavigationController *navigation=[[[RDLPOfflineNavigationController alloc] init] autorelease];
  [window setRootViewController:navigation]; [navigation view];
  RDLPPlaylistsViewController *root=(id)[[[RDLPPlaylistsViewController alloc] initWithLibrary:library] autorelease];
  [navigation setViewControllers:[NSArray arrayWithObject:root] animated:NO];
  [root view]; [root refresh:nil]; pump();
  RDLPStatusBarView *bar=[root valueForKey:@"statusBar_"];
  UIProgressView *single=[bar valueForKey:@"progress_"], *video=[bar valueForKey:@"video_"], *audio=[bar valueForKey:@"audio_"];
  NSDictionary *tracks=[NSDictionary dictionaryWithObjectsAndKeys:
    [NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:38],@"completed",[NSNumber numberWithInt:100],@"expected",nil],@"video",
    [NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:86],@"completed",[NSNumber numberWithInt:100],@"expected",nil],@"audio",nil];
  [library setTestProgress:[NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithBool:YES],@"active",tracks,@"tracks",nil]];
  [library setTestStatus:@"Downloading (2.1 Mbps)"]; [root refresh:nil]; pump();
  require([single isHidden] && ![video isHidden] && ![audio isHidden] &&
    fabsf([video progress]-0.38f)<0.01f && fabsf([audio progress]-0.86f)<0.01f &&
    [bar frame].size.width<=[bar maximumWidth],@"Focused capture shows both adaptive tracks");
  screenshot(window,[documents stringByAppendingPathComponent:@"toolbar-adaptive-progress.png"]);
}
@implementation RDLPIOSOfflineTest
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options;
{
  (void)application; (void)options; [AIFontAwesome registerBundledFonts];
  documents_=[[NSSearchPathForDirectoriesInDomains(NSDocumentDirectory,NSUserDomainMask,YES) objectAtIndex:0] copy];
  window_=[[UIWindow alloc] initWithFrame:[[UIScreen mainScreen] bounds]];
  [window_ setRootViewController:[[[UIViewController alloc] init] autorelease]]; [window_ makeKeyAndVisible];
  [self performSelector:@selector(run) withObject:nil afterDelay:0.5]; return YES;
}
- (id)show:(RDLPScreen)mode playlist:(NSDictionary *)playlist video:(NSDictionary *)video;
{
  id controller=mode==RDLPScreenLibrary?(id)[[[RDLPPlaylistsViewController alloc] initWithLibrary:library_] autorelease]:
    (mode==RDLPScreenPlaylist?(id)[[[RDLPPlaylistViewController alloc] initWithLibrary:library_ playlist:playlist] autorelease]:
    (mode==RDLPScreenDownloads?(id)[[[RDLPDownloadsViewController alloc] initWithLibrary:library_] autorelease]:
    (mode==RDLPScreenQueue?(id)[[[RDLPQueueViewController alloc] initWithLibrary:library_] autorelease]:
    [[[RDLPLibraryViewController alloc] initWithLibrary:library_ mode:mode playlist:playlist video:video] autorelease])));
  if([navigation_ presentedViewController]) {
    [navigation_ dismissViewControllerAnimated:NO completion:nil]; pump(); pump();
  }
  [controller view];
  NSArray *initial=[[controller valueForKey:@"sections_"] retain];
  require(initial!=nil && ![[controller valueForKey:@"listLoader_"] isLoading],@"Initial screen data is ready before presentation");
  [navigation_ setViewControllers:[NSArray arrayWithObject:controller] animated:NO];
  require([controller valueForKey:@"sections_"]==initial && ![[controller valueForKey:@"listLoader_"] isLoading],@"Appearance retains row sources without another request");
  UIViewController *cover=[[[UIViewController alloc] init] autorelease];
  [navigation_ pushViewController:cover animated:NO];
  require([controller valueForKey:@"sections_"]==initial,@"Navigating away retains row sources");
  [navigation_ popViewControllerAnimated:NO];
  require([controller valueForKey:@"sections_"]==initial && ![[controller valueForKey:@"listLoader_"] isLoading],@"Returning does not reload unchanged content");
  [initial release];
  [controller refresh:nil]; pump(); return controller;
}
- (void)run;
{
  if([[UIApplication sharedApplication] applicationState]!=UIApplicationStateActive) {
    [self performSelector:@selector(run) withObject:nil afterDelay:0.5]; return;
  }
  /* Long timer checks must remain in the foreground on unattended devices. */
  BOOL idleTimerDisabled=[[UIApplication sharedApplication] isIdleTimerDisabled];
  [[UIApplication sharedApplication] setIdleTimerDisabled:YES];
  [@"RUNNING" writeToFile:[documents_ stringByAppendingPathComponent:@"result.txt"] atomically:YES encoding:NSUTF8StringEncoding error:NULL];
  NSString *report=@"PASS";
  @try {
    if([[[NSBundle mainBundle] objectForInfoDictionaryKey:@"RDLPTestRowsOnly"] boolValue]) {
      testSharedVideoRows([documents_ stringByAppendingPathComponent:[[NSProcessInfo processInfo] globallyUniqueString]]);
      [@"PASS: shared video rows and bounded job batches" writeToFile:[documents_ stringByAppendingPathComponent:@"result.txt"] atomically:YES encoding:NSUTF8StringEncoding error:NULL];
      [[UIApplication sharedApplication] setIdleTimerDisabled:idleTimerDisabled]; return;
    }
    if([[[NSBundle mainBundle] objectForInfoDictionaryKey:@"RDLPTestIconsOnly"] boolValue]) {
      testIOSIconScale();
      [@"PASS: icon pixels, screen scale, status cache reuse, and compatible template rendering" writeToFile:[documents_ stringByAppendingPathComponent:@"result.txt"] atomically:YES encoding:NSUTF8StringEncoding error:NULL];
      [[UIApplication sharedApplication] setIdleTimerDisabled:idleTimerDisabled]; return;
    }
    if([[[NSBundle mainBundle] objectForInfoDictionaryKey:@"RDLPTestAdaptiveCaptureOnly"] boolValue]) {
      captureAdaptiveToolbar(self,documents_);
      [@"PASS: independent adaptive video and audio toolbar progress and screenshot capture" writeToFile:[documents_ stringByAppendingPathComponent:@"result.txt"] atomically:YES encoding:NSUTF8StringEncoding error:NULL];
      [[UIApplication sharedApplication] setIdleTimerDisabled:idleTimerDisabled]; return;
    }
    collectionTest(window_); formCollectionTest(window_);
    if([[[NSBundle mainBundle] objectForInfoDictionaryKey:@"RDLPTestLocalizationOnly"] boolValue]) {
      testSharedLocalization([documents_ stringByAppendingPathComponent:@"LocalizationFixture"]);
      [@"PASS: native shared bundle localization, owned C UTF-8, translated rows/status, stable identifiers and paths" writeToFile:[documents_ stringByAppendingPathComponent:@"result.txt"] atomically:YES encoding:NSUTF8StringEncoding error:NULL];
      [[UIApplication sharedApplication] setIdleTimerDisabled:idleTimerDisabled]; return;
    }
    if([[[NSBundle mainBundle] objectForInfoDictionaryKey:@"RDLPTestNotificationsOnly"] boolValue]) {
      testIOSLifecycle([documents_ stringByAppendingPathComponent:@"LifecycleFixture"]);
      testIOSDownloadNotifications([documents_ stringByAppendingPathComponent:@"NotificationFixture"]);
      [@"PASS: production scheduler/delegate notifications, foreground suppression, foreground alert/badge cleanup, and background lifecycle" writeToFile:[documents_ stringByAppendingPathComponent:@"result.txt"] atomically:YES encoding:NSUTF8StringEncoding error:NULL];
      return;
    }
    /* UI-only runs still exercise the shared bridge and native interactions;
       the independent playback suite can be run separately on the device. */
    if(![[[NSBundle mainBundle] objectForInfoDictionaryKey:@"RDLPTestUIOnly"] boolValue]) {
      testIOSPlaybackWrites([documents_ stringByAppendingPathComponent:@"PlaybackWrites"]);
      testIOSPlaybackProgress([documents_ stringByAppendingPathComponent:@"PlaybackFixture"]);
      testIOSPlaylistPlayback([documents_ stringByAppendingPathComponent:@"PlaylistPlayback"]);
      testPlaylistSelection(window_,[documents_ stringByAppendingPathComponent:@"PlaylistSelection"]);
      testIOSNowPlaying([documents_ stringByAppendingPathComponent:@"NowPlaying"]);
      testDownloadedPlayback(window_,[documents_ stringByAppendingPathComponent:@"NativePlayback"]);
    }
    if([[[NSBundle mainBundle] objectForInfoDictionaryKey:@"RDLPTestPlaybackOnly"] boolValue]) {
      [@"PASS: playlist filtering/order/duplicates, per-video resume, automatic advancement, rapid navigation, Now Playing, audio-only, autoplay, debounced paused/background checkpoints, and first/last ten-percent reset" writeToFile:[documents_ stringByAppendingPathComponent:@"result.txt"] atomically:YES encoding:NSUTF8StringEncoding error:NULL];
      return;
    }
    testDeletedDownloadQuality([documents_ stringByAppendingPathComponent:@"DeletedQuality"]);
    testPlaylistSwipeDeletion(window_,[documents_ stringByAppendingPathComponent:@"PlaylistDeletion"]);
    if([[[NSBundle mainBundle] objectForInfoDictionaryKey:@"RDLPTestInteractionOnly"] boolValue]) {
      [@"PASS: player controls, audio-only, debounced paused/background checkpoints, first/last ten-percent reset, autoplay/resume, and Low/delete/Medium redownload" writeToFile:[documents_ stringByAppendingPathComponent:@"result.txt"] atomically:YES encoding:NSUTF8StringEncoding error:NULL];
      return;
    }
    testIOSIconScale();
    testSharedMetadata();
    testDownloadSections();
    testSharedVideoRows([documents_ stringByAppendingPathComponent:@"RowFixture"]); testSharedAsyncLists();
    testSharedStatus([documents_ stringByAppendingPathComponent:@"StatusFixture"]);
    testIOSLifecycle([documents_ stringByAppendingPathComponent:@"LifecycleFixture"]);
    testSharedWorker([documents_ stringByAppendingPathComponent:@"WorkerFixture"]);
    testIOSDownloadNotifications([documents_ stringByAppendingPathComponent:@"NotificationFixture"]);
    {
      RDLPStatusTestLibrary *errors=[[[RDLPStatusTestLibrary alloc] initWithSupportDirectory:[documents_ stringByAppendingPathComponent:@"Alerts/Support"] downloadDirectory:[documents_ stringByAppendingPathComponent:@"Alerts/Downloads"]] autorelease];
      RDLPAppDelegate *presenter=[[RDLPAppDelegate alloc] init];
      [presenter setValue:errors forKey:@"library_"];
      [errors showStatus:@"Downloading"];
      [errors importCookies:@"/synthetic-missing-cookie-file"];
      [presenter performSelector:@selector(showNextError)]; pump();
      UIAlertView *first=[presenter valueForKey:@"errorAlert_"];
      require([first isVisible] && [[first title] isEqualToString:@"Couldn’t import cookies"],@"Shared error becomes a native alert");
      [errors importCookies:@"/synthetic-missing-cookie-file"];
      [presenter performSelector:@selector(showNextError)];
      require([presenter valueForKey:@"errorAlert_"]==first && [errors hasErrors],@"A second error waits behind the native alert");
      [first dismissWithClickedButtonIndex:0 animated:NO]; pump(); pump();
      UIAlertView *second=[presenter valueForKey:@"errorAlert_"];
      require([second isVisible] && ![errors hasErrors],@"Next error appears after dismissal");
      [second dismissWithClickedButtonIndex:0 animated:NO]; pump(); pump();
      require(![presenter valueForKey:@"errorAlert_"] && [[errors status] isEqualToString:@"Downloading"],@"Alerts leave download status alone");
      [presenter release];
    }
    require([[NSBundle mainBundle] pathForResource:@"cacert" ofType:@"pem"]==nil,@"Isolated bundle must not contain a CA resource");
    require([RDLPUIKit statusIcon:@"Downloaded"]!=nil && [RDLPUIKit queueActionIcon:YES]!=nil && [RDLPUIKit queueActionIcon:NO]!=nil,@"Status and queue action glyphs render");
    NSString *base=[documents_ stringByAppendingPathComponent:@"Fixture"];
    [[NSFileManager defaultManager] removeItemAtPath:base error:NULL];
    NSString *support=[base stringByAppendingPathComponent:@"Support"], *downloads=[base stringByAppendingPathComponent:@"Downloads"];
    rdapp_make_directory([support fileSystemRepresentation]); rdapp_make_directory([downloads fileSystemRepresentation]);
    rdapp_store *store=NULL; long long pid=0, other=0;
    require(rdapp_store_open([[support stringByAppendingPathComponent:@"retrodlp.sqlite"] fileSystemRepresentation],&store),@"Open fixture");
    rdapp_entry entries[]={{.video_id="AAAAAAAAAAA",.title="A playable video",.position=0},{.video_id="BBBBBBBBBBB",.title="Failed and queued video",.position=1},{.video_id="CCCCCCCCCCC",.title="Missing video",.position=2},{.video_id="CCCCCCCCCCC",.title="Repeated video",.position=3}};
    entries[0].channel="Example Channel"; entries[0].duration=754; entries[0].has_duration=1;
    entries[1].duration=0; entries[1].has_duration=1;
    entries[2].channel="Original Channel";
    require(rdapp_store_snapshot(store,"PLfixture","Offline Test Playlist",entries,4,&pid),@"Create fixture playlist");
    require(rdapp_store_snapshot(store,"PLaccount","Account Playlist",NULL,0,&other),@"Create account playlist");
    require(rdapp_store_discovered_playlist(store,"PLaccount","Account Playlist"),@"Promote account fixture");
    require(rdapp_store_enqueue(store,pid,"AAAAAAAAAAA","18"),@"Create completed job");
    require(rdapp_store_claim(store,ignoreRow,NULL),@"Claim completed fixture");
    require(rdapp_store_finish(store,1,"complete","18",""),@"Finish fixture");
    require(rdapp_store_enqueue(store,pid,"BBBBBBBBBBB","136+140"),@"Create failed quality");
    require(rdapp_store_claim(store,ignoreRow,NULL),@"Claim failed fixture");
    require(rdapp_store_finish(store,2,"failed","","Synthetic failure"),@"Fail fixture");
    require(rdapp_store_enqueue(store,pid,"BBBBBBBBBBB","18"),@"Create queued quality");
    require(rdapp_store_enqueue(store,pid,"AAAAAAAAAAA","137+140"),@"Create missing quality");
    require(rdapp_store_cancel(store,3),@"Hold queued fixture");
    require(rdapp_store_claim(store,ignoreRow,NULL),@"Claim missing fixture");
    require(rdapp_store_retry(store,3),@"Restore queued fixture");
    require(rdapp_store_finish(store,4,"complete","137+140",""),@"Complete missing quality");
    rdapp_store_close(store);
    /* Publish the synthetic file before bridge startup reconciliation. */
    library_=[[RDLPOfflineLibrary alloc] initWithSupportDirectory:support downloadDirectory:downloads]; require(library_!=nil,@"Open bridge");
    NSDictionary *first=nil; for(NSDictionary *job in [library_ jobsForPlaylist:nil completedOnly:NO]) if([[job objectForKey:@"id"] isEqualToString:@"1"]) first=job;
    NSString *file=[library_ fileForJob:first];
    [[NSFileManager defaultManager] createDirectoryAtPath:[file stringByDeletingLastPathComponent] withIntermediateDirectories:YES attributes:nil error:NULL];
    require([[NSData dataWithContentsOfFile:[[NSBundle mainBundle] pathForResource:@"fixture" ofType:@"mp4"]] writeToFile:file atomically:YES],@"Copy synthetic local media");
    require(rdapp_store_open([[support stringByAppendingPathComponent:@"retrodlp.sqlite"] fileSystemRepresentation],&store),@"Reopen fixture");
    require(rdapp_store_finish(store,1,"complete","18",""),@"Publish completed fixture");
    require(rdapp_store_reconcile(store,[downloads fileSystemRepresentation]),@"Reconcile offline fixture without starting a worker"); rdapp_store_close(store);
    testSharedLists(library_);
    [library_ startDownloads]; require(![library_ isPaused],@"Automatic queue startup");
    navigation_=[[RDLPOfflineNavigationController alloc] init]; [window_ setRootViewController:navigation_];
    RDLPOfflineLibrary *emptyLibrary=[[[RDLPOfflineLibrary alloc] initWithSupportDirectory:[base stringByAppendingPathComponent:@"EmptySupport"] downloadDirectory:[base stringByAppendingPathComponent:@"EmptyDownloads"]] autorelease];
    require(emptyLibrary!=nil,@"Open empty queue fixture"); [emptyLibrary setTestStatus:@""];
    RDLPQueueViewController *emptyQueue=[[[RDLPQueueViewController alloc] initWithLibrary:emptyLibrary] autorelease];
    [navigation_ setViewControllers:[NSArray arrayWithObject:emptyQueue] animated:NO]; [emptyQueue view]; [emptyQueue refresh:nil]; pump();
    require([[emptyQueue tableView] numberOfRowsInSection:0]==0 && [navigation_ isToolbarHidden] && [[emptyQueue tableView] tableFooterView]==nil && ![emptyQueue respondsToSelector:@selector(tableView:titleForFooterInSection:)],@"Empty Queue has no placeholder section, footer, or idle toolbar");
    [RDLPLibrary savePreferredFormat:@"137+140"];
    RDLPQueueViewController *revealQueue=[[[RDLPQueueViewController alloc] initWithLibrary:library_] autorelease];
    [revealQueue showJobInQueue:[[library_ queueRows] objectAtIndex:0]];
    require(![[revealQueue valueForKey:@"listLoader_"] isLoading] && [[revealQueue tableView] indexPathForSelectedRow]!=nil,@"Fresh Queue reveal prepares selection without a second background load");
    [revealQueue setView:nil]; [revealQueue performSelector:@selector(viewDidUnload)];
    require([revealQueue valueForKey:@"collectionAdapter_"]==nil && [revealQueue valueForKey:@"listLoader_"]==nil,@"Legacy view disposal detaches the borrowed table adapter and worker");
    [revealQueue view];
    require([revealQueue valueForKey:@"sections_"]!=nil && ![[revealQueue valueForKey:@"listLoader_"] isLoading],@"Recreated views prepare content before presentation again");
    RDLPPlaylistsViewController *root=[self show:RDLPScreenLibrary playlist:nil video:nil];
    testIOSIconImage([[[root navigationItem] rightBarButtonItem] image],26,[[UIScreen mainScreen] scale],YES);
    require([root isKindOfClass:[UITableViewController class]] && [root view]==[root tableView],@"Fresh-launch home is a native table controller");
    require([[root title] isEqualToString:@"Playlists"] && [[root tableView] style]==UITableViewStylePlain,@"Plain Playlists home");
    require([[root toolbarItems] count]==5 && ![navigation_ isToolbarHidden],@"ENIL-style home toolbar");
    UIBarButtonItem *queueButton=[[root toolbarItems] objectAtIndex:0];
    require([queueButton image]!=nil && [queueButton action]==@selector(queue:),@"Leading Queue button");
    RDLPStatusBarView *bar=[root valueForKey:@"statusBar_"];
    UIProgressView *barProgress=[bar valueForKey:@"progress_"];
    require(bar!=nil && [barProgress isHidden],@"Idle status is text only");
    CGRect homeTableFrame=[[root tableView] frame];
    [library_ setTestProgress:[NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithBool:YES],@"active",@3,@"processed",@5,@"total",@1,@"failed",@1,@"cancelled",nil]];
    [library_ setTestStatus:@"Downloading"]; [root refresh:nil]; pump();
    require(![barProgress isHidden] && [barProgress progress]>0.59f && [barProgress progress]<0.61f && CGRectEqualToRect(homeTableFrame,[[root tableView] frame]),@"Toolbar progress preserves table geometry");
    screenshot(window_,[documents_ stringByAppendingPathComponent:@"toolbar-progress.png"]);
    NSDictionary *adaptive=@{@"active":@YES,@"tracks":@{
      @"video":@{@"completed":@38,@"expected":@100},@"audio":@{@"completed":@86,@"expected":@100}}};
    [library_ setTestProgress:adaptive]; [library_ setTestStatus:@"Downloading (2.1 Mbps)"];
    [root refresh:nil]; pump();
    UIProgressView *videoProgress=[bar valueForKey:@"video_"], *audioProgress=[bar valueForKey:@"audio_"];
    require([barProgress isHidden] && ![videoProgress isHidden] && ![audioProgress isHidden] &&
      fabsf([videoProgress progress]-0.38f)<0.01f && fabsf([audioProgress progress]-0.86f)<0.01f &&
      CGRectGetMaxX([videoProgress frame])<CGRectGetMinX([[bar valueForKey:@"audioLabel_"] frame]) &&
      CGRectContainsRect([bar bounds],[audioProgress frame]) && [bar frame].size.width<=[bar maximumWidth] &&
      CGRectEqualToRect(homeTableFrame,[[root tableView] frame]),@"Adaptive toolbar fits two independent tracks beside Queue without shifting the table");
    require([[videoProgress accessibilityLabel] isEqualToString:@"Video"] && [[audioProgress accessibilityLabel] isEqualToString:@"Audio"],@"VoiceOver can distinguish the track meters");
    screenshot(window_,[documents_ stringByAppendingPathComponent:@"toolbar-adaptive-progress.png"]);
    [bar setStatus:@"A very long download status that must fit beside the queue button without obscuring it" progress:[library_ activityProgress] busy:NO];
    require([bar frame].size.width<=[bar maximumWidth],@"Long status fits beside Queue");
    [library_ setTestProgress:nil]; [root refresh:nil]; pump();
    [library_ setTestBusy:YES]; [root refresh:nil]; pump();
    require(![barProgress isHidden] && [barProgress progress]==0 && [videoProgress isHidden] && [audioProgress isHidden] &&
      [[[[[root toolbarItems] lastObject] customView] subviews] count]==0,@"Non-adaptive work restores the single determinate track without a spinner");
    [library_ setTestBusy:NO]; [root refresh:nil]; pump();
    [root queue:nil]; pump(); pump();
    UINavigationController *queueModal=(UINavigationController *)[navigation_ presentedViewController];
    require([queueModal isKindOfClass:[UINavigationController class]] && [navigation_ topViewController]==root,@"Queue presents modally without changing home stack");
    RDLPQueueViewController *modalQueue=(RDLPQueueViewController *)[queueModal topViewController];
    require([[modalQueue title] isEqualToString:@"Download Queue"] && [[[modalQueue navigationItem] rightBarButtonItem] action]==@selector(dismissQueue:),@"Queue has Done dismissal");
    [root queue:nil];
    require([navigation_ presentedViewController]==queueModal,@"Repeated Queue action reuses modal");
    [modalQueue showJobInQueue:[[library_ jobsForPlaylist:nil completedOnly:NO] objectAtIndex:0]];
    require([queueModal presentedViewController]==nil,@"Reveal inside Queue does not nest another modal");
    screenshot(window_,[documents_ stringByAppendingPathComponent:@"queue-modal.png"]);
    [modalQueue dismissQueue:nil]; pump(); pump();
    require([navigation_ presentedViewController]==nil && ![navigation_ isToolbarHidden] && [navigation_ topViewController]==root,@"Done restores home toolbar");
    [root settings:nil]; pump(); pump();
    UINavigationController *settingsModal=(UINavigationController *)[navigation_ presentedViewController];
    require([settingsModal isKindOfClass:[UINavigationController class]] && [navigation_ topViewController]==root,@"Settings presents modally");
    RDLPSettingsViewController *modalSettings=(RDLPSettingsViewController *)[settingsModal topViewController];
    require([modalSettings isKindOfClass:[UITableViewController class]] && [modalSettings view]==[modalSettings tableView] && [[modalSettings tableView] tableFooterView]==nil,@"Settings is a table controller without a status footer");
    require([[modalSettings title] isEqualToString:@"Settings"] && [[[modalSettings navigationItem] rightBarButtonItem] action]==@selector(dismissSettings:),@"Settings has Done");
    [root settings:nil]; require([navigation_ presentedViewController]==settingsModal,@"Settings does not stack duplicate modals");
    screenshot(window_,[documents_ stringByAppendingPathComponent:@"settings-modal.png"]);
    [modalSettings dismissSettings:nil]; pump(); pump();
    require([navigation_ presentedViewController]==nil && [navigation_ topViewController]==root && ![navigation_ isToolbarHidden],@"Done restores Playlists");
    require([[[root navigationItem] leftBarButtonItem] image]!=nil && [[[root navigationItem] leftBarButtonItem] action]==@selector(settings:),@"Settings gear");
    require([[[root navigationItem] rightBarButtonItem] image]!=nil && [[[root navigationItem] rightBarButtonItem] action]==@selector(showPlaylistActions:),@"Font Awesome plus opens playlist actions");
    require(findRow(root,@"queue")==nil && [[[sections(root) objectAtIndex:0] objectForKey:@"rows"] count]==1,@"System contains only All Downloads");
    require(findRow(root,@"settings")==nil,@"Settings moved out of playlist list");
    require(![root respondsToSelector:@selector(tableView:viewForHeaderInSection:)] || [root tableView:[root tableView] viewForHeaderInSection:0]==nil,@"Home uses standard section headers");
    require(![root respondsToSelector:@selector(tableView:titleForFooterInSection:)] || [root tableView:[root tableView] titleForFooterInSection:1]==nil,@"Home has no placeholder section footer");
    require(![root respondsToSelector:@selector(tableView:heightForHeaderInSection:)] || [root tableView:[root tableView] heightForHeaderInSection:1]==[[root tableView] sectionHeaderHeight],@"Home uses default section header height");
    [root showPlaylistActions:nil]; pump();
    UIActionSheet *sheet=[root valueForKey:@"playlistActions_"];
    require(sheet!=nil && [sheet numberOfButtons]==5,@"Add commands, playlist commands and Cancel");
    require([[sheet buttonTitleAtIndex:0] isEqualToString:@"Add Video…"] && [[sheet buttonTitleAtIndex:1] isEqualToString:@"Add Playlist…"] && [[sheet buttonTitleAtIndex:2] isEqualToString:@"Sync Added Playlists…"] && [[sheet buttonTitleAtIndex:3] isEqualToString:@"Sync My Playlists…"],@"Library management commands put Add Video first");
    [sheet dismissWithClickedButtonIndex:[sheet cancelButtonIndex] animated:NO];
    for(NSUInteger wait=0;wait<10 && [root valueForKey:@"playlistActions_"];++wait) pump();
    pump(); pump();
    require([root valueForKey:@"playlistActions_"]==nil && [root valueForKey:@"alert_"]==nil && [navigation_ topViewController]==root,@"Cancelling sheet leaves home unchanged");
    [root showPlaylistActions:nil]; pump();
    sheet=[root valueForKey:@"playlistActions_"];
    [sheet dismissWithClickedButtonIndex:0 animated:NO];
    for(NSUInteger wait=0;wait<10 && [root valueForKey:@"playlistActions_"];++wait) pump();
    pump(); pump();
    require([root valueForKey:@"playlistActions_"]==nil && [[[root valueForKey:@"alert_"] title] isEqualToString:@"Add Video"],@"First action opens Add Video after sheet dismisses");
    confirm(root,NO);
    [root showPlaylistActions:nil]; pump(); sheet=[root valueForKey:@"playlistActions_"];
    [sheet dismissWithClickedButtonIndex:1 animated:NO];
    for(NSUInteger wait=0;wait<10 && [root valueForKey:@"playlistActions_"];++wait) pump();
    pump(); pump();
    require([[[root valueForKey:@"alert_"] title] isEqualToString:@"Add Playlist"],@"Second action opens Add Playlist after sheet dismisses");
    confirm(root,NO);
    require([sections(root) count]==4,@"Four library groups");
    require([[[sections(root) objectAtIndex:1] objectForKey:@"rows"] count]==1,[NSString stringWithFormat:@"Added playlist group: %@",sections(root)]);
    require([[[sections(root) objectAtIndex:2] objectForKey:@"rows"] count]==1,@"Account playlist group");
    screenshot(window_,[documents_ stringByAppendingPathComponent:@"library.png"]);
    NSDictionary *playlist=[[[[[sections(root) objectAtIndex:1] objectForKey:@"rows"] objectAtIndex:0] objectForKey:@"playlist"] retain];
    RDLPLibrarySections *model=[[[RDLPLibrarySections alloc] initWithLibrary:library_] autorelease];
    NSArray *lazySections=[model sectionsForScreen:RDLPScreenLibrary playlist:nil video:nil collapsed:nil];
    NSArray *lazyRows=[[lazySections objectAtIndex:1] objectForKey:@"rows"];
    require([lazyRows count]>0 && [(RDLPLibraryRows *)lazyRows cachedObjectAtIndex:0]==nil,@"Section counts do not format playlist rows");
    require([[lazyRows objectAtIndex:0] objectForKey:@"playlist"]!=nil && [(RDLPLibraryRows *)lazyRows cachedObjectAtIndex:0]!=nil,@"Playlist formatting happens on row access");
    RDLPDownloadPolicy *policy=[[[RDLPDownloadPolicy alloc] initWithLibrary:library_] autorelease];
    RDLPDownloadsViewController *nativeList=[self show:RDLPScreenDownloads playlist:nil video:nil];
    nativeDelete(nativeList,videoIndex(nativeList,@"AAAAAAAAAAA",@"18"));
    require(![[NSFileManager defaultManager] fileExistsAtPath:file] && [nativeList numberOfSectionsInTableView:[nativeList tableView]]==0,@"UIKit confirmation deletes the last download without recursive reload or crash");
    /* Restore media for the remaining playback and state regressions. */
    require([[NSData dataWithContentsOfFile:[[NSBundle mainBundle] pathForResource:@"fixture" ofType:@"mp4"]] writeToFile:file atomically:YES],@"Restore native-delete fixture");
    require(rdapp_store_open([[support stringByAppendingPathComponent:@"retrodlp.sqlite"] fileSystemRepresentation],&store),@"Open native-delete fixture");
    require(rdapp_store_finish(store,1,"complete","18",""),@"Restore native-delete job"); rdapp_store_close(store);
    root=[self show:RDLPScreenLibrary playlist:nil video:nil];
    require(![root enabled:@"removePlaylist"],@"No untargeted playlist removal command at root");
    [root discover:nil]; confirm(root,NO); require(![library_ isDiscoveryPending],@"Cancelled discovery does nothing");
    [root syncAll:nil]; confirm(root,NO); require(![library_ isSyncPendingForInput:@"PLfixture"],@"Cancelled Sync All does nothing");
    [root add:nil]; confirm(root,NO); require(![library_ isSyncPendingForInput:@""],@"Cancelled Add does nothing");
    [library_ setTestStatus:@""];
    [root performRow:findRow(root,@"playlist")]; pump(); pump();
    require([[navigation_ topViewController] isKindOfClass:[RDLPPlaylistViewController class]] && [navigation_ isToolbarHidden],@"Playlist navigation opens the plain detail controller and hides home toolbar");
    [navigation_ popViewControllerAnimated:NO]; pump();
    require(![navigation_ isToolbarHidden],@"Back restores the home toolbar");
    RDLPPlaylistViewController *list=[self show:RDLPScreenPlaylist playlist:playlist video:nil];
    require([list isKindOfClass:[UITableViewController class]] && [list view]==[list tableView] && [[list tableView] style]==UITableViewStylePlain,@"Playlist detail is a native plain table without a separate status area");
    require([[list toolbarItems] count]==5 && [navigation_ isToolbarHidden] && [[list tableView] tableFooterView]==nil,@"Playlist has the parent toolbar, hidden when idle, without a table status footer");
    require([[[list navigationItem] rightBarButtonItem] image]!=nil && [[[[list navigationItem] rightBarButtonItem] accessibilityLabel] isEqualToString:@"Sync Selected Playlist"] && [[[list navigationItem] rightBarButtonItem] action]==@selector(sync:),@"Playlist navigation has accessible Sync icon");
    RDLPStatusBarView *playlistBar=[list valueForKey:@"statusBar_"];
    UIBarButtonItem *playlistQueueButton=[[list toolbarItems] objectAtIndex:0];
    require([[[list toolbarItems] objectAtIndex:2] customView]==playlistBar && [playlistQueueButton action]==@selector(queue:),@"Parent layout has centered status and leading Queue");
    [library_ setTestBusy:YES];
    [library_ setTestProgress:[NSDictionary dictionaryWithObjectsAndKeys:@YES,@"active",@2,@"processed",@5,@"total",@0,@"failed",@0,@"cancelled",nil]];
    [library_ setTestStatus:@"Downloading video"]; pump(); pump();
    UIProgressView *playlistProgress=[playlistBar valueForKey:@"progress_"];
    require(![navigation_ isToolbarHidden] && [navigation_ lastToolbarChangeAnimated] && ![playlistProgress isHidden] && [playlistProgress progress]>0.39f && [playlistProgress progress]<0.41f,@"Active status animates in the parent progress toolbar");
    screenshot(window_,[documents_ stringByAppendingPathComponent:@"playlist-toolbar.png"]);
    [library_ setTestStatus:@""]; pump(); pump();
    require([navigation_ isToolbarHidden] && [navigation_ lastToolbarChangeAnimated],@"Empty status animates toolbar out even when progress is still active");
    [library_ setTestStatus:@"Downloading again"]; pump(); pump();
    [library_ setTestStatus:@""]; pump(); pump();
    require([navigation_ isToolbarHidden] && [navigation_ lastToolbarChangeAnimated],@"Empty status animates toolbar out");
    [library_ setTestStatus:@"Downloading video"]; pump(); pump();
    [list queue:nil]; pump(); pump();
    UINavigationController *playlistQueue=(UINavigationController *)[navigation_ presentedViewController];
    require([playlistQueue isKindOfClass:[UINavigationController class]] && [[[playlistQueue topViewController] title] isEqualToString:@"Download Queue"] && [navigation_ topViewController]==list,@"Playlist Queue button presents the same queue modal as parent");
    [(RDLPQueueViewController *)[playlistQueue topViewController] dismissQueue:nil]; pump(); pump();
    require([navigation_ presentedViewController]==nil && ![navigation_ isToolbarHidden],@"Queue dismissal restores active playlist toolbar");
    [library_ setTestBusy:NO]; [library_ setTestProgress:nil]; [library_ setTestStatus:@"Finished playlist work"];
    NSDate *toolbarExpiry=[NSDate dateWithTimeIntervalSinceNow:10.3];
    while([toolbarExpiry timeIntervalSinceNow]>0) { [list refresh:nil]; pump(); }
    pump();
    require([navigation_ isToolbarHidden] && [navigation_ lastToolbarChangeAnimated],@"Expired empty status animates the whole playlist toolbar out");
    [library_ setTestStatus:@""];
    [navigation_ setViewControllers:[NSArray arrayWithObject:root] animated:NO]; pump();
    [library_ setTestStatus:@""];
    require(![navigation_ isToolbarHidden],@"Offscreen playlist refresh cannot hide parent toolbar");
    [navigation_ setViewControllers:[NSArray arrayWithObject:list] animated:NO]; pump();
    UITableViewCell *videoCell=[list tableView:[list tableView] cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
    require([[videoCell accessoryView] isKindOfClass:[UIImageView class]] && [(UIImageView *)[videoCell accessoryView] image]!=nil && [[videoCell imageView] image]==nil && [videoCell accessoryType]==UITableViewCellAccessoryNone,@"Video status occupies the accessory with no disclosure chevron or leading image");
    require([[videoCell accessibilityLabel] rangeOfString:@"Downloaded"].location!=NSNotFound,@"Accessory status is accessible");
    require([[[videoCell detailTextLabel] text] hasPrefix:@"12:34·"] && [[[videoCell detailTextLabel] text] hasSuffix:@"·Low·Example Channel"],@"Playlist subtitle orders duration, file size, quality, and channel");
    require([[videoCell accessibilityLabel] rangeOfString:@"12 minutes, 34 seconds"].location!=NSNotFound,@"Playlist duration is spoken as time");
    screenshot(window_,[documents_ stringByAppendingPathComponent:@"playlist.png"]);
    NSArray *videos=[[[[sections(list) objectAtIndex:0] objectForKey:@"rows"] copy] autorelease];
    require([videos count]==4,@"Playlist retains one row per entry regardless of quality count");
    require([[[videos objectAtIndex:0] objectForKey:@"status"] isEqualToString:@"Downloaded"] &&
      [[[[videos objectAtIndex:0] objectForKey:@"job"] objectForKey:@"format"] isEqualToString:@"18"],@"Playable quality represents video despite missing preferred quality");
    require([[[videoCell detailTextLabel] text] rangeOfString:@"Low"].location!=NSNotFound,@"Downloaded playlist subtitle shows its playable job quality");
    for(NSDictionary *row in videos)
      require([[row objectForKey:@"status"] isEqualToString:@"Downloaded"] || [[row objectForKey:@"detail"] rangeOfString:@"("].location==NSNotFound,@"Playlist omits quality when no playable download is available");
    NSIndexPath *pendingIndex=videoIndex(list,@"BBBBBBBBBBB",@"18");
    UITableViewCell *pendingCell=[list tableView:[list tableView] cellForRowAtIndexPath:pendingIndex];
    require([[[pendingCell detailTextLabel] text] isEqualToString:@"0:00"],@"Zero duration is visible without claiming a playable quality");
    require([(UIImageView *)[pendingCell accessoryView] image]==[RDLPUIKit statusIcon:@"Queued"],@"Queued quality represents video ahead of failed quality");
    UITableViewCell *originalCell=[list tableView:[list tableView] cellForRowAtIndexPath:[NSIndexPath indexPathForRow:2 inSection:0]], *repeatedCell=[list tableView:[list tableView] cellForRowAtIndexPath:[NSIndexPath indexPathForRow:3 inSection:0]];
    require([(UIImageView *)[originalCell accessoryView] image]==[(UIImageView *)[repeatedCell accessoryView] image],@"Repeated playlist entries share representative status");
    require([[[originalCell detailTextLabel] text] isEqualToString:@"Original Channel"] && ![[[repeatedCell detailTextLabel] text] length],@"Duplicate entries retain independent optional metadata");
    [library_ setTestStatus:nil];
    NSDictionary *video=[[[videos objectAtIndex:0] objectForKey:@"video"] retain];
    require([model canRemovePlaylist:playlist],@"Pending and completed jobs allow playlist removal");
    NSArray *plan=[model missingPlanForPlaylist:[playlist objectForKey:@"id"] format:@"136+140"];
    require([plan count]==2,@"Bulk deduplicates membership and skips failed quality");
    /* Keep the shared bulk-command regression independent of playlist UI. */
    RDLPLibraryViewController *bulkActions=[[[RDLPLibraryViewController alloc] initWithLibrary:library_ mode:RDLPScreenVideo playlist:playlist video:video] autorelease];
    [RDLPLibrary savePreferredFormat:@"136+140"]; [bulkActions downloadAll:nil];
    NSDictionary *captured=[[bulkActions valueForKey:@"request_"] retain]; confirm(bulkActions,NO);
    require([[library_ jobsForPlaylist:nil completedOnly:NO] count]==4,@"Cancelled bulk creates no jobs");
    /* Change eligibility and preference after capturing the plan. */
    [library_ enqueuePlaylist:[playlist objectForKey:@"id"] video:@"CCCCCCCCCCC" format:@"136+140"];
    NSDictionary *becamePending=[model jobForPlaylist:[playlist objectForKey:@"id"] video:@"CCCCCCCCCCC" format:@"136+140"];
    [library_ cancelJob:[becamePending objectForKey:@"id"]]; [RDLPLibrary savePreferredFormat:@"18"];
    [bulkActions performConfirmed:captured]; [captured release]; pump();
    require([RDLPDownloadPolicy job:[model jobForPlaylist:[playlist objectForKey:@"id"] video:@"CCCCCCCCCCC" format:@"136+140"] hasState:@"cancelled"],@"Bulk revalidation does not retry a now-stopped job");
    require([model jobForPlaylist:[playlist objectForKey:@"id"] video:@"AAAAAAAAAAA" format:@"136+140"]!=nil,@"Bulk preserves captured format");
    if([navigation_ presentedViewController]) { [navigation_ dismissViewControllerAnimated:NO completion:nil]; pump(); pump(); }
    RDLPSettingsViewController *settings=[[[RDLPSettingsViewController alloc] initWithLibrary:library_] autorelease];
    [navigation_ setViewControllers:[NSArray arrayWithObject:settings] animated:NO]; [settings view]; [settings refresh:nil]; pump();
    require([[settings tableView] style]==UITableViewStyleGrouped,@"Settings stays grouped");
    require(![settings respondsToSelector:@selector(tableView:titleForFooterInSection:)] || ([settings tableView:[settings tableView] titleForFooterInSection:0]==nil && [settings tableView:[settings tableView] titleForFooterInSection:1]==nil),@"Settings has no explanatory footers");
    NSDictionary *importRow=findRow(settings,@"import");
    require([[importRow objectForKey:@"title"] isEqualToString:@"Import Cookies…"] && ![[importRow objectForKey:@"detail"] length],@"Simple import label without subtitle");
    require([settings enabled:@"import"],@"Import enabled before cookies imported");
    for(NSInteger row=0;row<3;++row) {
      UITableViewCell *cookieCell=[settings tableView:[settings tableView] cellForRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:1]];
      require([cookieCell accessoryType]==UITableViewCellAccessoryNone && [cookieCell accessoryView]==nil,@"Cookie actions have no disclosure accessory");
    }
    NSUInteger count=[[library_ jobsForPlaylist:nil completedOnly:NO] count];
    [settings performRow:[[[sections(settings) objectAtIndex:0] objectForKey:@"rows"] objectAtIndex:2]];
    require([[RDLPLibrary preferredFormat] isEqualToString:@"137+140/136+140/135+140/134+140/133+140/18"] && [[library_ jobsForPlaylist:nil completedOnly:NO] count]==count,@"Quality choice only saves preference");
    [settings performRow:findRow(settings,@"custom")]; confirm(settings,NO);
    require([[RDLPLibrary preferredFormat] isEqualToString:@"137+140/136+140/135+140/134+140/133+140/18"],@"Custom cancellation preserves quality");
    [settings performRow:findRow(settings,@"custom")]; [[[settings valueForKey:@"alert_"] textFieldAtIndex:0] setText:@"18"]; confirm(settings,YES);
    require([[RDLPLibrary preferredFormat] isEqualToString:@"18"] && [[library_ jobsForPlaylist:nil completedOnly:NO] count]==count,@"Custom Save does not enqueue");
    NSString *cookie=[documents_ stringByAppendingPathComponent:@"test-cookies.txt"];
    [@"# Netscape HTTP Cookie File\n.example.invalid\tTRUE\t/\tFALSE\t0\tfixture\tone\n" writeToFile:cookie atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    require([library_ importCookies:cookie],@"Import synthetic cookies");
    require(![settings enabled:@"import"],@"Imported cookies disable import even when idle");
    [settings performRow:findRow(settings,@"import")]; require([settings valueForKey:@"alert_"]==nil,@"Disabled import cannot open replacement dialog");
    require([settings requestCookieImport:cookie discover:NO],@"Replacement request accepted"); confirm(settings,NO);
    [library_ setTestBusy:YES]; [settings refresh:nil]; pump();
    require(![settings enabled:@"import"] && ![settings enabled:@"clearCookies"],@"Cookie changes and discovery disabled while busy");
    [library_ setTestBusy:NO]; [settings refresh:nil]; pump();
    [settings performRow:findRow(settings,@"clearCookies")]; confirm(settings,NO); require([[library_ cookieStatus] isEqualToString:@"Imported"],@"Cancelled cookie removal retains working copy");
    [settings performRow:findRow(settings,@"clearCookies")]; confirm(settings,YES); require([[library_ cookieStatus] isEqualToString:@"Not Imported"] && [[NSFileManager defaultManager] fileExistsAtPath:cookie],@"Cookie removal retains original");
    require([settings enabled:@"import"],@"Removing cookies enables import again");
    RDLPLibraryViewController *detail=[self show:RDLPScreenVideo playlist:playlist video:video];
    require(findRow(detail,@"play")!=nil && findRow(detail,@"delete")!=nil,@"Completed video offers Play and confirmed Delete");
    [library_ savePlaybackSeconds:1 forVideo:[video objectForKey:@"video_id"]];
    [detail performRow:findRow(detail,@"play")]; pump();
    UIViewController *playerController=[detail presentedViewController];
    require([playerController isKindOfClass:[RDLPDownloadedPlayerViewController class]],@"Video details always present RDLPDownloadedPlayerViewController");
    /* Dismissal during the native presentation animation can be ignored. */
    for(NSUInteger wait=0;wait<10 && [playerController isBeingPresented];++wait) pump();
    require(![playerController isBeingPresented],@"Native player presentation finishes before transport and dismissal");
    RDLPDownloadedPlayerViewController *downloaded=(id)playerController;
    playbackWait(downloaded); [[downloaded player] pause];
    require([[[downloaded queue] playlist] count]==1 && CMTimeGetSeconds([[downloaded player] currentTime])<2,@"Details starts short content at the beginning in a one-item queue");
    screenshot(window_,[documents_ stringByAppendingPathComponent:@"player.png"]);
    [detail dismissViewControllerAnimated:YES completion:nil];
    for(NSUInteger wait=0;wait<10 && ([detail presentedViewController] || [navigation_ presentedViewController]);++wait) pump();
    require(![detail presentedViewController] && ![navigation_ presentedViewController],@"Native player dismissal returns to library");
    [detail performRow:findRow(detail,@"delete")]; confirm(detail,NO); require([[NSFileManager defaultManager] fileExistsAtPath:file],@"Cancelled delete retains file");
    RDLPQueueViewController *queue=[self show:RDLPScreenQueue playlist:nil video:nil];
    require([queue isKindOfClass:[UITableViewController class]] && [queue view]==[queue tableView] && [[queue tableView] style]==UITableViewStylePlain,@"Queue is a native plain table controller");
    require([sections(queue) count]==1 && [[queue tableView] tableFooterView]==nil,@"Flat Queue has no groups or empty footer");
    require([[queue toolbarItems] count]==5 && [[[queue toolbarItems] objectAtIndex:2] customView]==[queue valueForKey:@"statusBar_"],@"Queue has centered status without a Queue button");
    NSArray *queueRows=[[sections(queue) objectAtIndex:0] objectForKey:@"rows"];
    long long previousID=0; NSUInteger position=0,failedIndex=NSNotFound;
    for(NSDictionary *row in queueRows) {
      NSDictionary *job=[row objectForKey:@"job"]; ++position;
      if([[job objectForKey:@"id"] isEqualToString:@"2"]) failedIndex=position-1;
      require(position==1 || [[job objectForKey:@"id"] longLongValue]<previousID,@"Queue shows newest items first");
      previousID=[[job objectForKey:@"id"] longLongValue];
      require([[row objectForKey:@"title"] isEqualToString:[job objectForKey:@"title"]],@"Queue shows video titles without ID prefixes");
      NSTimeInterval enqueued=[[job objectForKey:@"enqueueDate"] doubleValue];
      NSString *expectedDetail=[NSString stringWithFormat:@"%@·%@",[job objectForKey:@"playlist_title"],[RDLPLibrary qualityLabelForFormat:[job objectForKey:@"format"]]];
      if(enqueued>0) {
        NSString *date=[NSDateFormatter localizedStringFromDate:[NSDate dateWithTimeIntervalSince1970:enqueued] dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterNoStyle];
        expectedDetail=[NSString stringWithFormat:@"%@·%@",date,expectedDetail];
      }
      require([[row objectForKey:@"detail"] isEqualToString:expectedDetail],@"Queue subtitle orders known enqueue date, playlist, and quality, omitting unknown dates");
      require([row objectForKey:@"depth"]==nil && [[row objectForKey:@"action"] isEqualToString:@"job"],@"Every queue row is a download, with no outline nodes");
    }
    [queue showJobInQueue:[model currentJob:@"2"]]; sections(queue); pump(); NSIndexPath *selected=[[queue tableView] indexPathForSelectedRow];
    require(failedIndex!=NSNotFound && [selected row]==(NSInteger)failedIndex && [selected section]==0,@"Reveal selects the exact quality in newest-first order");
    UITableViewCell *cell=[[queue tableView] cellForRowAtIndexPath:selected];
    UITableViewCell *defaultCell=[[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil] autorelease];
    require([[cell accessoryView] isKindOfClass:[UIImageView class]] && [[cell imageView] image]==nil && [cell indentationLevel]==0 && [[[cell textLabel] font] pointSize]==[[[defaultCell textLabel] font] pointSize] && [[[cell detailTextLabel] font] pointSize]==[[[defaultCell detailTextLabel] font] pointSize],@"Queue shares native subtitle cell styling and trailing status icon");
    require([[cell detailTextLabel] numberOfLines]==1 && [[cell detailTextLabel] lineBreakMode]==5,@"Queue subtitle truncates in the middle on one line");
    NSArray *statuses=[NSArray arrayWithObjects:@"Queued",@"Downloading",@"Downloaded",@"Failed",@"Stopped",@"Interrupted",@"File Missing",nil];
    for(NSString *status in statuses) {
      NSString *playlistStatus=[status isEqualToString:@"Stopped"]?@"Cancelled":status;
      require([UIImagePNGRepresentation([queue statusIcon:status]) isEqualToData:UIImagePNGRepresentation([RDLPUIKit statusIcon:playlistStatus])],@"Queue status icons match Playlist");
    }
    [queue tableView:[queue tableView] didSelectRowAtIndexPath:selected];
    UIAlertView *jobMenu=[queue valueForKey:@"alert_"];
    require([[jobMenu message] rangeOfString:@"Synthetic failure"].location!=NSNotFound,@"Queue job dialog includes full error");
    for(NSInteger i=0;i<[jobMenu numberOfButtons];++i) require(![[jobMenu buttonTitleAtIndex:i] isEqualToString:@"Show in Queue"],@"Queue actions omit redundant navigation");
    choose(queue,@"Retry");
    require([RDLPDownloadPolicy job:[model currentJob:@"2"] hasState:@"queued"] && [[[model currentJob:@"2"] objectForKey:@"format"] isEqualToString:@"136+140"],@"Retry uses selected quality, ignoring preference");
    [queue tableView:[queue tableView] didSelectRowAtIndexPath:selected]; choose(queue,@"Stop…"); confirm(queue,NO);
    require([RDLPDownloadPolicy job:[model currentJob:@"2"] hasState:@"queued"],@"Cancelled row stop does nothing");
    [queue tableView:[queue tableView] didSelectRowAtIndexPath:selected]; choose(queue,@"Stop…"); confirm(queue,YES);
    require([RDLPDownloadPolicy job:[model currentJob:@"2"] hasState:@"cancelled"] && [RDLPDownloadPolicy job:[model currentJob:@"3"] hasState:@"queued"] && ![library_ isPaused],@"Stopping one quality preserves other pending work");
    require([[[queue tableView] indexPathForSelectedRow] isEqual:selected] && [[[[[sections(queue) objectAtIndex:0] objectForKey:@"rows"] objectAtIndex:failedIndex] objectForKey:@"status"] isEqualToString:@"Stopped"],@"Status changes preserve row position and stable selection");
    /* Deleting a job preserves the other jobs' identities and titles. */
    nativeDelete(queue,selected); [queue refresh:nil]; pump();
    queueRows=[[sections(queue) objectAtIndex:0] objectForKey:@"rows"];
    require([queueRows count]+1==position,@"Deleting a job removes exactly one queue row");
    for(NSDictionary *row in queueRows) {
      NSString *jobID=[[row objectForKey:@"job"] objectForKey:@"id"];
      require(![jobID isEqualToString:@"2"] && [[row objectForKey:@"title"] isEqualToString:[[row objectForKey:@"job"] objectForKey:@"title"]],@"Deleted jobs are hidden and remaining titles have no ID prefixes");
    }
    BOOL hasMissing=NO; for(NSDictionary *row in queueRows) if([[row objectForKey:@"status"] isEqualToString:@"File Missing"]) hasMissing=YES;
    require(hasMissing,@"Missing files remain visible for retry");
    require(rdapp_store_open([[support stringByAppendingPathComponent:@"retrodlp.sqlite"] fileSystemRepresentation],&store),@"Restore queue fixture");
    require(rdapp_store_finish(store,2,"cancelled","",""),@"Restore stopped quality"); rdapp_store_close(store); [queue refresh:nil]; pump();
    require([policy canDownloadAgain:[model currentJob:@"4"]],@"Missing completed file is retryable");
    RDLPAppDelegate *lifecycle=[[[RDLPAppDelegate alloc] init] autorelease]; [lifecycle setValue:library_ forKey:@"library_"];
    [library_ startDownloads];
    [lifecycle applicationDidEnterBackground:[UIApplication sharedApplication]]; require(![library_ isPaused],@"Background keeps the queue eligible while time remains");
    [lifecycle applicationWillEnterForeground:[UIApplication sharedApplication]]; require(![library_ isPaused] && [RDLPDownloadPolicy job:[model currentJob:@"2"] hasState:@"cancelled"],@"Foreground resumes pending work without retrying stopped qualities");
    [lifecycle setValue:nil forKey:@"library_"];
    [queue refresh:nil]; pump(); screenshot(window_,[documents_ stringByAppendingPathComponent:@"queue.png"]);
    [[queue tableView] setContentOffset:CGPointZero animated:NO];
    CGPoint browsingOffset=[[queue tableView] contentOffset]; [queue refresh:nil]; pump();
    require(CGPointEqualToPoint(browsingOffset,[[queue tableView] contentOffset]),[NSString stringWithFormat:@"Progress refresh must not scroll back to the selected quality (%.2f -> %.2f)",browsingOffset.y,[[queue tableView] contentOffset].y]);
    RDLPStatusBarView *queueBar=[queue valueForKey:@"statusBar_"];
    UIProgressView *progress=[queueBar valueForKey:@"progress_"];
    require([progress isHidden],@"Historical jobs do not activate progress");
    [library_ setTestStatus:@""]; require([navigation_ isToolbarHidden],@"Idle queue has no toolbar");
    [library_ setTestProgress:[NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithBool:YES],@"active",[NSNumber numberWithInt:3],@"processed",[NSNumber numberWithInt:5],@"total",[NSNumber numberWithInt:1],@"failed",[NSNumber numberWithInt:1],@"cancelled",nil]];
    [queue refresh:nil]; pump();
    require([navigation_ isToolbarHidden] && [progress isHidden],@"No message means no status toolbar even if work remains active");
    [library_ setTestStatus:@"Downloading fixture"]; pump();
    CGRect tableFrame=[[queue tableView] frame]; [queue refresh:nil]; pump();
    require(CGRectEqualToRect(tableFrame,[[queue tableView] frame]),@"Progress refresh keeps the native table frame stable");
    screenshot(window_,[documents_ stringByAppendingPathComponent:@"progress.png"]);
    [library_ setTestProgress:nil]; [library_ setTestStatus:@"Queue finished"]; [queue refresh:nil]; pump();
    require([progress isHidden] && ![navigation_ isToolbarHidden],@"Drained run leaves timed completion message");
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:10.2]];
    require([navigation_ isToolbarHidden] && [navigation_ lastToolbarChangeAnimated],@"Queue completion toolbar disappears with animation after ten seconds");
    [library_ setTestStatus:nil];
    RDLPStatusBarView *timedBar=[[[RDLPStatusBarView alloc] initWithFrame:CGRectZero] autorelease];
    UILabel *timedLabel=[timedBar valueForKey:@"label_"];
    [timedBar setStatus:@"Downloading" progress:nil busy:YES];
    [timedBar setStatus:@"" progress:nil busy:NO];
    require(![[timedLabel text] length],@"Renderer clears immediately when shared status expires");
    [timedBar setStatus:[library_ status] progress:[library_ activityProgress] busy:NO];
    require(![[timedLabel text] length],@"New view cannot resurrect expired shared status");
    /* Exercise playlist taps after the shared queue fixtures have been tested. */
    require(rdapp_store_open([[support stringByAppendingPathComponent:@"retrodlp.sqlite"] fileSystemRepresentation],&store),@"Open playlist interaction fixture");
    rdapp_entry tapEntries[]={{.video_id="AAAAAAAAAAA",.title="A playable video",.position=0},{.video_id="BBBBBBBBBBB",.title="Failed and queued video",.position=1},{.video_id="CCCCCCCCCCC",.title="Missing video",.position=2},{.video_id="CCCCCCCCCCC",.title="Repeated video",.position=3},{.video_id="DDDDDDDDDDD",.title="New video",.position=4}};
    require(rdapp_store_snapshot(store,"PLfixture","Updated Playlist",tapEntries,5,&pid),@"Add undownloaded video fixture");
    require(rdapp_store_finish(store,2,"failed","","Synthetic playlist failure"),@"Restore failed quality after queue stop tests"); rdapp_store_close(store);
    [library_ setTestStatus:@""];
    list=[self show:RDLPScreenPlaylist playlist:playlist video:nil];
    require([[list title] isEqualToString:@"Updated Playlist"],@"Playlist title refreshes from library");
    NSIndexPath *playIndex=videoIndex(list,@"AAAAAAAAAAA",@"18"), *queuedIndex=videoIndex(list,@"BBBBBBBBBBB",@"18"), *newIndex=videoIndex(list,@"DDDDDDDDDDD",nil);
    [RDLPLibrary savePreferredFormat:@"137+140"];
    [library_ savePlaybackSeconds:1 forVideo:@"AAAAAAAAAAA"];
    [list tableView:[list tableView] didSelectRowAtIndexPath:playIndex]; pump(); pump();
    RDLPDownloadedPlayerViewController *playlistPlayer=(id)[list presentedViewController];
    require([playlistPlayer isKindOfClass:[RDLPDownloadedPlayerViewController class]],@"Playlist tap presents RDLPDownloadedPlayerViewController even with another preferred quality");
    require([[[[playlistPlayer queue] playlist] objectAtIndex:0] isEqual:[NSURL fileURLWithPath:file]],@"Playlist plays only the tapped local file");
    playbackWait(playlistPlayer); [[playlistPlayer player] pause];
    require([[[playlistPlayer queue] playlist] count]==1 && CMTimeGetSeconds([[playlistPlayer player] currentTime])<2,@"Playlist tap starts short content at the beginning");
    playbackSeek([playlistPlayer player],0.75);
    [[NSNotificationCenter defaultCenter] postNotificationName:UIApplicationWillResignActiveNotification object:[UIApplication sharedApplication]];
    require([library_ playbackSecondsForVideo:@"AAAAAAAAAAA"]==0,@"Backgrounding discards the short-content bookmark");
    playbackSeek([playlistPlayer player],0.5);
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.7]];
    require([library_ playbackSecondsForVideo:@"AAAAAAAAAAA"]==0,@"Paused short-content seeks keep the bookmark cleared while inactive");
    playbackSeek([playlistPlayer player],1.5);
    [list dismissViewControllerAnimated:YES completion:nil];
    for(NSUInteger wait=0;wait<10 && ([list presentedViewController] || [navigation_ presentedViewController]);++wait) pump();
    require(![list presentedViewController] && [navigation_ isToolbarHidden],@"Movie dismissal returns to playlist without a toolbar");
    require([library_ playbackSecondsForVideo:@"AAAAAAAAAAA"]==0,@"Dismissing inactive short content keeps its bookmark cleared");
    [[NSNotificationCenter defaultCenter] postNotificationName:UIApplicationDidBecomeActiveNotification object:[UIApplication sharedApplication]];
    [library_ savePlaybackSeconds:0.75 forVideo:@"AAAAAAAAAAA"];
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.7]];
    require([library_ playbackSecondsForVideo:@"AAAAAAAAAAA"]==0.75,@"Dismissed player cannot overwrite a newer position");
    [library_ setTestStatus:nil];
    NSUInteger beforeTap=[[library_ jobsForPlaylist:nil completedOnly:NO] count];
    require(![list tableView:[list tableView] canEditRowAtIndexPath:queuedIndex] && ![list tableView:[list tableView] canEditRowAtIndexPath:newIndex],@"Queued and undownloaded playlist rows cannot be swiped to delete");
    [list tableView:[list tableView] didSelectRowAtIndexPath:queuedIndex];
    require([[library_ jobsForPlaylist:nil completedOnly:NO] count]==beforeTap && [list valueForKey:@"alert_"]==nil && ![navigation_ presentedViewController],@"Queued row does not enqueue or navigate");
    [library_ cancelJob:@"3"]; [list refresh:nil]; pump();
    [list tableView:[list tableView] didSelectRowAtIndexPath:videoIndex(list,@"BBBBBBBBBBB",@"136+140")]; confirm(list,YES);
    require([RDLPDownloadPolicy job:[model currentJob:@"2"] hasState:@"queued"] && [RDLPDownloadPolicy job:[model currentJob:@"3"] hasState:@"cancelled"],@"Retry targets the representative failed quality without changing its sibling");
    [library_ retryJob:@"3"];
    require([policy playable:[model currentJob:@"1"]] && videoIndex(list,@"AAAAAAAAAAA",@"18")!=nil,@"Playable quality continues to represent video with missing sibling");
    NSIndexPath *duplicateIndex=videoIndex(list,@"CCCCCCCCCCC",@"136+140");
    [list tableView:[list tableView] didSelectRowAtIndexPath:duplicateIndex]; confirm(list,YES);
    NSArray *duplicateRows=[[sections(list) objectAtIndex:0] objectForKey:@"rows"];
    NSDictionary *original=[duplicateRows objectAtIndex:(NSUInteger)[duplicateIndex row]], *duplicate=[duplicateRows objectAtIndex:(NSUInteger)[duplicateIndex row]+1];
    require([[original objectForKey:@"status"] isEqualToString:@"Queued"] && [[original objectForKey:@"status"] isEqualToString:[duplicate objectForKey:@"status"]] && [[[original objectForKey:@"job"] objectForKey:@"id"] isEqualToString:[[duplicate objectForKey:@"job"] objectForKey:@"id"]],@"Retry refreshes both occurrences of a repeated video to the same job and status");
    [list tableView:[list tableView] didSelectRowAtIndexPath:newIndex];
    NSDictionary *newJob=[model jobForPlaylist:[playlist objectForKey:@"id"] video:@"DDDDDDDDDDD" format:@"137+140"];
    require([RDLPDownloadPolicy job:newJob hasState:@"queued"] && [navigation_ topViewController]==list && ![navigation_ presentedViewController],@"Undownloaded row queues preferred quality and stays on playlist");
    [list tableView:[list tableView] didSelectRowAtIndexPath:newIndex];
    require([[library_ jobsForPlaylist:nil completedOnly:NO] count]==beforeTap+1,@"Repeated tap does not duplicate download");
    require([UIImagePNGRepresentation([RDLPUIKit statusIcon:@"Downloading"]) isEqualToData:UIImagePNGRepresentation([RDLPUIKit statusIcon:@"Queued"])],@"Downloading and queued use the same hourglass");
    require(rdapp_store_open([[support stringByAppendingPathComponent:@"retrodlp.sqlite"] fileSystemRepresentation],&store),@"Open failure fixture");
    require(rdapp_store_finish(store,[[newJob objectForKey:@"id"] longLongValue],"failed","","Synthetic playlist failure"),@"Fail tapped download"); rdapp_store_close(store);
    [list refresh:nil]; pump(); [list tableView:[list tableView] didSelectRowAtIndexPath:newIndex];
    require([[[list valueForKey:@"alert_"] message] rangeOfString:@"Synthetic playlist failure"].location!=NSNotFound,@"Retry alert explains failure");
    confirm(list,NO);
    require([RDLPDownloadPolicy job:[model currentJob:[newJob objectForKey:@"id"]] hasState:@"failed"],@"Cancelled retry leaves failure unchanged");
    [list tableView:[list tableView] didSelectRowAtIndexPath:newIndex];
    [RDLPLibrary savePreferredFormat:@"18"]; confirm(list,YES);
    require([RDLPDownloadPolicy job:[model currentJob:[newJob objectForKey:@"id"]] hasState:@"queued"] && [model jobForPlaylist:[playlist objectForKey:@"id"] video:@"DDDDDDDDDDD" format:@"18"]==nil,@"Confirmed retry preserves failed quality despite preference change");
    [library_ cancelJob:[newJob objectForKey:@"id"]];
    [list tableView:[list tableView] didSelectRowAtIndexPath:newIndex];
    [library_ retryJob:[newJob objectForKey:@"id"]]; confirm(list,YES);
    require([RDLPDownloadPolicy job:[model currentJob:[newJob objectForKey:@"id"]] hasState:@"queued"],@"Retry confirmation revalidates a job already queued elsewhere");
    [library_ cancelJob:[newJob objectForKey:@"id"]]; [library_ removeDownload:[model currentJob:[newJob objectForKey:@"id"]]];
    [RDLPLibrary savePreferredFormat:@"18"];
    [list tableView:[list tableView] didSelectRowAtIndexPath:newIndex];
    NSDictionary *replacementJob=[model jobForPlaylist:[playlist objectForKey:@"id"] video:@"DDDDDDDDDDD" format:@"18"];
    require([RDLPDownloadPolicy job:[model currentJob:[newJob objectForKey:@"id"]] hasState:@"removed"] && [list valueForKey:@"alert_"]==nil && [RDLPDownloadPolicy job:replacementJob hasState:@"queued"],@"Deleted playlist download uses the current quality and leaves its old job removed");
    [library_ cancelJob:[replacementJob objectForKey:@"id"]]; [library_ removeDownload:[model currentJob:[replacementJob objectForKey:@"id"]]];
    /* All Downloads groups exact completed qualities and uses queue-style subtitles. */
    NSDictionary *highJob=[model currentJob:@"4"];
    NSString *highFile=[library_ fileForJob:highJob];
    require([[NSData dataWithContentsOfFile:file] writeToFile:highFile atomically:YES],@"Publish second local quality");
    require(rdapp_store_open([[support stringByAppendingPathComponent:@"retrodlp.sqlite"] fileSystemRepresentation],&store),@"Open All Downloads fixture");
    require(rdapp_store_finish(store,4,"complete","137+140",""),@"Complete second quality"); rdapp_store_close(store);
    [library_ setTestStatus:@""];
    root=[self show:RDLPScreenLibrary playlist:nil video:nil];
    [root performRow:findRow(root,@"downloads")]; pump(); pump();
    RDLPDownloadsViewController *all=(RDLPDownloadsViewController *)[navigation_ topViewController];
    require([all isKindOfClass:[RDLPDownloadsViewController class]] && [all isKindOfClass:[UITableViewController class]] && [all view]==[all tableView] && [[all tableView] style]==UITableViewStylePlain,@"All Downloads navigation opens a native plain table controller");
    require([[all title] isEqualToString:@"All Downloads"] && [[[all navigationItem] rightBarButtonItem] image]!=nil && [[[all navigationItem] rightBarButtonItem] action]==@selector(addVideo:) && [navigation_ isToolbarHidden] && ![[all tableView] tableFooterView],@"All Downloads has an Add Video plus button, no separate status footer, and hides idle toolbar");
    NSUInteger downloadCount=0;
    for(NSDictionary *downloadSection in sections(all)) downloadCount+=[[downloadSection objectForKey:@"rows"] count];
    require(downloadCount==2,@"All Downloads keeps both completed qualities and excludes pending/failed jobs");
    NSIndexPath *lowIndex=videoIndex(all,@"AAAAAAAAAAA",@"18"), *highIndex=videoIndex(all,@"AAAAAAAAAAA",@"137+140");
    UITableViewCell *lowCell=[all tableView:[all tableView] cellForRowAtIndexPath:lowIndex], *highCell=[all tableView:[all tableView] cellForRowAtIndexPath:highIndex];
    require(sections(list)!=nil,@"Offscreen playlist retains prepared content for return navigation");
    RDLPPlaylistViewController *comparison=[[[RDLPPlaylistViewController alloc] initWithLibrary:library_ playlist:playlist] autorelease];
    [comparison view];
    NSString *representativeFormat=[[[[[sections(comparison) objectAtIndex:0] objectForKey:@"rows"] objectAtIndex:0] objectForKey:@"job"] objectForKey:@"format"];
    UITableViewCell *playlistComparisonCell=[comparison tableView:[comparison tableView] cellForRowAtIndexPath:videoIndex(comparison,@"AAAAAAAAAAA",representativeFormat)];
    UITableViewCell *matchingDownloadCell=[all tableView:[all tableView] cellForRowAtIndexPath:videoIndex(all,@"AAAAAAAAAAA",representativeFormat)];
    require([[[matchingDownloadCell textLabel] text] isEqualToString:[[playlistComparisonCell textLabel] text]] && [[[matchingDownloadCell textLabel] font] isEqual:[[playlistComparisonCell textLabel] font]] && [[[matchingDownloadCell detailTextLabel] font] isEqual:[[playlistComparisonCell detailTextLabel] font]] && [[all tableView] rowHeight]==[[list tableView] rowHeight],@"All Downloads retains playlist title, typography, and row height");
    NSDictionary *downloadJob=[[[sections(all) objectAtIndex:(NSUInteger)[highIndex section]] objectForKey:@"rows"] objectAtIndex:(NSUInteger)[highIndex row]];
    downloadJob=[downloadJob objectForKey:@"job"];
    NSString *expectedSubtitle=[NSString stringWithFormat:@"%@·%@",[downloadJob objectForKey:@"playlist_title"],[RDLPLibrary qualityLabelForFormat:[downloadJob objectForKey:@"format"]]];
    NSTimeInterval downloadedSeconds=[[downloadJob objectForKey:@"latestDownloadDate"] doubleValue];
    if(downloadedSeconds>0) expectedSubtitle=[NSString stringWithFormat:@"%@·%@",[NSDateFormatter localizedStringFromDate:[NSDate dateWithTimeIntervalSince1970:downloadedSeconds] dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterNoStyle],expectedSubtitle];
    require([[[highCell detailTextLabel] text] isEqual:expectedSubtitle],@"Download subtitle uses queue layout and completion date");
    require([[[highCell textLabel] text] isEqualToString:[[lowCell textLabel] text]] && ![[[highCell detailTextLabel] text] isEqualToString:[[lowCell detailTextLabel] text]],@"Separate qualities share title and have distinct quality subtitles");
    require([[highCell accessoryView] isKindOfClass:[UIImageView class]] && [highCell accessoryType]==UITableViewCellAccessoryNone && ![[highCell imageView] image] && [[highCell accessibilityLabel] rangeOfString:@"Downloaded"].location!=NSNotFound,@"All Downloads shares accessible trailing status icon without leading image or chevron");
    screenshot(window_,[documents_ stringByAppendingPathComponent:@"downloads.png"]);
    for(NSString *format in [NSArray arrayWithObjects:@"18",@"137+140",nil]) {
      [all tableView:[all tableView] didSelectRowAtIndexPath:videoIndex(all,@"AAAAAAAAAAA",format)]; pump(); pump();
      RDLPDownloadedPlayerViewController *player=(id)[all presentedViewController];
      require([player isKindOfClass:[RDLPDownloadedPlayerViewController class]] && [[[[player queue] playlist] objectAtIndex:0] isEqual:[NSURL fileURLWithPath:[format isEqualToString:@"18"]?file:highFile]],@"All Downloads plays precisely the tapped quality");
      [[player player] pause]; [all dismissViewControllerAnimated:YES completion:nil];
      for(NSUInteger wait=0;wait<10 && ([all presentedViewController] || [navigation_ presentedViewController]);++wait) pump();
      require(![all presentedViewController] && [navigation_ isToolbarHidden],@"Playback returns to All Downloads with hidden idle toolbar");
    }
    NSUInteger membershipCount=[[library_ entriesForPlaylist:[playlist objectForKey:@"id"]] count];
    require([all tableView:[all tableView] canEditRowAtIndexPath:highIndex] && [all tableView:[all tableView] editingStyleForRowAtIndexPath:highIndex]==UITableViewCellEditingStyleDelete,@"Completed qualities expose native swipe Delete");
    [all tableView:[all tableView] willBeginEditingRowAtIndexPath:highIndex];
    [all tableView:[all tableView] didEndEditingRowAtIndexPath:highIndex];
    require([[NSFileManager defaultManager] fileExistsAtPath:highFile],@"Dismissing swipe without Delete preserves the download");
    [all tableView:[all tableView] willBeginEditingRowAtIndexPath:highIndex];
    [all refresh:nil]; pump();
    [all tableView:[all tableView] commitEditingStyle:UITableViewCellEditingStyleDelete forRowAtIndexPath:highIndex]; pump(); sections(all);
    require(![[NSFileManager defaultManager] fileExistsAtPath:highFile] && [policy playable:[model currentJob:@"1"]] && [RDLPDownloadPolicy job:[model currentJob:@"4"] hasState:@"removed"],@"Swipe Delete removes exactly the selected completed quality and preserves its sibling");
    require([all tableView:[all tableView] numberOfRowsInSection:0]==1 && [[library_ entriesForPlaylist:[playlist objectForKey:@"id"]] count]==membershipCount,@"All Downloads drops deleted row while playlist membership is retained");
    require(videoIndex(comparison,@"AAAAAAAAAAA",@"18")!=nil,@"Playlist switches to its remaining playable quality after deletion");
    /* Restore the second quality for the missing-file and toolbar regressions. */
    require([[NSData dataWithContentsOfFile:file] writeToFile:highFile atomically:YES],@"Restore second local quality");
    require(rdapp_store_open([[support stringByAppendingPathComponent:@"retrodlp.sqlite"] fileSystemRepresentation],&store),@"Reopen completed fixture");
    require(rdapp_store_finish(store,4,"complete","137+140",""),@"Restore completed quality"); rdapp_store_close(store); [all refresh:nil]; pump();
    [library_ setTestBusy:YES]; [library_ setTestStatus:@"Downloading from All Downloads"]; pump(); pump();
    require(![navigation_ isToolbarHidden] && [navigation_ lastToolbarChangeAnimated],@"All Downloads animates active status toolbar in");
    [all queue:nil]; pump(); pump();
    UINavigationController *downloadsQueue=(UINavigationController *)[navigation_ presentedViewController];
    require([[[downloadsQueue topViewController] title] isEqualToString:@"Download Queue"],@"All Downloads opens shared queue modal");
    [(RDLPQueueViewController *)[downloadsQueue topViewController] dismissQueue:nil]; pump(); pump();
    require(![navigation_ presentedViewController] && ![navigation_ isToolbarHidden],@"Queue dismissal restores All Downloads status toolbar");
    [library_ setTestStatus:@""]; pump(); pump();
    require([navigation_ isToolbarHidden],@"All Downloads hides empty status even during active work");
    [library_ setTestStatus:@"Another message"]; pump();
    [library_ setTestStatus:@""]; pump(); pump();
    require([navigation_ isToolbarHidden],@"All Downloads hides empty status");
    [library_ setTestBusy:NO]; [library_ setTestStatus:@"Downloads finished"]; pump();
    require(![navigation_ isToolbarHidden],@"New idle message shows All Downloads toolbar");
    NSDate *downloadsExpiry=[NSDate dateWithTimeIntervalSinceNow:10.3];
    while([downloadsExpiry timeIntervalSinceNow]>0) { [all refresh:nil]; pump(); }
    pump();
    require([navigation_ isToolbarHidden] && [navigation_ lastToolbarChangeAnimated],@"All Downloads animates toolbar out after ten seconds despite repeated refreshes");
    [all refresh:nil]; pump(); require([navigation_ isToolbarHidden],@"Expired All Downloads message stays hidden");
    [library_ setTestStatus:@"New download message"]; pump(); pump();
    require(![navigation_ isToolbarHidden],@"New message reopens expired All Downloads toolbar");
    [navigation_ popViewControllerAnimated:NO]; pump(); [library_ setTestStatus:@""];
    require(![navigation_ isToolbarHidden],@"Offscreen All Downloads cannot hide home toolbar");
    [navigation_ pushViewController:all animated:NO]; pump();
    require([[NSFileManager defaultManager] removeItemAtPath:highFile error:NULL],@"Remove selected quality after snapshot");
    [all tableView:[all tableView] didSelectRowAtIndexPath:highIndex];
    require([[[all valueForKey:@"retryRequest_"] objectForKey:@"job"] isEqualToString:@"4"],@"Stale completed row retries its missing file at the same quality");
    [RDLPLibrary savePreferredFormat:@"18"]; confirm(all,YES);
    require([RDLPDownloadPolicy job:[model currentJob:@"4"] hasState:@"queued"] && [policy playable:[model currentJob:@"1"]],@"Missing-file retry preserves selected quality and sibling download");
    require([[[sections(all) objectAtIndex:0] objectForKey:@"rows"] count]==1,@"Retried job leaves completed-only All Downloads");
    lowIndex=videoIndex(all,@"AAAAAAAAAAA",@"18");
    [all tableView:[all tableView] willBeginEditingRowAtIndexPath:lowIndex];
    /* The removal policy uses the worker's job identity, not UI busy state. */
    [library_ setValue:[NSNumber numberWithBool:YES] forKey:@"busy_"];
    [library_ setValue:[NSDictionary dictionaryWithObject:@"download" forKey:@"type"] forKey:@"activeCommand_"];
    [library_ setValue:@1 forKey:@"activeJob_"];
    [all tableView:[all tableView] commitEditingStyle:UITableViewCellEditingStyleDelete forRowAtIndexPath:lowIndex]; pump(); sections(all);
    require([policy playable:[model currentJob:@"1"]],@"Work on the selected job starting during a swipe prevents file removal");
    [library_ setValue:[NSNumber numberWithBool:NO] forKey:@"busy_"];
    [library_ setValue:nil forKey:@"activeCommand_"];
    [library_ setValue:@0 forKey:@"activeJob_"];
    [all tableView:[all tableView] willBeginEditingRowAtIndexPath:lowIndex];
    [all tableView:[all tableView] commitEditingStyle:UITableViewCellEditingStyleDelete forRowAtIndexPath:lowIndex]; pump(); sections(all);
    require([all numberOfSectionsInTableView:[all tableView]]==0 && (![all respondsToSelector:@selector(tableView:titleForFooterInSection:)] || [all tableView:[all tableView] titleForFooterInSection:0]==nil),@"Empty All Downloads has no placeholder section footer");
    list=[self show:RDLPScreenPlaylist playlist:playlist video:nil];
    /* Each stopped/failed quality may retain final, video, audio, and .part files. */
    NSString *staging=[downloads stringByAppendingPathComponent:[@".staging/" stringByAppendingString:[newJob objectForKey:@"id"]]];
    NSArray *partialNames=[NSArray arrayWithObjects:@"video.mp4",@"video.mp4.part",@"video.mp4.video.mp4",@"video.mp4.video.mp4.part",@"video.mp4.audio.m4a",@"video.mp4.audio.m4a.part",nil];
    for(NSString *state in [NSArray arrayWithObjects:@"failed",@"interrupted",@"cancelled",nil]) {
      require([[NSFileManager defaultManager] createDirectoryAtPath:staging withIntermediateDirectories:YES attributes:nil error:NULL],@"Create partial download staging");
      for(NSString *name in partialNames)
        require([[@"partial media" dataUsingEncoding:NSUTF8StringEncoding] writeToFile:[staging stringByAppendingPathComponent:name] atomically:YES],@"Write partial audio/video fixture");
      require(rdapp_store_open([[support stringByAppendingPathComponent:@"retrodlp.sqlite"] fileSystemRepresentation],&store),@"Open partial fixture");
      require(rdapp_store_finish(store,[[newJob objectForKey:@"id"] longLongValue],[state UTF8String],"","Retained partial download"),@"Set partial download state"); rdapp_store_close(store);
      [list refresh:nil]; pump(); newIndex=videoIndex(list,@"DDDDDDDDDDD",@"137+140");
      require([list tableView:[list tableView] canEditRowAtIndexPath:newIndex],@"Failed, interrupted, and cancelled qualities support swipe Delete");
      if([state isEqualToString:@"failed"]) {
        [list tableView:[list tableView] willBeginEditingRowAtIndexPath:newIndex];
        [library_ retryJob:[newJob objectForKey:@"id"]];
        require([[[[[sections(list) objectAtIndex:0] objectForKey:@"rows"] objectAtIndex:(NSUInteger)[newIndex row]] objectForKey:@"status"] isEqualToString:@"Failed"],@"Refresh preserves the swiped row snapshot until editing ends");
        [list tableView:[list tableView] commitEditingStyle:UITableViewCellEditingStyleDelete forRowAtIndexPath:newIndex]; pump(); sections(list);
        require([RDLPDownloadPolicy job:[model currentJob:[newJob objectForKey:@"id"]] hasState:@"queued"] && [[NSFileManager defaultManager] fileExistsAtPath:staging],@"Delete revalidates a quality queued during the swipe and preserves its fragments");
        require(![list tableView:[list tableView] canEditRowAtIndexPath:newIndex],@"Requeued partial download disables swipe Delete");
        require(rdapp_store_open([[support stringByAppendingPathComponent:@"retrodlp.sqlite"] fileSystemRepresentation],&store),@"Open running fixture");
        require(rdapp_store_finish(store,[[newJob objectForKey:@"id"] longLongValue],"running","",""),@"Start partial fixture"); rdapp_store_close(store); [list refresh:nil]; pump(); sections(list);
        require(![list tableView:[list tableView] canEditRowAtIndexPath:newIndex],@"Running partial download disables swipe Delete");
        [list tableView:[list tableView] commitEditingStyle:UITableViewCellEditingStyleDelete forRowAtIndexPath:newIndex]; pump(); sections(list);
        require([[NSFileManager defaultManager] fileExistsAtPath:staging],@"Even a stale Delete callback cannot remove running partial files");
        require(rdapp_store_open([[support stringByAppendingPathComponent:@"retrodlp.sqlite"] fileSystemRepresentation],&store),@"Open stopped fixture");
        require(rdapp_store_finish(store,[[newJob objectForKey:@"id"] longLongValue],"failed","","Retained partial download"),@"Stop partial fixture"); rdapp_store_close(store); [list refresh:nil]; pump(); sections(list);
      }
      [list tableView:[list tableView] willBeginEditingRowAtIndexPath:newIndex];
      [list tableView:[list tableView] commitEditingStyle:UITableViewCellEditingStyleDelete forRowAtIndexPath:newIndex]; pump(); sections(list);
      require(![[NSFileManager defaultManager] fileExistsAtPath:staging] && [RDLPDownloadPolicy job:[model currentJob:[newJob objectForKey:@"id"]] hasState:@"removed"],@"Swipe Delete cleans all partial files and records removal");
      require([[library_ entriesForPlaylist:[playlist objectForKey:@"id"]] count]==membershipCount && ![list tableView:[list tableView] canEditRowAtIndexPath:newIndex],@"Deleted partial quality retains playlist row and no longer offers Delete");
    }
    [list sync:nil];
    require([library_ isSyncPendingForInput:@"PLfixture"] && ![[[list navigationItem] rightBarButtonItem] isEnabled],@"Sync queues playlist refresh and disables while pending");
    [playlist release]; [video release];
    require(rdapp_store_open([[support stringByAppendingPathComponent:@"retrodlp.sqlite"] fileSystemRepresentation],&store),@"Open Ad-Hoc fixture");
    require(rdapp_store_add_adhoc(store,"ABCDEFGHIJK","Individual video",NULL),@"Add Ad-Hoc fixture");
    rdapp_store_close(store);
    root=[self show:RDLPScreenLibrary playlist:nil video:nil];
    NSArray *systemRows=[[sections(root) objectAtIndex:0] objectForKey:@"rows"];
    require([systemRows count]==2 && [[[systemRows objectAtIndex:1] objectForKey:@"title"] isEqualToString:@"Added Videos"],@"Added Videos appears under System");
    NSDictionary *adhoc=[library_ adhocPlaylist];
    RDLPPlaylistViewController *adhocView=[self show:RDLPScreenPlaylist playlist:adhoc video:nil];
    require([[[adhocView navigationItem] rightBarButtonItem] isEnabled] && [[[adhocView navigationItem] rightBarButtonItem] image]!=nil && [[[adhocView navigationItem] rightBarButtonItem] action]==@selector(addVideo:),@"Ad-Hoc has an enabled Add Video plus button");
    NSUInteger commands=[[library_ valueForKey:@"commands_"] count];
    [adhocView sync:nil];
    require([[library_ valueForKey:@"commands_"] count]==commands,@"Ad-Hoc cannot enqueue sync");
    [root syncAll:nil];
    NSArray *inputs=[[root valueForKey:@"request_"] objectForKey:@"inputs"];
    require(![inputs containsObject:@RDAPP_ADHOC_PLAYLIST_ID],@"Sync All excludes Ad-Hoc");
    if([root valueForKey:@"alert_"]) confirm(root,NO);
    require([RDLPLibrary savePreferredFormat:@"137+140"],@"Select Add Video quality");
    [adhocView addVideo:nil];
    [[[adhocView valueForKey:@"alert_"] textFieldAtIndex:0] setText:@"  YE7VzlLtp-4  "]; confirm(adhocView,YES);
    NSDictionary *addedJob=[library_ jobForPlaylist:[[library_ adhocPlaylist] objectForKey:@"id"] video:@"YE7VzlLtp-4" format:@"137+140"];
    require([sections(adhocView) count]==2 && [[[sections(adhocView) objectAtIndex:0] objectForKey:@"title"] isEqual:@"Today"] &&
      [[[sections(adhocView) objectAtIndex:1] objectForKey:@"title"] isEqual:@"Older"],@"Added Videos groups new and undated entries");
    NSIndexPath *addedIndex=videoIndex(adhocView,@"YE7VzlLtp-4",@"137+140");
    require([addedIndex section]==0 && [addedIndex row]==0,@"Latest enqueued video appears first");
    UITableViewCell *addedCell=[adhocView tableView:[adhocView tableView] cellForRowAtIndexPath:addedIndex];
    NSString *addedDate=[NSDateFormatter localizedStringFromDate:[NSDate dateWithTimeIntervalSince1970:[[addedJob objectForKey:@"enqueueDate"] doubleValue]] dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterNoStyle];
    require([[[addedCell detailTextLabel] text] isEqual:[NSString stringWithFormat:@"%@·Added Videos·%@",addedDate,[RDLPLibrary qualityLabelForFormat:@"137+140"]]],@"Added Videos subtitle matches Queue with enqueue date");
    require([[adhocView tableView:[adhocView tableView] titleForHeaderInSection:0] isEqual:@"Today"],@"Native Added Videos table exposes date headers");
    require([RDLPLibrary savePreferredFormat:@"18"],@"Change quality after adding");
    require([[addedJob objectForKey:@"state"] isEqualToString:@"queued"] &&
      [[addedJob objectForKey:@"video_id"] isEqualToString:@"YE7VzlLtp-4"] &&
      [[addedJob objectForKey:@"format"] isEqualToString:@"137+140"],@"Add Video immediately queues the selected download quality without a worker");
  } @catch(NSException *exception) { report=[NSString stringWithFormat:@"FAIL: %@\n%@",exception,[exception callStackSymbols]]; }
  @finally { [[UIApplication sharedApplication] setIdleTimerDisabled:idleTimerDisabled]; }
  [report writeToFile:[documents_ stringByAppendingPathComponent:@"result.txt"] atomically:YES encoding:NSUTF8StringEncoding error:NULL];
  NSLog(@"%@",report);
}
@end
int main(int argc,char **argv) {
  /* This synchronous suite retains read snapshots across many UI actions;
     normal application event turns drain their autorelease pools between them. */
  struct rlimit files;
  if(!getrlimit(RLIMIT_NOFILE,&files) && files.rlim_cur<4096) {
    files.rlim_cur=files.rlim_max<4096?files.rlim_max:4096;
    setrlimit(RLIMIT_NOFILE,&files); /* Test process only; preserve the hard limit. */
  }
  NSAutoreleasePool *pool=[[NSAutoreleasePool alloc] init]; int result=UIApplicationMain(argc,argv,nil,@"RDLPIOSOfflineTest"); [pool drain]; return result;
}
