#ifndef RETRO_DLP_YT_FORMATS_H
#define RETRO_DLP_YT_FORMATS_H

#include "cJSON.h"
#include "yt_innertube.h"
#include "yt_resolver.h"

YTStatus yt_formats_attach_metadata(cJSON *document, const char *video_id,
                                    YTMediaSelection *result);
YTStatus yt_formats_select(YTHttpSession *session, cJSON *document,
                           const char *player_source,
                           const YTInnertubeClient *client, int max_height,
                           int try_adaptive, YTMediaSelection *result);
/* matched_rung (optional) receives the zero-based index of the alternative
   that matched inside format_expression: 0 is the top (left-most) rung. */
YTStatus yt_formats_select_exact(YTHttpSession *session, cJSON *document,
                                 const char *player_source,
                                 const YTInnertubeClient *client,
                                 const char *format_expression,
                                 YTMediaSelection *result, int *matched_rung);
/* Only consider rungs before limit; direct_only skips URL challenges. */
YTStatus yt_formats_select_exact_before(
    YTHttpSession *session, cJSON *document, const char *player_source,
    const YTInnertubeClient *client, const char *format_expression,
    int limit, int direct_only, YTMediaSelection *result, int *matched_rung);

#endif
