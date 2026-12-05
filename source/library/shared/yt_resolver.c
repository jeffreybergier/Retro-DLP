#include "yt_resolver.h"

#include <ctype.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>

#include "cJSON.h"
#include "yt_challenges.h"
#include "yt_failure_cache.h"
#include "yt_formats.h"
#include "yt_hls.h"
#include "yt_http.h"
#include "yt_innertube.h"
#include "yt_session.h"
#include "yt_util.h"
#include "yt_webpage.h"

#define YT_USER_AGENT YT_INNERTUBE_DEFAULT_USER_AGENT
const char *yt_resolver_user_agent(void) { return YT_USER_AGENT; }

static int is_video_id_character(char value) {
  return isalnum((unsigned char)value) || value == '-' || value == '_';
}

static int copy_candidate(const char *candidate, char video_id[12]) {
  size_t index;

  if (candidate == NULL)
    return 0;
  for (index = 0; index < 11; ++index) {
    if (candidate[index] == '\0' || !is_video_id_character(candidate[index]))
      return 0;
    video_id[index] = candidate[index];
  }
  if (is_video_id_character(candidate[11]))
    return 0;
  video_id[11] = '\0';
  return 1;
}

static int host_equals(const char *host, size_t host_length,
                       const char *expected) {
  size_t expected_length;

  expected_length = strlen(expected);
  return host_length == expected_length &&
         strncasecmp(host, expected, host_length) == 0;
}

static int is_youtube_host(const char *host, size_t host_length) {
  static const char suffix[] = ".youtube.com";
  size_t suffix_length;

  if (host_equals(host, host_length, "youtube.com") ||
      host_equals(host, host_length, "youtube-nocookie.com") ||
      host_equals(host, host_length, "www.youtube-nocookie.com"))
    return 1;
  suffix_length = sizeof(suffix) - 1;
  return host_length > suffix_length &&
         strncasecmp(host + host_length - suffix_length, suffix,
                     suffix_length) == 0;
}

static int copy_query_video_id(const char *query, char video_id[12]) {
  const char *candidate;

  while (query != NULL && *query != '\0' && *query != '#') {
    if ((query[0] == '?' || query[0] == '&') && query[1] == 'v' &&
        query[2] == '=' && copy_candidate(query + 3, video_id))
      return 1;
    candidate = strchr(query + 1, '&');
    query = candidate;
  }
  return 0;
}

YTStatus yt_extract_video_id(const char *input, char video_id[12]) {
  const char *authority;
  const char *host_end;
  const char *path;
  const char *port;
  size_t host_length;

  if (input == NULL || video_id == NULL)
    return YT_ERR_INVALID_VIDEO_ID;
  if (copy_candidate(input, video_id))
    return YT_OK;

  if (strncmp(input, "https://", 8) == 0)
    authority = input + 8;
  else if (strncmp(input, "http://", 7) == 0)
    authority = input + 7;
  else
    return YT_ERR_INVALID_VIDEO_ID;

  path = strpbrk(authority, "/?#");
  if (path == NULL || path == authority || memchr(authority, '@',
                                                   (size_t)(path - authority)))
    return YT_ERR_INVALID_VIDEO_ID;
  host_end = path;
  port = (const char *)memchr(authority, ':', (size_t)(path - authority));
  if (port != NULL)
    host_end = port;
  host_length = (size_t)(host_end - authority);

  if (host_equals(authority, host_length, "youtu.be") && path[0] == '/' &&
      copy_candidate(path + 1, video_id))
    return YT_OK;
  if (!is_youtube_host(authority, host_length))
    return YT_ERR_INVALID_VIDEO_ID;
  if (strncmp(path, "/shorts/", 8) == 0 &&
      copy_candidate(path + 8, video_id))
    return YT_OK;
  if (strncmp(path, "/embed/", 7) == 0 && copy_candidate(path + 7, video_id))
    return YT_OK;
  if (strncmp(path, "/v/", 3) == 0 && copy_candidate(path + 3, video_id))
    return YT_OK;
  if (copy_query_video_id(strchr(path, '?'), video_id))
    return YT_OK;
  return YT_ERR_INVALID_VIDEO_ID;
}

