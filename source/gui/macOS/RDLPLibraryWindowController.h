#import <AltivecCocoa/AICollectionTableAdapter.h>
#import <AltivecCocoa/AICollectionOutlineAdapter.h>
#import <AICookieCutterWindowController.h>
#import "RDLPLibrary.h"
#import "RDLPListLoader.h"
#import "RDLPDownloadPolicy.h"
#import "RDLPLibraryMenus.h"
@class RDLPQueueWindowController, RDLPActivityView;
@interface RDLPLibraryWindowController : NSWindowController <RDLPLibraryMenuContext, AISplitViewDelegate> {
  AICollectionTableAdapter *tableCollection_, *queueCollection_;
  AICollectionOutlineAdapter *sidebarCollection_;
  NSSplitView *split_;
  CGFloat sidebarWidth_;
  BOOL sidebarCollapsed_;
  int libraryContext_;
  RDLPQueueWindowController *queueWindow_;
  RDLPLibrary *library_;
  RDLPDownloadPolicy *downloadPolicy_;
  NSOutlineView *sidebar_;
  NSTableView *table_;
  NSTableView *queue_;
  NSArray *queueRows_, *videoRows_;
  NSMutableDictionary *sidebarItems_;
  BOOL sidebarLoaded_;
  NSTextField *input_, *status_, *customFormat_, *customError_, *customSummary_;
  RDLPActivityView *queueProgress_;
  NSMutableDictionary *toolbarItems_;
  NSAlert *confirmation_;
  NSDictionary *confirmationRequest_;
  NSPanel *addSheet_, *downloadSheet_;
  NSArray *rows_, *addedPlaylists_, *accountPlaylists_, *unsupportedPlaylists_; NSDictionary *adhocPlaylist_;
  NSString *selectedPlaylist_, *downloadFormat_;
  NSDictionary *downloadRequest_;
  int mode_, context_;
  BOOL refreshing_, addingVideo_, listLoading_, listReadFailed_, listClosed_;
  RDLPListLoader *listLoader_;
  NSDictionary *selectedPlaylistRow_, *sidebarRows_;
  NSArray *queueDisplayRows_;
  BOOL bulkAvailabilityValid_, bulkCanDownload_, bulkCanRemove_;
  BOOL didRestoreWindowFrame_;
}
- (void)refreshTableContent;
- (id)initWithLibrary:(RDLPLibrary *)library;
- (NSMenu *)menuForToolbarIdentifier:(NSString *)identifier;
- (NSMenu *)menuForMenuBarTitle:(NSString *)title;
- (void)importCookies:(id)sender;
- (void)clearCookies:(id)sender;
- (NSSplitView *)AI_splitView;
- (void)toggleSidebar:(id)sender;
- (BOOL)isSidebarCollapsed;
- (NSWindow *)actionWindow;
- (BOOL)hasAttachedSheet;
@end
