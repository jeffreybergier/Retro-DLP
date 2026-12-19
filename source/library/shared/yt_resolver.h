#ifndef RETRO_DLP_YT_RESOLVER_H
#define RETRO_DLP_YT_RESOLVER_H

#include <stddef.h>
#include <stdint.h>

#ifndef YT_HTTP_SESSION_TYPE_DEFINED
#define YT_HTTP_SESSION_TYPE_DEFINED
typedef struct YTHttpSession YTHttpSession;
#endif

typedef enum {
  YT_OK = 0,
  YT_ERR_INVALID_VIDEO_ID,
  YT_ERR_OUT_OF_MEMORY,
  YT_ERR_NETWORK,
  YT_ERR_CERTIFICATE_BUNDLE,
  YT_ERR_HTTP,
  YT_ERR_INVALID_RESPONSE,
  YT_ERR_UNAVAILABLE,
  YT_ERR_NO_PROGRESSIVE_MP4,
  YT_ERR_EJS_ASSETS_MISSING,
  YT_ERR_JS_CHALLENGE,
  YT_ERR_FILE_EXISTS,
  YT_ERR_STORAGE,
  YT_ERR_INVALID_MEDIA,
  YT_ERR_PO_TOKEN_REQUIRED,
  YT_ERR_COOKIE_FILE,
  YT_ERR_AUTH_COOKIES_INVALID,
  YT_ERR_MUX,
  YT_ERR_INVALID_FORMAT,
  YT_ERR_FORMAT_UNAVAILABLE,
  YT_ERR_INVALID_PLAYLIST,
  YT_ERR_CANCELLED,
  YT_ERR_TRANSPORT_TIMEOUT,
  YT_ERR_RESPONSE_TOO_LARGE,
  YT_ERR_EJS_ASSETS_CORRUPT,
  YT_ERR_EJS_TIMEOUT,
  YT_ERR_EJS_EXCEPTION,
  YT_ERR_EJS_INVALID_RESULT,
  YT_ERR_EJS_SIGNATURE_FAILED,
  YT_ERR_EJS_N_TRANSFORM_FAILED
} YTStatus;

typedef struct {
  char *url;
  char *mime_type;
  char *user_agent;
  char *audio_language;
  int itag;
  int width;
  int height;
  int fps;
  int bitrate;
  int audio_channels;
  int64_t expires_unix;
  int64_t content_length;
  /* 1 when url names an HLS media playlist (fragmented MP4) instead of a
     direct media URL. Downloads then fetch init and segment URIs. */
  int hls;
} YTMediaRequest;

typedef struct {
  char *mime_type;
  int itag;
  int width;
  int height;
  int fps;
  int bitrate;
  int audio_channels;
  int64_t content_length;
  int has_video;
  int has_audio;
  int supported;
  int is_drc;
} YTFormatInfo;

typedef struct {
  YTMediaRequest video;
  YTMediaRequest audio;
  int adaptive;
  char *video_id;
  char *title;
  char *format_id;
  YTFormatInfo *formats;
  size_t format_count;
} YTMediaSelection;

typedef void (*YTProgressCallback)(const char *message, void *opaque);

#define YT_DEFAULT_MAX_HEIGHT 720

YTStatus yt_extract_video_id(const char *input, char video_id[12]);
/* Cookie handling is phase-owned. With credentials configured the
   resolver first runs an authenticated MWEB-only phase (cookie_file or
   cookie_data loaded into the jar and account context); if it does not
   produce the top rung it clears the jar, runs the anonymous phase with an
   empty jar, and re-loads the cookies only for the authenticated
   improvement pass. Without credentials the jar stays empty throughout.
   Callers must not pre-load the session jar for resolution. */
YTStatus yt_resolver_resolve(
    YTHttpSession *session, const char *input, const char *cookie_file,
    const void *cookie_data, size_t cookie_data_length,
    int max_height, int try_adaptive, YTMediaSelection *result,
    const char *format_expression, YTProgressCallback progress,
    void *progress_opaque);
int yt_format_expression_valid(const char *expression);
const char *yt_resolver_user_agent(void);
void yt_media_request_free(YTMediaRequest *media);
void yt_format_info_free(YTFormatInfo *format);
void yt_media_selection_free(YTMediaSelection *selection);
const char *yt_status_string(YTStatus status);

#endif