static void report_progress(YTProgressCallback progress, void *opaque,
                            const char *message) {
  if (progress != NULL)
    progress(message, opaque);
}

static YTStatus resolve_player_selection_document(
    YTHttpSession *session, cJSON *document, const char *video_id,
    const char *bootstrap_player_url, const YTInnertubeClient *client,
    int max_height, int try_adaptive, YTMediaSelection *result,
    YTProgressCallback progress, void *progress_opaque) {
  YTStatus status;
  char *player_url;
  char *player_source;

  status = yt_formats_select(session, document, NULL, client, max_height,
                             try_adaptive, result);
  if (status != YT_ERR_JS_CHALLENGE)
    return status;
  player_url = yt_webpage_player_url_from_document(document);
  if (player_url == NULL)
    player_url = yt_copy_string(bootstrap_player_url);
  if (player_url == NULL) {
    report_progress(progress, progress_opaque,
                    "fetching fallback player information");
    status = yt_webpage_load_player_url(session, video_id, &player_url);
    if (status != YT_OK)
      return status;
  }
  player_source = NULL;
  report_progress(progress, progress_opaque,
                  "loading player JavaScript for URL challenges");
  status = yt_challenges_load_player(session, player_url, &player_source);
  free(player_url);
  if (status != YT_OK)
    return status;
  report_progress(progress, progress_opaque, "solving media URL challenges");
  status = yt_formats_select(session, document, player_source, client,
                             max_height, try_adaptive, result);
  free(player_source);
  return status;
}

static YTStatus resolve_exact_selection_document(
    YTHttpSession *session, cJSON *document, const char *video_id,
    const char *bootstrap_player_url, const YTInnertubeClient *client,
    const char *format_expression, YTMediaSelection *result, int *matched_rung,
    YTProgressCallback progress, void *progress_opaque) {
  YTStatus status;
  char *player_url;
  char *player_source;
  status = yt_formats_select_exact(session, document, NULL, client,
                                   format_expression, result, matched_rung);
  if (status != YT_ERR_JS_CHALLENGE)
    return status;
  player_url = yt_webpage_player_url_from_document(document);
  if (player_url == NULL)
    player_url = yt_copy_string(bootstrap_player_url);
  if (player_url == NULL) {
    report_progress(progress, progress_opaque,
                    "fetching fallback player information");
    status = yt_webpage_load_player_url(session, video_id, &player_url);
    if (status != YT_OK)
      return status;
  }
  player_source = NULL;
  report_progress(progress, progress_opaque,
                  "loading player JavaScript for URL challenges");
  status = yt_challenges_load_player(session, player_url, &player_source);
  free(player_url);
  if (status != YT_OK)
    return status;
  report_progress(progress, progress_opaque, "solving media URL challenges");
  status = yt_formats_select_exact(session, document, player_source, client,
                                   format_expression, result, matched_rung);
  free(player_source);
  return status;
}

/* Rank of an HLS-manifest selection: worse than every direct rung. */
#define YT_RESOLVE_RUNG_HLS 0x7ffffff0

typedef struct {
  int rank;
  int has;
  int adaptive;
  YTMediaRequest video;
  YTMediaRequest audio;
  char *format_id;
} BestStreams;

static void best_streams_clear(BestStreams *best) {
  if (best == NULL || !best->has)
    return;
  yt_media_request_free(&best->video);
  yt_media_request_free(&best->audio);
  free(best->format_id);
  memset(best, 0, sizeof(*best));
}

/* Takes ownership of the stream fields out of selection. */
static void best_streams_offer(BestStreams *best, YTMediaSelection *selection,
                               int rank) {
  BestStreams next;
  memset(&next, 0, sizeof(next));
  next.rank = rank;
  next.has = 1;
  next.adaptive = selection->adaptive;
  next.video = selection->video;
  next.audio = selection->audio;
  next.format_id = selection->format_id;
  memset(&selection->video, 0, sizeof(selection->video));
  memset(&selection->audio, 0, sizeof(selection->audio));
  selection->adaptive = 0;
  selection->format_id = NULL;
  best_streams_clear(best);
  *best = next;
}

