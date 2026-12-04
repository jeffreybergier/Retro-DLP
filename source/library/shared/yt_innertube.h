#ifndef RETRO_DLP_YT_INNERTUBE_H
#define RETRO_DLP_YT_INNERTUBE_H

#include "cJSON.h"
#include "yt_resolver.h"
#include "yt_session.h"

typedef struct {
  char name[32];
  char id[16];
  char version[32];
  char user_agent[256];
  char device_make[64];
  char device_model[64];
  char os_name[32];
  char os_version[32];
} YTInnertubeClient;

#define YT_INNERTUBE_DEFAULT_USER_AGENT                                     \
  "Mozilla/5.0 (iPad; CPU OS 16_7_10 like Mac OS X) AppleWebKit/605.1.15 " \
  "(KHTML, like Gecko) Version/16.6 Mobile/15E148 Safari/604.1,gzip(gfe)"

/* Ordered fallback chain (2026-12): clients whose player responses still
   carry direct-URL H.264/AAC formats. Mirrors the client rotation the yt-dlp
   YouTube extractor converged on (yt-dlp 2026.10.26 _base.py INNERTUBE_CLIENTS
   and the PO Token Guide): TV-family clients first, web/mobile web last.
   Account cookies are sent with every chain entry; YouTube's GVS PO token
   policy exempts Premium subscribers for all of these clients. */
size_t yt_innertube_client_count(void);
YTStatus yt_innertube_client_at(size_t index, YTInnertubeClient *client);
/* Chain identity for failure-cache keys; not a real client. */
void yt_innertube_chain_identity(YTInnertubeClient *client);
YTStatus yt_innertube_load_client(YTInnertubeClient *client);
YTStatus yt_innertube_call_player(YTHttpSession *session,
                                  const YTAccountContext *account,
                                  const char *video_id,
                                  const char *visitor_data,
                                  const YTInnertubeClient *client,
                                  int signature_timestamp,
                                  cJSON **document_out);
YTStatus yt_innertube_call_browse(
    YTHttpSession *session, const YTAccountContext *account,
    const char *api_key, const char *client_version, const char *visitor_data,
    const char *continuation, const char *playlist_id, cJSON **document_out);

#endif
