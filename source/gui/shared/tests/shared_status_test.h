/* Run the same bridge regressions inside both offline native test apps. */
#include <retrodlp/download.h>
@interface RDLPLibrary (StatusTesting)
- (void)downloadEvent:(rdlp_download_event_type)type completed:(uint64_t)completed expected:(uint64_t)expected;
- (void)showStatus:(NSString *)message;
- (void)resolverEvent:(rdlp_event_type)type;
- (void)progress:(NSString *)phase completed:(uint64_t)completed expected:(uint64_t)expected;
- (void)progress:(NSString *)phase completed:(uint64_t)completed expected:(uint64_t)expected
  step:(NSUInteger)step total:(NSUInteger)total;
- (void)finished:(NSDictionary *)result;
- (BOOL)cancelled;
- (void)beginOperation;
- (void)endOperation;
@end
@interface RDLPStatusTestLibrary : RDLPLibrary
@end
@implementation RDLPStatusTestLibrary
- (void)startNext { /* Tests inject events; never start networking. */ }
- (void)holdStore:(NSConditionLock *)gate {
  NSAutoreleasePool *pool=[[NSAutoreleasePool alloc] init];
  NSLock *lock=[self valueForKey:@"lock_"]; [lock lock];
  [gate lock]; [gate unlockWithCondition:1];
  [gate lockWhenCondition:3]; [gate unlock];
  [NSThread sleepUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.5]];
  [lock unlock]; [gate lock]; [gate unlockWithCondition:2];
  [pool drain];
}
@end
static void statusRequire(BOOL condition,NSString *message) {
  NSLog(@"%@: %@",condition?@"PASS":@"FAIL",message);
  if(!condition) [NSException raise:@"StatusRegression" format:@"%@",message];
}
static void statusWait(NSTimeInterval interval) {
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:interval]];
}
static void testSharedStatus(NSString *base) {
  RDLPStatusTestLibrary *library=[[RDLPStatusTestLibrary alloc]
    initWithSupportDirectory:[base stringByAppendingPathComponent:@"Support"]
    downloadDirectory:[base stringByAppendingPathComponent:@"Downloads"]];
  statusRequire(library!=nil,@"Open isolated status fixture");
  statusRequire(![[library status] length],@"No startup/Ready message");
  [library showStatus:@"Downloaded"];
  NSString *cookie=[base stringByAppendingPathComponent:@"cookies.txt"];
  [@"# Netscape HTTP Cookie File\n" writeToFile:cookie atomically:YES encoding:NSUTF8StringEncoding error:NULL];
  statusRequire([library importCookies:cookie],@"Import synthetic cookies");
  statusRequire([[library status] isEqualToString:@"Downloaded"],@"Cookie import leaves download status untouched");
  [library clearCookies];
  statusRequire([[library status] isEqualToString:@"Downloaded"],@"Cookie removal leaves download status untouched");
  statusRequire(![library importCookies:[base stringByAppendingPathComponent:@"absent"]],@"Missing cookie file fails");
  NSDictionary *error=[library takeError];
  statusRequire([[error objectForKey:@"title"] isEqualToString:@"Couldn’t import cookies"] && [[error objectForKey:@"detail"] length]>0,@"Action failure is a separate alert");
  statusRequire([[library status] isEqualToString:@"Downloaded"] && ![library takeError],@"Error does not replace status or repeat after consumption");

  [library setValue:[NSDictionary dictionaryWithObject:@"download" forKey:@"type"] forKey:@"activeCommand_"];
  [library setValue:[NSNumber numberWithBool:YES] forKey:@"busy_"];
  rdlp_event_type events[]={RDLP_EVENT_AUTHENTICATING,RDLP_EVENT_LOADING_CONFIGURATION,
    RDLP_EVENT_FETCHING_BOOTSTRAP,RDLP_EVENT_REQUESTING_METADATA,RDLP_EVENT_REFRESHING_METADATA,
    RDLP_EVENT_SELECTING_FORMATS,RDLP_EVENT_LOADING_PLAYER_JAVASCRIPT,RDLP_EVENT_SOLVING_CHALLENGES};
  NSArray *labels=[NSArray arrayWithObjects:@"Cookies…",@"Configuring…",@"Player…",
    @"Metadata…",@"Visitor…",@"Format…",@"JavaScript…",@"Solving…",nil];
  unsigned int i;
  for(i=0;i<sizeof(events)/sizeof(events[0]);++i) {
    [library resolverEvent:events[i]]; statusWait(0.01);
    statusRequire([[library status] isEqualToString:[labels objectAtIndex:i]],@"Every CLI step survives rapid phase changes without step numbers");
    statusRequire([[[library activityProgress] objectForKey:@"completed"] unsignedIntValue]==i+1 &&
      [[[library activityProgress] objectForKey:@"expected"] intValue]==10,@"Resolver phases advance a determinate ten-step bar");
  }
  [library resolverEvent:RDLP_EVENT_FETCHING_BOOTSTRAP]; statusWait(0.01);
  statusRequire([[[library activityProgress] objectForKey:@"completed"] intValue]==8,@"Repeated bootstrap does not move the phase bar backward");
  [library progress:NSLocalizedString(@"Downloading", nil) completed:0 expected:0]; statusWait(0.01);
  statusRequire([[library status] isEqualToString:@"Downloading…"],@"A transfer with no bytes or total starts with an ellipsis");
  [library progress:NSLocalizedString(@"Downloading audio", nil) completed:0 expected:100]; statusWait(0.3);
  statusRequire([[library status] isEqualToString:@"Audio…"],@"Audio keeps its ellipsis until speed is available even when the total is known");
  statusRequire([[[library activityProgress] objectForKey:@"completed"] intValue]==0 &&
    [[[library activityProgress] objectForKey:@"expected"] intValue]==100,@"A transfer resets the bar to its own byte range");
  [library progress:NSLocalizedString(@"Downloading audio", nil) completed:25 expected:100]; statusWait(0.01);
  statusRequire([[library status] hasPrefix:@"Audio ("] && [[library status] hasSuffix:@" Mbps)"] &&
    [[library status] rangeOfString:@"%"].location==NSNotFound &&
    [[library status] rangeOfString:@"…"].location==NSNotFound,@"Transfer text shows the phase and speed without percentage or ellipsis");
  statusRequire([[[library activityProgress] objectForKey:@"completed"] intValue]==25 &&
    [[[library activityProgress] objectForKey:@"expected"] intValue]==100,@"Bar uses transfer bytes, not queue counts");
  [library progress:NSLocalizedString(@"Downloading video", nil) completed:0 expected:200]; statusWait(0.3);
  statusRequire([[library status] isEqualToString:@"Video…"],@"The next file starts with an ellipsis instead of the previous file's speed");
  statusRequire([[[library activityProgress] objectForKey:@"completed"] intValue]==0 &&
    [[[library activityProgress] objectForKey:@"expected"] intValue]==200,@"The next media transfer resets byte progress again");
  [library progress:NSLocalizedString(@"Downloading video", nil) completed:50 expected:0]; statusWait(0.01);
  statusRequire([[[library activityProgress] objectForKey:@"completed"] intValue]==0 &&
    [[[library activityProgress] objectForKey:@"expected"] intValue]==1 &&
    [[library status] hasPrefix:@"Video ("] && [[library status] hasSuffix:@" Mbps)"] &&
    [[library status] rangeOfString:@"%"].location==NSNotFound,@"Unknown transfer length has an empty determinate track and still shows speed");
  statusRequire([library respondsToSelector:@selector(downloadEvent:completed:expected:)],@"Download events can update independent adaptive tracks");
  [library downloadEvent:RDLP_DOWNLOAD_EVENT_DOWNLOADING_VIDEO completed:10 expected:0]; statusWait(0.01);
  NSDictionary *videoTrack=[[[library activityProgress] objectForKey:@"tracks"] objectForKey:@"video"];
  statusRequire([[videoTrack objectForKey:@"completed"] intValue]==10 && [[videoTrack objectForKey:@"expected"] intValue]==0,
    @"Unknown-length adaptive track reports actual bytes without inventing a total");
  [library downloadEvent:RDLP_DOWNLOAD_EVENT_DOWNLOADING_AUDIO completed:25 expected:100];
  [library downloadEvent:RDLP_DOWNLOAD_EVENT_DOWNLOADING_VIDEO completed:50 expected:200]; statusWait(0.01);
  NSDictionary *tracks=[[library activityProgress] objectForKey:@"tracks"];
  statusRequire([[[tracks objectForKey:@"audio"] objectForKey:@"completed"] intValue]==25 &&
    [[[tracks objectForKey:@"audio"] objectForKey:@"expected"] intValue]==100 &&
    [[[tracks objectForKey:@"video"] objectForKey:@"completed"] intValue]==50 &&
    [[[tracks objectForKey:@"video"] objectForKey:@"expected"] intValue]==200 &&
    [[library status] hasPrefix:@"Downloading"],@"Interleaved events keep each track's bytes and a stable phase label");
  [library downloadEvent:RDLP_DOWNLOAD_EVENT_DOWNLOADING_AUDIO completed:100 expected:100]; statusWait(0.01);
  tracks=[[library activityProgress] objectForKey:@"tracks"];
  statusRequire([[[tracks objectForKey:@"audio"] objectForKey:@"completed"] intValue]==100 &&
    [[[tracks objectForKey:@"video"] objectForKey:@"completed"] intValue]==50,@"A finished track stays full while its sibling continues");
  [library downloadEvent:RDLP_DOWNLOAD_EVENT_MUXING completed:0 expected:0]; statusWait(0.01);
  statusRequire(![[library activityProgress] objectForKey:@"tracks"],@"Muxing restores the single phase bar");
  statusRequire([[[library activityProgress] objectForKey:@"completed"] intValue]==9 &&
    [[[library activityProgress] objectForKey:@"expected"] intValue]==10 &&
    [[library status] isEqualToString:@"Combining…"],@"Combining resumes phase progress without percent or byte speed text");
  [library progress:@"Finishing download…" completed:0 expected:0 step:10 total:10]; statusWait(0.01);
  statusRequire([[[library activityProgress] objectForKey:@"completed"] intValue]==10,@"Finishing fills the phase bar");

  [library setValue:[NSDictionary dictionaryWithObjectsAndKeys:@"sync",@"type",[NSNumber numberWithBool:YES],@"adding",nil] forKey:@"activeCommand_"];
  [library setValue:[NSNumber numberWithUnsignedInt:0] forKey:@"operationStep_"];
  [library resolverEvent:RDLP_EVENT_FETCHING_BOOTSTRAP]; statusWait(0.01);
  statusRequire([[[library activityProgress] objectForKey:@"completed"] intValue]==3 && [[[library activityProgress] objectForKey:@"expected"] intValue]==5,@"New playlist work uses its own phase range");
  statusRequire([[library status] isEqualToString:@"Adding…"],@"Adding keeps a simple playlist message");
  [library beginOperation];
  [library finished:[NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:RDLP_OK],@"code",@"Internal service text",@"message",nil]];
  statusRequire([[library status] isEqualToString:@"Playlist Added"],@"Adding has its own final message");
  [library setValue:[NSDictionary dictionaryWithObject:@"sync" forKey:@"type"] forKey:@"activeCommand_"];
  [library beginOperation];
  [library finished:[NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:RDLP_ERROR_STORAGE_IO],@"code",@"Synthetic database failure",@"message",nil]];
  statusRequire([[library status] isEqualToString:@"Sync Failed"] &&
    [[[[library takeError] objectForKey:@"detail"] description] isEqualToString:@"Synthetic database failure"],@"Playlist failure has short status and detailed alert");

  /* Shared by iOS and macOS: admission must not wait for the active worker. */
  [library setValue:[NSDictionary dictionaryWithObject:@"download" forKey:@"type"] forKey:@"activeCommand_"];
  [library setValue:[NSNumber numberWithBool:YES] forKey:@"busy_"];
  [library showStatus:@"Requesting metadata…"];
  [library addVideoInput:@" https://youtu.be/ABCDEFGHIJK "];
  NSDictionary *added=[[library queueRows] objectAtIndex:0];
  statusRequire([[added objectForKey:@"video_id"] isEqualToString:@"ABCDEFGHIJK"] && [[added objectForKey:@"state"] isEqualToString:@"queued"],@"Add Video persists immediately while another worker is busy");
  statusRequire([[library status] isEqualToString:@"Requesting metadata…"],@"Queuing another video preserves the active operation's status");
  statusWait(10.2);
  statusRequire([[library status] isEqualToString:@"Requesting metadata…"] && [[[library activityProgress] objectForKey:@"active"] boolValue],@"A quiet active phase remains visible after ten seconds on both platforms");
  [library setValue:[NSNumber numberWithBool:NO] forKey:@"busy_"];
  [library setValue:nil forKey:@"activeCommand_"];
  /* Identical idle messages reset the deadline; reads/refreshes do not. */
  [library showStatus:@"Downloaded"];
  statusWait(6);
  [library showStatus:@"Downloaded"];
  statusWait(5);
  statusRequire([[library status] isEqualToString:@"Downloaded"],@"Identical idle message resets ten-second deadline");
  NSDate *expiry=[NSDate dateWithTimeIntervalSinceNow:5.2];
  while([expiry timeIntervalSinceNow]>0) { [library status]; [library activityProgress]; statusWait(0.1); }
  statusRequire(![[library status] length] && ![[[library activityProgress] objectForKey:@"active"] boolValue],@"Idle completion text expires after ten seconds");
  [library showStatus:@"Downloading"];
  statusRequire([[library status] isEqualToString:@"Downloading"],@"Same text can reappear after expiry as a new event");
  NSConditionLock *gate=[[NSConditionLock alloc] initWithCondition:0];
  [library setValue:[NSNumber numberWithInt:1] forKey:@"activeJob_"];
  [NSThread detachNewThreadSelector:@selector(holdStore:) toTarget:library withObject:gate];
  [gate lockWhenCondition:1]; [gate unlockWithCondition:3];
  NSDate *started=[NSDate date];
  statusRequire([[library playlists] count]==1,@"UI counts work while the worker holds the store lock");
  [library setPaused:YES]; [library shutdown];
  NSTimeInterval elapsed=-[started timeIntervalSinceNow];
  BOOL cancelled=[library cancelled];
  [gate lockWhenCondition:2]; [gate unlock]; [gate release];
  statusRequire(cancelled && elapsed<0.4,@"Backgrounding and shutdown signal cancellation without waiting for the store lock");
  [library release];
}