static void discard_attempt_streams(YTMediaSelection *selection) {
  yt_media_request_free(&selection->video);
  yt_media_request_free(&selection->audio);
  free(selection->format_id);
  memset(selection, 0, sizeof(*selection));
}

static void best_streams_finalize(BestStreams *best, YTMediaSelection *result) {
  result->video = best->video;
  result->audio = best->audio;
  result->adaptive = best->adaptive;
  result->format_id = best->format_id;
  memset(&best->video, 0, sizeof(best->video));
  memset(&best->audio, 0, sizeof(best->audio));
  best->adaptive = 0;
  best->format_id = NULL;
  best->has = 0;
}

static int document_playability_ok(const cJSON *document) {
  cJSON *playability;
  const char *status;
  playability = cJSON_GetObjectItemCaseSensitive((cJSON *)document,
                                                 "playabilityStatus");
  status = yt_json_string(playability, "status");
  return status != NULL && strcmp(status, "OK") == 0;
}

static void clear_attached_metadata(YTMediaSelection *result) {
  size_t index;
  free(result->video_id);
  free(result->title);
  for (index = 0; index < result->format_count; ++index)
    yt_format_info_free(&result->formats[index]);
  free(result->formats);
  result->video_id = NULL;
  result->title = NULL;
  result->formats = NULL;
  result->format_count = 0;
}

