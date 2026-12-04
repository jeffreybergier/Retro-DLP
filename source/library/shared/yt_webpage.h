#ifndef RETRO_DLP_YT_WEBPAGE_H
#define RETRO_DLP_YT_WEBPAGE_H

#include "cJSON.h"
#include "yt_innertube.h"
#include "yt_session.h"

char *yt_webpage_string_after_marker(const char *text, const char *marker);
int yt_webpage_integer_after_marker(const char *text, const char *marker,
                                    int allow_zero, int *found);
int yt_webpage_true_after_marker(const char *text, const char *marker);
cJSON *yt_webpage_embedded_json(const char *page, const char *marker);
char *yt_webpage_absolute_player_url(const char *value);
char *yt_webpage_player_url_from_document(cJSON *document);
/* Loads the mobile watch page once per resolve: refreshes account page
   context when authenticated, and reports the MWEB client version, signature
   timestamp, and player JavaScript URL. Failures are advisory; the resolver
   continues with hard-coded chain client versions. The reported client
   version is an owned string the caller must free. */
YTStatus yt_webpage_load_mweb_bootstrap(
    YTHttpSession *session, YTAccountContext *account, const char *video_id,
    char **mweb_client_version, int *signature_timestamp, char **player_url);
YTStatus yt_webpage_load_player_url(YTHttpSession *session,
                                    const char *video_id, char **player_url);

#endif