/* Both native frontends use this count-first NSArray implementation. */
static void testSharedLists(RDLPLibrary *library) {
  RDLPLibraryRows *rows=(RDLPLibraryRows *)[library jobsForPlaylist:nil completedOnly:NO];
  NSUInteger count=[rows count];
  statusRequire(count>0,@"Lazy list fixture contains jobs");
  statusRequire([rows cachedObjectAtIndex:0]==nil && [rows cachedObjectAtIndex:count-1]==nil,@"Count does not materialize job payloads");
  NSArray *copy=[rows copy];
  statusRequire([copy count]==count && [rows cachedObjectAtIndex:0]==nil && [rows cachedObjectAtIndex:count-1]==nil,@"Copy retains a lazy snapshot");
  [copy release];
  NSDictionary *job=[rows objectAtIndex:0];
  statusRequire([rows cachedObjectAtIndex:0]==job && (count<=32 || [rows cachedObjectAtIndex:count-1]==nil),@"Row access caches one bounded page rather than the whole list");
  RDLPLibraryRows *queue=[library queueRows];
  NSUInteger index=[queue indexForIdentity:[job objectForKey:@"id"]];
  statusRequire([queue cachedObjectAtIndex:0]==nil,@"Selection lookup does not materialize queue payloads");
  if(index!=NSNotFound)
    statusRequire([[[queue objectAtIndex:index] objectForKey:@"id"] isEqualToString:[job objectForKey:@"id"]],@"Selection lookup resolves the same job identity");
}