YTStatus yt_resolver_resolve(YTHttpSession *session, const char *input,
                             const char *cookie_file, int max_height,
                             int try_adaptive, YTMediaSelection *result,
                             const char *format_expression, int list_only,
                             YTProgressCallback progress,
                             void *progress_opaque) {
  char video_id[12];
  char failure_key[65];
  char progress_message[128];
  YTInnertubeClient client;
  YTInnertubeClient chain_identity;
  cJSON *document;
  cJSON *response_context;
  const char *visitor_data;
  char *visitor_copy;
  char *mweb_client_version;
  char *bootstrap_player_url;
  int signature_timestamp;
  int authenticated_available;
  int phase;
  int rung;
  int playable;
  int metadata_playable;
  size_t client_index;
  size_t client_count;
  int metadata_attached;
  YTStatus status;
  YTStatus last_status;
  YTAccountContext account;
  YTAccountContext anonymous;
  BestStreams best;
  YTMediaSelection attempt;

  if (!list_only && format_expression != NULL &&
      !yt_format_expression_valid(format_expression))
    return YT_ERR_INVALID_FORMAT;
  if (session == NULL || result == NULL || max_height <= 0 ||
      (cookie_file != NULL && cookie_file[0] == '\0') ||
      (try_adaptive && max_height != 720 && max_height != 1080))
    return YT_ERR_INVALID_RESPONSE;
  memset(result, 0, sizeof(*result));
  memset(&account, 0, sizeof(account));
  memset(&anonymous, 0, sizeof(anonymous));
  memset(&best, 0, sizeof(best));
  best.rank = INT_MAX;
  document = NULL;
  visitor_copy = NULL;
  mweb_client_version = NULL;
  bootstrap_player_url = NULL;
  status = yt_extract_video_id(input, video_id);
  if (status != YT_OK)
    return status;
  authenticated_available =
      (cookie_file != NULL || yt_http_session_has_cookies(session));
  report_progress(progress, progress_opaque, "loading client configuration");
  yt_innertube_chain_identity(&chain_identity);
  client_count = yt_innertube_client_count();
  signature_timestamp = 0;
  report_progress(progress, progress_opaque,
                  "fetching web player configuration");
  status = yt_webpage_load_mweb_bootstrap(session, &anonymous, video_id,
                                          &mweb_client_version,
                                          &signature_timestamp,
                                          &bootstrap_player_url);
  if (status == YT_ERR_NETWORK)
    goto finished;
  /* Bootstrap is advisory: bot-gated or malformed watch pages must not stop
     the TV-family clients from resolving the video. */
  status = YT_OK;

  /* Two-phase resolution (2026-12). Phase 0 asks every Innertube client
     anonymously and unions the answers; phase 1 repeats with the signed-in
     session only when no client served the top rung of the format ladder.
     Selecting from the union recovers higher rungs a single early client
     (e.g. VISIONOS answering 360p) would otherwise cap, and an empty
     authenticated streamingData can no longer mask a working anonymous
     answer. HLS manifests stay a last resort below every direct rung. */
  failure_key[0] = '\0';
  metadata_attached = 0;
  metadata_playable = 0;
  last_status = YT_ERR_NO_PROGRESSIVE_MP4;
  for (phase = 0; phase <= (authenticated_available ? 1 : 0); ++phase) {
    YTAccountContext *active = &anonymous;
    YTStatus phase_status = YT_ERR_NO_PROGRESSIVE_MP4;

    free(visitor_copy);
    visitor_copy = NULL;
    if (phase == 1) {
      status = yt_account_context_load_cookies(session, cookie_file, &account);
      if (status != YT_OK)
        goto finished;
      active = &account;
      report_progress(progress, progress_opaque,
                      "using authenticated YouTube cookies");
      report_progress(progress, progress_opaque,
                      "rechecking with authenticated session");
      {
        char *phase_version = NULL;
        char *phase_player_url = NULL;
        int phase_signature = 0;
        YTStatus bootstrap_status = yt_webpage_load_mweb_bootstrap(
            session, &account, video_id, &phase_version, &phase_signature,
            &phase_player_url);
        if (bootstrap_status == YT_ERR_NETWORK) {
          free(phase_version);
          free(phase_player_url);
          status = YT_ERR_NETWORK;
          goto finished;
        }
        if (bootstrap_status == YT_OK) {
          free(mweb_client_version);
          mweb_client_version = phase_version;
          free(bootstrap_player_url);
          bootstrap_player_url = phase_player_url;
          if (phase_signature > 0)
            signature_timestamp = phase_signature;
        } else {
          free(phase_version);
          free(phase_player_url);
        }
      }
    } else if (authenticated_available) {
      report_progress(progress, progress_opaque,
                      "requesting video anonymously before using cookies");
    }

    if (!list_only) {
      if (format_expression == NULL)
        yt_failure_cache_key(video_id, &chain_identity, active->authenticated,
                             max_height, try_adaptive, failure_key);
      else
        yt_failure_cache_exact_key(video_id, &chain_identity,
                                   active->authenticated, format_expression,
                                   failure_key);
      if (yt_failure_cache_load(session, failure_key, &status)) {
        last_status = status;
        continue;
      }
    }

    for (client_index = 0; client_index < client_count; ++client_index) {
      if (yt_innertube_client_at(client_index, &client) != YT_OK)
        continue;
      if (mweb_client_version != NULL && strcmp(client.name, "MWEB") == 0)
        yt_copy_field(client.version, sizeof(client.version),
                      mweb_client_version);
      if (client_index != 0) {
        snprintf(progress_message, sizeof(progress_message),
                 "requesting video metadata with fallback client %s",
                 client.name);
      } else {
        snprintf(progress_message, sizeof(progress_message),
                 "requesting video metadata with client %s", client.name);
      }
      report_progress(progress, progress_opaque, progress_message);
      document = NULL;
      status = yt_innertube_call_player(session, active, video_id, visitor_copy,
                                        &client, signature_timestamp, &document);
      phase_status = status;
      if (status == YT_ERR_NETWORK)
        goto finished;
      if (status != YT_OK) {
        last_status = status;
        continue;
      }
      if (visitor_copy == NULL) {
        response_context = cJSON_GetObjectItemCaseSensitive(
            document, "responseContext");
        visitor_data = yt_json_string(response_context, "visitorData");
        if (visitor_data != NULL) {
          visitor_copy = yt_copy_string(visitor_data);
          if (visitor_copy == NULL) {
            status = YT_ERR_OUT_OF_MEMORY;
            goto finished;
          }
        }
      }
      playable = document_playability_ok(document);
      if (!metadata_attached || (!metadata_playable && playable)) {
        if (metadata_attached)
          clear_attached_metadata(result);
        status = yt_formats_attach_metadata(document, video_id, result);
        if (status == YT_ERR_OUT_OF_MEMORY)
          goto finished;
        /* An empty format inventory is allowed: SABR-only responses still
           carry metadata and an HLS manifest the selector can use. */
        metadata_attached = 1;
        if (playable)
          metadata_playable = 1;
      }
      if (list_only) {
        if (metadata_playable || phase == 1) {
          status = YT_OK;
          goto phases_done;
        }
        /* Anonymous metadata was gated; retry through the authenticated
           phase before accepting a possibly wrong title. */
        break;
      }
      rung = -1;
      memset(&attempt, 0, sizeof(attempt));
      if (format_expression != NULL) {
        report_progress(progress, progress_opaque,
                        "selecting requested formats");
        status = resolve_exact_selection_document(
            session, document, video_id, bootstrap_player_url, &client,
            format_expression, &attempt, &rung, progress, progress_opaque);
      } else {
        report_progress(progress, progress_opaque,
                        try_adaptive
                            ? "selecting adaptive H.264 and AAC streams"
                            : "selecting a progressive MP4 stream");
        status = resolve_player_selection_document(
            session, document, video_id, bootstrap_player_url, &client,
            max_height, try_adaptive, &attempt, progress, progress_opaque);
        if (status == YT_OK) {
          char buffer[64];
          if (attempt.adaptive)
            snprintf(buffer, sizeof(buffer), "%d+%d", attempt.video.itag,
                     attempt.audio.itag);
          else
            snprintf(buffer, sizeof(buffer), "%d", attempt.video.itag);
          attempt.format_id = yt_copy_string(buffer);
          if (attempt.format_id == NULL)
            status = YT_ERR_OUT_OF_MEMORY;
          else
            rung = attempt.adaptive || !try_adaptive ? 0 : 1;
        }
      }
      if (status == YT_OK) {
        if (rung < best.rank)
          best_streams_offer(&best, &attempt, rung);
        else
          discard_attempt_streams(&attempt);
        if (best.rank == 0) {
          /* Top rung of the ladder matched; no further clients needed. */
          status = YT_OK;
          goto phases_done;
        }
        last_status = YT_OK;
      } else {
        discard_attempt_streams(&attempt);
        if (status == YT_ERR_OUT_OF_MEMORY || status == YT_ERR_INVALID_FORMAT)
          goto finished;
        phase_status = status;
        if (status == YT_ERR_UNAVAILABLE)
          last_status = status;
        /* HLS fallback (2026-12): a response with no usable direct-URL
           formats may still expose an HLS manifest carrying H.264/AAC
           fMP4 streams. */
        memset(&attempt, 0, sizeof(attempt));
        if (yt_hls_try_selection(session, document, &client, max_height,
                                 &attempt) == YT_OK) {
          if (YT_RESOLVE_RUNG_HLS < best.rank)
            best_streams_offer(&best, &attempt, YT_RESOLVE_RUNG_HLS);
          else
            discard_attempt_streams(&attempt);
        }
      }
      cJSON_Delete(document);
      document = NULL;
    }

    if (best.rank == 0)
      break;
    if (!list_only && failure_key[0] != '\0' &&
        phase_status != YT_ERR_FORMAT_UNAVAILABLE &&
        phase_status != YT_ERR_INVALID_FORMAT && phase_status != YT_OK &&
        phase_status != YT_ERR_NETWORK)
      yt_failure_cache_remember(session, failure_key, phase_status);
  }

phases_done:
  if (best.has) {
    best_streams_finalize(&best, result);
    status = YT_OK;
    if (failure_key[0] != '\0')
      yt_failure_cache_clear(session, failure_key);
  } else if (!list_only) {
    status = last_status;
  }

finished:
  if (document != NULL)
    cJSON_Delete(document);
  best_streams_clear(&best);
  free(visitor_copy);
  free(mweb_client_version);
  free(bootstrap_player_url);
  yt_account_context_free(&account);
  yt_account_context_free(&anonymous);
  return status;
}

