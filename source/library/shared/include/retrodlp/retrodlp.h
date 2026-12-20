#ifndef RETRODLP_RETRODLP_H
#define RETRODLP_RETRODLP_H

#include <stddef.h>
#include <stdint.h>

#include "version.h"

#if defined(_WIN32) && defined(RDLP_SHARED)
#if defined(RDLP_BUILDING_LIBRARY)
#define RDLP_API __declspec(dllexport)
#else
#define RDLP_API __declspec(dllimport)
#endif
#elif defined(__GNUC__) && defined(RDLP_SHARED)
#define RDLP_API __attribute__((visibility("default")))
#else
#define RDLP_API
#endif

#ifdef __cplusplus
extern "C" {
#endif

typedef struct rdlp_context rdlp_context;
typedef struct rdlp_selection rdlp_selection;
typedef struct rdlp_playlist rdlp_playlist;
typedef struct rdlp_playlist_collection rdlp_playlist_collection;

typedef enum {
  RDLP_OK = 0,

  RDLP_ERROR_INVALID_ARGUMENT = -110,
  RDLP_ERROR_INVALID_VIDEO_ID = -120,
  RDLP_ERROR_INVALID_PLAYLIST = -130,
  RDLP_ERROR_INVALID_FORMAT_EXPRESSION = -140,
  RDLP_ERROR_INVALID_PATH = -150,

  RDLP_ERROR_OUT_OF_MEMORY = -210,

  RDLP_ERROR_TRANSPORT_INITIALIZATION_FAILED = -310,
  RDLP_ERROR_TRANSPORT_TIMEOUT = -320,
  RDLP_ERROR_TRANSPORT_REQUEST_FAILED = -330,
  RDLP_ERROR_CERTIFICATE_BUNDLE = -340,
  RDLP_ERROR_HTTP_STATUS = -350,
  RDLP_ERROR_RESPONSE_TOO_LARGE = -360,
  RDLP_ERROR_RESPONSE_MALFORMED = -370,

  RDLP_ERROR_VIDEO_UNAVAILABLE = -410,
  RDLP_ERROR_FORMAT_UNAVAILABLE = -420,
  RDLP_ERROR_AUTHENTICATION_REQUIRED = -430,
  RDLP_ERROR_COOKIES_UNREADABLE = -440,
  RDLP_ERROR_COOKIES_REJECTED = -450,

  RDLP_ERROR_EJS_ASSETS_MISSING = -510,
  RDLP_ERROR_EJS_ASSETS_CORRUPT = -520,
  RDLP_ERROR_EJS_TIMEOUT = -530,
  RDLP_ERROR_EJS_EXCEPTION = -540,
  RDLP_ERROR_EJS_INVALID_RESULT = -550,
  RDLP_ERROR_EJS_SIGNATURE_FAILED = -560,
  RDLP_ERROR_EJS_N_TRANSFORM_FAILED = -570,

  RDLP_ERROR_DESTINATION_EXISTS = -610,
  RDLP_ERROR_STORAGE_IO = -620,
  RDLP_ERROR_MEDIA_NOT_MP4 = -630,
  RDLP_ERROR_MUX_INVALID_INPUT = -640,
  RDLP_ERROR_MUX_FAILED = -650,
  RDLP_ERROR_CLEANUP_FAILED = -660,

  RDLP_ERROR_CANCELLED = -710,
  RDLP_ERROR_CONTEXT_BUSY = -720,

  RDLP_ERROR_INTERNAL = -910
} rdlp_error_code;

typedef enum {
  RDLP_ERROR_CATEGORY_NONE = 0,
  RDLP_ERROR_CATEGORY_INPUT = 1,
  RDLP_ERROR_CATEGORY_RESOURCE = 2,
  RDLP_ERROR_CATEGORY_TRANSPORT = 3,
  RDLP_ERROR_CATEGORY_SERVICE = 4,
  RDLP_ERROR_CATEGORY_EJS = 5,
  RDLP_ERROR_CATEGORY_MEDIA = 6,
  RDLP_ERROR_CATEGORY_OPERATION = 7,
  RDLP_ERROR_CATEGORY_INTERNAL = 9
} rdlp_error_category_code;

typedef struct rdlp_error {
  size_t struct_size;
  rdlp_error_code code;
  /* Actual HTTP response status (for example, 403), or zero if unavailable.
   * Distinct from the negative RDLP_ERROR_HTTP_STATUS library error code. */
  long http_status;
  /* Transport-specific diagnostic code; libcurl uses CURLcode (0 = CURLE_OK).
   * A completed HTTP exchange can have transport code 0 and HTTP status 403. */
  int transport_code;
  int retryable;
  /* Human-readable diagnostic; use code and http_status for program logic. */
  char message[256];
} rdlp_error;

typedef enum {
  RDLP_EVENT_LOADING_CONFIGURATION = 0,
  RDLP_EVENT_FETCHING_BOOTSTRAP = 1,
  RDLP_EVENT_REQUESTING_METADATA = 2,
  RDLP_EVENT_LOADING_PLAYER_JAVASCRIPT = 3,
  RDLP_EVENT_SOLVING_CHALLENGES = 4,
  RDLP_EVENT_SELECTING_FORMATS = 5,
  RDLP_EVENT_ENUMERATING_PLAYLIST = 6,
  RDLP_EVENT_OTHER = 7,
  RDLP_EVENT_REFRESHING_METADATA = 8,
  RDLP_EVENT_AUTHENTICATING = 9
} rdlp_event_type;

typedef struct {
  size_t struct_size;
  rdlp_event_type type;
  uint64_t completed_bytes;
  uint64_t expected_bytes;
  /* Human-readable diagnostic for this event, for example which InnerTube
   * client produced the selection and whether the request used account
   * authentication. Empty when unavailable. Valid when struct_size covers
   * this field; older callers may ignore it. */
  char message[256];
} rdlp_event;

typedef void (*rdlp_event_callback)(const rdlp_event *event, void *context);
typedef int (*rdlp_cancel_callback)(void *context);
typedef int64_t (*rdlp_clock_callback)(void *context);

typedef struct {
  const char *name;
  const char *value;
} rdlp_http_header;

typedef enum {
  RDLP_HTTP_GET = 0,
  RDLP_HTTP_POST = 1,
  RDLP_HTTP_HEAD = 2
} rdlp_http_method;

typedef struct {
  size_t struct_size;
  rdlp_http_method method;
  const char *url;
  const rdlp_http_header *headers;
  size_t header_count;
  const void *body;
  size_t body_length;
  size_t maximum_response_bytes;
  unsigned long timeout_milliseconds;
  rdlp_cancel_callback cancel_callback;
  void *cancel_context;
} rdlp_transport_request;

typedef struct {
  size_t struct_size;
  long http_status;
  int transport_code;
  const void *data;
  size_t data_length;
} rdlp_transport_response;

typedef rdlp_error_code (*rdlp_transport_send_callback)(
    void *context, const rdlp_transport_request *request,
    rdlp_transport_response *response, rdlp_error *error);

typedef struct rdlp_transport {
  size_t struct_size;
  rdlp_transport_send_callback send;
  void *context;
} rdlp_transport;

typedef struct {
  size_t struct_size;
  const char *cache_directory;
  const char *ca_bundle_path;
  const char *ejs_asset_directory;
  unsigned long network_timeout_milliseconds;
  size_t ejs_memory_limit_bytes;
  size_t ejs_stack_limit_bytes;
  rdlp_event_callback event_callback;
  rdlp_cancel_callback cancel_callback;
  void *callback_context;
  const rdlp_transport *transport;
  rdlp_clock_callback clock_callback;
  void *clock_context;
} rdlp_config;

typedef struct {
  size_t struct_size;
  const char *format_expression;
  const char *cookie_file;
  const void *cookie_data;
  size_t cookie_data_length;
  int include_format_inventory;
  int maximum_height;
  int prefer_adaptive;
} rdlp_resolve_options;

typedef struct {
  size_t struct_size;
  const char *cookie_file;
  const void *cookie_data;
  size_t cookie_data_length;
} rdlp_playlist_options;

RDLP_API const char *rdlp_version_string(void);
RDLP_API const char *rdlp_error_name(rdlp_error_code code);
RDLP_API rdlp_error_category_code
rdlp_error_category(rdlp_error_code code);
RDLP_API int rdlp_error_is_retryable(rdlp_error_code code);
RDLP_API rdlp_error_code rdlp_context_create(const rdlp_config *config,
                                             rdlp_context **context,
                                             rdlp_error *error);
RDLP_API void rdlp_context_destroy(rdlp_context *context);

RDLP_API rdlp_error_code rdlp_parse_video_id(const char *input,
                                             char video_id[12],
                                             rdlp_error *error);
RDLP_API rdlp_error_code rdlp_parse_playlist_id(const char *input,
                                                char *playlist_id,
                                                size_t playlist_id_size,
                                                rdlp_error *error);
RDLP_API int rdlp_format_expression_valid(const char *expression);
RDLP_API int rdlp_is_playlist_collection_input(const char *input);
RDLP_API rdlp_error_code rdlp_resolve_video(
    rdlp_context *context, const char *input,
    const rdlp_resolve_options *options, rdlp_selection **selection,
    rdlp_error *error);
RDLP_API rdlp_error_code rdlp_list_playlist(
    rdlp_context *context, const char *input,
    const rdlp_playlist_options *options, rdlp_playlist **playlist,
    rdlp_error *error);
RDLP_API rdlp_error_code rdlp_list_playlist_collection(
    rdlp_context *context, const char *input,
    const rdlp_playlist_options *options,
    rdlp_playlist_collection **collection, rdlp_error *error);

RDLP_API void rdlp_selection_destroy(rdlp_selection *selection);
RDLP_API const char *rdlp_selection_video_id(const rdlp_selection *selection);
RDLP_API const char *rdlp_selection_title(const rdlp_selection *selection);
RDLP_API const char *rdlp_selection_format_id(const rdlp_selection *selection);
RDLP_API int rdlp_selection_is_adaptive(const rdlp_selection *selection);
RDLP_API size_t rdlp_selection_media_count(const rdlp_selection *selection);
RDLP_API const char *rdlp_selection_media_url(const rdlp_selection *selection,
                                              size_t media_index);
RDLP_API const char *rdlp_selection_media_mime_type(
    const rdlp_selection *selection, size_t media_index);
RDLP_API int rdlp_selection_media_itag(const rdlp_selection *selection,
                                       size_t media_index);
RDLP_API int rdlp_selection_media_width(const rdlp_selection *selection,
                                        size_t media_index);
RDLP_API int rdlp_selection_media_height(const rdlp_selection *selection,
                                         size_t media_index);
/* 1 when the media URL names an HLS media playlist (fragmented MP4 with an
   EXT-X-MAP init segment) instead of a direct media URL. Custom transports
   must follow the playlist, init, and segment chain; rdlp_download_selection
   performs that fetch itself. 0 for direct URLs. */
RDLP_API int rdlp_selection_media_is_hls(const rdlp_selection *selection,
                                         size_t media_index);
RDLP_API int64_t rdlp_selection_media_content_length(
    const rdlp_selection *selection, size_t media_index);
RDLP_API int rdlp_selection_media_fps(const rdlp_selection *selection,
                                      size_t media_index);
RDLP_API int rdlp_selection_media_audio_channels(
    const rdlp_selection *selection, size_t media_index);
/* Borrowed YouTube language tag (e.g. en or pt-BR), or NULL when unknown. */
RDLP_API const char *rdlp_selection_media_audio_language(
    const rdlp_selection *selection, size_t media_index);
RDLP_API size_t rdlp_selection_media_header_count(
    const rdlp_selection *selection, size_t media_index);
RDLP_API const rdlp_http_header *rdlp_selection_media_header(
    const rdlp_selection *selection, size_t media_index, size_t header_index);
RDLP_API size_t rdlp_selection_format_count(const rdlp_selection *selection);
RDLP_API int rdlp_selection_format_itag(const rdlp_selection *selection,
                                        size_t format_index);
RDLP_API const char *rdlp_selection_format_mime_type(
    const rdlp_selection *selection, size_t format_index);
RDLP_API int rdlp_selection_format_width(const rdlp_selection *selection,
                                         size_t format_index);
RDLP_API int rdlp_selection_format_height(const rdlp_selection *selection,
                                          size_t format_index);
RDLP_API int rdlp_selection_format_fps(const rdlp_selection *selection,
                                       size_t format_index);
RDLP_API int rdlp_selection_format_has_video(const rdlp_selection *selection,
                                             size_t format_index);
RDLP_API int rdlp_selection_format_has_audio(const rdlp_selection *selection,
                                             size_t format_index);
RDLP_API int rdlp_selection_format_is_supported(
    const rdlp_selection *selection, size_t format_index);

RDLP_API void rdlp_playlist_destroy(rdlp_playlist *playlist);
RDLP_API const char *rdlp_playlist_id(const rdlp_playlist *playlist);
RDLP_API const char *rdlp_playlist_title(const rdlp_playlist *playlist);
RDLP_API size_t rdlp_playlist_entry_count(const rdlp_playlist *playlist);
RDLP_API const char *rdlp_playlist_entry_video_id(
    const rdlp_playlist *playlist, size_t entry_index);
RDLP_API const char *rdlp_playlist_entry_title(const rdlp_playlist *playlist,
                                               size_t entry_index);
RDLP_API size_t rdlp_playlist_entry_index(const rdlp_playlist *playlist,
                                          size_t entry_index);

/* Optional data copied from existing playlist responses; no per-video requests.
 * Strings are borrowed until rdlp_playlist_destroy; absent/invalid entries
 * return NULL. Publication text may be relative and descriptions truncated.
 * Numeric getters return 1 when present (including zero), 0 otherwise and
 * leave the output untouched. A NULL output also returns 0. Counts are exact,
 * never expanded from abbreviated labels. Indices are zero based.
 */
RDLP_API const char *rdlp_playlist_entry_channel(
    const rdlp_playlist *playlist, size_t entry_index);
RDLP_API const char *rdlp_playlist_entry_channel_id(
    const rdlp_playlist *playlist, size_t entry_index);
RDLP_API const char *rdlp_playlist_entry_view_count_text(
    const rdlp_playlist *playlist, size_t entry_index);
RDLP_API const char *rdlp_playlist_entry_published_text(
    const rdlp_playlist *playlist, size_t entry_index);
RDLP_API const char *rdlp_playlist_entry_description_snippet(
    const rdlp_playlist *playlist, size_t entry_index);
RDLP_API int rdlp_playlist_entry_duration(
    const rdlp_playlist *playlist, size_t entry_index, uint64_t *value);
RDLP_API int rdlp_playlist_entry_view_count(
    const rdlp_playlist *playlist, size_t entry_index, uint64_t *value);
/* Duration is seconds. Thumbnail URLs are not fetched; count is zero if absent. */
RDLP_API size_t rdlp_playlist_entry_thumbnail_count(
    const rdlp_playlist *playlist, size_t entry_index);
RDLP_API const char *rdlp_playlist_entry_thumbnail_url(
    const rdlp_playlist *playlist, size_t entry_index, size_t thumbnail_index);

RDLP_API void rdlp_playlist_collection_destroy(
    rdlp_playlist_collection *collection);
RDLP_API size_t rdlp_playlist_collection_count(
    const rdlp_playlist_collection *collection);
RDLP_API const char *rdlp_playlist_collection_id(
    const rdlp_playlist_collection *collection, size_t playlist_index);
RDLP_API const char *rdlp_playlist_collection_title(
    const rdlp_playlist_collection *collection, size_t playlist_index);
RDLP_API size_t rdlp_playlist_collection_index(
    const rdlp_playlist_collection *collection, size_t playlist_index);

#ifdef __cplusplus
}
#endif

#endif