void yt_media_request_free(YTMediaRequest *media) {
  if (media == NULL)
    return;
  free(media->url);
  free(media->mime_type);
  free(media->user_agent);
  free(media->audio_language);
  memset(media, 0, sizeof(*media));
}

void yt_format_info_free(YTFormatInfo *format) {
  if (format == NULL)
    return;
  free(format->mime_type);
  memset(format, 0, sizeof(*format));
}

void yt_media_selection_free(YTMediaSelection *selection) {
  size_t index;
  if (selection == NULL)
    return;
  yt_media_request_free(&selection->video);
  yt_media_request_free(&selection->audio);
  free(selection->video_id);
  free(selection->title);
  free(selection->format_id);
  for (index = 0; index < selection->format_count; ++index)
    yt_format_info_free(&selection->formats[index]);
  free(selection->formats);
  memset(selection, 0, sizeof(*selection));
}

const char *yt_status_string(YTStatus status) {
  switch (status) {
  case YT_OK:
    return "success";
  case YT_ERR_INVALID_VIDEO_ID:
    return "invalid YouTube video ID";
  case YT_ERR_OUT_OF_MEMORY:
    return "out of memory";
  case YT_ERR_NETWORK:
    return "network request failed";
  case YT_ERR_CERTIFICATE_BUNDLE:
    return "CA certificate bundle is missing beside the executable";
  case YT_ERR_HTTP:
    return "HTTP request failed";
  case YT_ERR_INVALID_RESPONSE:
    return "invalid YouTube response";
  case YT_ERR_UNAVAILABLE:
    return "video unavailable";
  case YT_ERR_NO_PROGRESSIVE_MP4:
    return "no direct progressive MP4 available";
  case YT_ERR_EJS_ASSETS_MISSING:
    return "EJS assets missing; run: retro-dlp assets install";
  case YT_ERR_JS_CHALLENGE:
    return "JavaScript challenge resolution failed";
  case YT_ERR_FILE_EXISTS:
    return "destination or partial download already exists";
  case YT_ERR_STORAGE:
    return "download storage error";
  case YT_ERR_INVALID_MEDIA:
    return "download response is not an MP4 file";
  case YT_ERR_PO_TOKEN_REQUIRED:
    return "PO token required";
  case YT_ERR_COOKIE_FILE:
    return "invalid or unreadable Netscape cookie file";
  case YT_ERR_AUTH_COOKIES_INVALID:
    return "YouTube authentication cookies are missing, expired, or invalid";
  case YT_ERR_MUX:
    return "MP4 muxing failed";
  case YT_ERR_INVALID_FORMAT:
    return "invalid format expression";
  case YT_ERR_FORMAT_UNAVAILABLE:
    return "requested format is not available";
  case YT_ERR_INVALID_PLAYLIST:
    return "invalid or unsupported YouTube playlist URL";
  case YT_ERR_CANCELLED:
    return "operation cancelled";
  case YT_ERR_TRANSPORT_TIMEOUT:
    return "transport request timed out";
  case YT_ERR_RESPONSE_TOO_LARGE:
    return "response exceeds its size limit";
  case YT_ERR_EJS_ASSETS_CORRUPT:
    return "EJS assets are corrupt";
  case YT_ERR_EJS_TIMEOUT:
    return "EJS execution deadline exceeded";
  case YT_ERR_EJS_EXCEPTION:
    return "EJS execution failed";
  case YT_ERR_EJS_INVALID_RESULT:
    return "EJS returned an invalid result";
  case YT_ERR_EJS_SIGNATURE_FAILED:
    return "EJS signature transformation failed";
  case YT_ERR_EJS_N_TRANSFORM_FAILED:
    return "EJS n transformation failed";
  }
  return "unknown error";
}
