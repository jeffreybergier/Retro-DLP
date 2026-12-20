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
  player_url = yt_copy_string(bootstrap_player_url);
  if (player_url == NULL)
    player_url = yt_webpage_player_url_from_document(document);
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

static int stop_client_search(YTHttpSession *session, YTStatus status);

static YTStatus resolve_exact_selection_document(
    YTHttpSession *session, cJSON *document, const char *video_id,
    const char *bootstrap_player_url, const YTInnertubeClient *client,
    const char *format_expression, int limit, YTMediaSelection *result,
    int *matched_rung, YTProgressCallback progress, void *progress_opaque) {
  YTStatus status;
  char *player_url;
  char *player_source;
  status = yt_formats_select_exact_before(session, document, NULL, client,
      format_expression, limit, 0, result, matched_rung);
  if (status != YT_ERR_JS_CHALLENGE)
    return status;
  player_url = yt_copy_string(bootstrap_player_url);
  if (player_url == NULL)
    player_url = yt_webpage_player_url_from_document(document);
  if (player_url == NULL) {
    report_progress(progress, progress_opaque,
                    "fetching fallback player information");
    status = yt_webpage_load_player_url(session, video_id, &player_url);
  } else {
    status = YT_OK;
  }
  player_source = NULL;
  if (status == YT_OK) {
    report_progress(progress, progress_opaque,
                    "loading player JavaScript for URL challenges");
    status = yt_challenges_load_player(session, player_url, &player_source);
  }
  free(player_url);
  if (status != YT_OK) {
    if (!stop_client_search(session, status)) {
      YTStatus fallback = yt_formats_select_exact_before(
          session, document, NULL, client, format_expression, limit, 1,
          result, matched_rung);
      if (fallback == YT_OK || fallback == YT_ERR_OUT_OF_MEMORY)
        return fallback;
    }
    return status;
  }
  report_progress(progress, progress_opaque, "solving media URL challenges");
  status = yt_formats_select_exact_before(session, document, player_source,
      client, format_expression, limit, 0, result, matched_rung);
  free(player_source);
  return status;
}

/* A complete rung retains the video/audio URLs and metadata from the same
   response, and equal-rung ties go to the earlier response. The resolver
   now runs the authenticated MWEB fast path first, then the anonymous
   client union, then the authenticated improvement pass, so the fast-path
   selection is the incumbent that later phases may only strictly improve
   (rung < best_rung replaces; equal or worse rungs are discarded). */
#define YT_RUNG_HLS (INT_MAX - 1)

typedef struct {
  YTStatus status;
  YTHttpDiagnostic diagnostic;
  int priority;
} ResolveFailure;

static void remember_failure(YTHttpSession *session, ResolveFailure *failure,
                             YTStatus status, int priority) {
  if (priority <= failure->priority)
    return;
  failure->status = status;
  failure->priority = priority;
  yt_http_session_diagnostic(session, &failure->diagnostic);
}

static int stop_client_search(YTHttpSession *session, YTStatus status) {
  YTHttpDiagnostic diagnostic;
  if (status == YT_ERR_CANCELLED || status == YT_ERR_OUT_OF_MEMORY ||
      status == YT_ERR_NETWORK || status == YT_ERR_TRANSPORT_TIMEOUT ||
      status == YT_ERR_CERTIFICATE_BUNDLE)
    return 1;
  if (status != YT_ERR_HTTP)
    return 0;
  yt_http_session_diagnostic(session, &diagnostic);
  return diagnostic.http_status == 429 || diagnostic.http_status >= 500;
}

/* mweb_only restricts the client loop to the MWEB client for the
   authenticated fast path; 0 walks the full anonymous-visible chain. */
static YTStatus resolve_phase(YTHttpSession *session, YTAccountContext *account,
                              const char *video_id, const char *expression,
                              int max_height, int try_adaptive,
                              YTMediaSelection *best, int *best_rung,
                              ResolveFailure *failure,
                              YTProgressCallback progress, void *opaque,
                              int mweb_only) {
  char *version = NULL;
  char *player_url = NULL;
  char *visitor = NULL;
  int signature_timestamp = 0;
  size_t index;
  YTStatus status;

  report_progress(progress, opaque, "fetching web player configuration");
  status = yt_webpage_load_video_bootstrap(session, account, video_id, &version,
                                          &signature_timestamp, &player_url,
                                          &visitor);
  if (stop_client_search(session, status))
    goto done;
  /* Missing or malformed bootstrap markup is advisory. */
  status = YT_OK;
  for (index = 0; index < yt_innertube_client_count(); ++index) {
    YTInnertubeClient client;
    YTMediaSelection attempt;
    cJSON *document = NULL;
    char message[128];
    int rung = 0;
    if (yt_innertube_client_at(index, &client) != YT_OK)
      continue;
    if (mweb_only && strcmp(client.name, "MWEB") != 0)
      continue;
    if (version != NULL && strcmp(client.name, "MWEB") == 0)
      yt_copy_field(client.version, sizeof(client.version), version);
    snprintf(message, sizeof(message), "requesting video metadata with client %s",
             client.name);
    report_progress(progress, opaque, message);
    status = yt_innertube_call_player(session, account, video_id, visitor,
                                      &client, signature_timestamp, &document);
    if (status != YT_OK) {
      if (stop_client_search(session, status))
        goto done;
      snprintf(message, sizeof(message), "client %s failed: %s",
               client.name, yt_status_string(status));
      report_progress(progress, opaque, message);
      remember_failure(session, failure, status, 1);
      continue;
    }

    memset(&attempt, 0, sizeof(attempt));
    if (visitor == NULL) {
      const char *value = yt_json_string(cJSON_GetObjectItemCaseSensitive(
          document, "responseContext"), "visitorData");
      if (value != NULL) {
        visitor = yt_copy_string(value);
        if (visitor == NULL) {
          cJSON_Delete(document);
          status = YT_ERR_OUT_OF_MEMORY;
          goto done;
        }
      }
    }
    report_progress(progress, opaque, "selecting requested formats");
    if (expression != NULL) {
      status = resolve_exact_selection_document(
          session, document, video_id, player_url, &client, expression,
          *best_rung, &attempt, &rung, progress, opaque);
    } else {
      status = resolve_player_selection_document(
          session, document, video_id, player_url, &client, max_height,
          try_adaptive, &attempt, progress, opaque);
      if (status == YT_OK) {
        char format[64];
        if (attempt.adaptive)
          snprintf(format, sizeof(format), "%d+%d", attempt.video.itag,
                   attempt.audio.itag);
        else
          snprintf(format, sizeof(format), "%d", attempt.video.itag);
        attempt.format_id = yt_copy_string(format);
        if (attempt.format_id == NULL)
          status = YT_ERR_OUT_OF_MEMORY;
        rung = try_adaptive && !attempt.adaptive ? 1 : 0;
      }
    }
    if (status != YT_OK && !stop_client_search(session, status)) {
      snprintf(message, sizeof(message), "client %s failed: %s",
               client.name, yt_status_string(status));
      report_progress(progress, opaque, message);
      remember_failure(session, failure, status,
          status == YT_ERR_UNAVAILABLE ? 2 :
          (status == YT_ERR_FORMAT_UNAVAILABLE ||
           status == YT_ERR_NO_PROGRESSIVE_MP4) ? 3 : 4);
      if (status != YT_ERR_UNAVAILABLE && *best_rung > YT_RUNG_HLS) {
        YTStatus hls_status = yt_hls_try_selection(session, document, &client,
                                                    max_height, &attempt);
        if (hls_status == YT_OK || stop_client_search(session, hls_status))
          status = hls_status;
        rung = YT_RUNG_HLS;
      }
    }
    if (status == YT_OK && rung < *best_rung) {
      status = yt_formats_attach_metadata(document, video_id, &attempt);
      if (status == YT_OK) {
        yt_media_selection_free(best);
        *best = attempt;
        memset(&attempt, 0, sizeof(attempt));
        *best_rung = rung;
        snprintf(message, sizeof(message), "client %s succeeded (%s)",
                 client.name,
                 account != NULL ? "authenticated" : "anonymous");
        report_progress(progress, opaque, message);
      }
    }
    yt_media_selection_free(&attempt);
    cJSON_Delete(document);
    if (*best_rung == 0 || stop_client_search(session, status))
      goto done;
  }
  status = YT_OK;

done:
  free(version);
  free(player_url);
  free(visitor);
  return status;
}

YTStatus yt_resolver_resolve(YTHttpSession *session, const char *input,
                             const char *cookie_file, const void *cookie_data,
                             size_t cookie_data_length, int max_height,
                             int try_adaptive, YTMediaSelection *result,
                             const char *format_expression,
                             YTProgressCallback progress, void *opaque) {
  char video_id[12];
  char failure_key[65];
  YTInnertubeClient chain_identity;
  YTAccountContext account;
  ResolveFailure failure;
  YTStatus status;
  int best_rung = INT_MAX;
  int have_credentials = cookie_file != NULL || cookie_data != NULL;

  if (format_expression != NULL && !yt_format_expression_valid(format_expression))
    return YT_ERR_INVALID_FORMAT;
  if (session == NULL || result == NULL || max_height <= 0 ||
      (cookie_file != NULL && (cookie_file[0] == '\0' || cookie_data != NULL)) ||
      ((cookie_data == NULL) != (cookie_data_length == 0)) ||
      (try_adaptive && max_height != 720 && max_height != 1080))
    return YT_ERR_INVALID_RESPONSE;
  memset(result, 0, sizeof(*result));
  memset(&account, 0, sizeof(account));
  memset(&failure, 0, sizeof(failure));
  failure.status = YT_ERR_NO_PROGRESSIVE_MP4;
  status = yt_extract_video_id(input, video_id);
  if (status != YT_OK)
    return status;

  yt_innertube_chain_identity(&chain_identity);
  if (format_expression != NULL)
    yt_failure_cache_exact_key(video_id, &chain_identity, have_credentials,
                               format_expression, failure_key);
  else
    yt_failure_cache_key(video_id, &chain_identity, have_credentials,
                         max_height, try_adaptive, failure_key);
  if (yt_failure_cache_load(session, failure_key, &status))
    return status;

  /* Retro-DLP-specific heuristic (observed YouTube throttling, not an
     upstream protocol rule): downloads of the anonymous client-chain
     formats are heavily throttled, but MWEB player responses with account
     authentication yield unthrottled URLs. When credentials are
     configured, try authenticated MWEB first; if it does not produce the
     top rung, fall back to the anonymous-first client union and keep the
     authenticated improvement pass. */
  if (have_credentials) {
    report_progress(progress, opaque, "using authenticated YouTube cookies");
    status = yt_http_session_set_cookies(session, cookie_file, cookie_data,
                                         cookie_data_length);
    if (status == YT_OK)
      status = yt_account_context_load_cookies(session, cookie_file, &account);
    if (status == YT_OK) {
      status = resolve_phase(session, &account, video_id, format_expression,
                             max_height, try_adaptive, result, &best_rung,
                             &failure, progress, opaque, 1);
      if (status == YT_OK && best_rung == 0) {
        yt_account_context_free(&account);
        yt_failure_cache_clear(session, failure_key);
        return YT_OK;
      }
      if (status == YT_ERR_CANCELLED || status == YT_ERR_OUT_OF_MEMORY) {
        yt_account_context_free(&account);
        return status;
      }
      /* Fast path failed or found only a below-top-rung selection: keep
         the loaded account and its selection (later rungs only improve),
         and clear the cookie jar so the anonymous fallback stays truly
         anonymous. */
      yt_http_session_set_cookies(session, NULL, NULL, 0);
    } else {
      memset(&account, 0, sizeof(account));
      yt_http_session_set_cookies(session, NULL, NULL, 0);
    }
  }
  status = resolve_phase(session, NULL, video_id, format_expression,
                         max_height, try_adaptive, result, &best_rung,
                         &failure, progress, opaque, 0);
  if (status == YT_OK && best_rung != 0 && have_credentials) {
    /* Re-set the jar: it was cleared before the anonymous phase. Loading
       cookies again into an already-authenticated account would leak (the
       parser memsets without freeing); a failed first load already freed
       its own cookies, so the guard is safe both ways. */
    status = yt_http_session_set_cookies(session, cookie_file, cookie_data,
                                         cookie_data_length);
    if (status == YT_OK && !account.authenticated)
      status = yt_account_context_load_cookies(session, cookie_file, &account);
    if (status == YT_OK) {
      report_progress(progress, opaque, "using authenticated YouTube cookies");
      status = resolve_phase(session, &account, video_id, format_expression,
                             max_height, try_adaptive, result, &best_rung,
                             &failure, progress, opaque, 0);
    }
  }
  yt_account_context_free(&account);

  if (best_rung != INT_MAX && status != YT_ERR_CANCELLED &&
      status != YT_ERR_OUT_OF_MEMORY) {
    yt_failure_cache_clear(session, failure_key);
    return YT_OK;
  }
  if (status == YT_OK) {
    status = failure.status;
    yt_http_session_restore_diagnostic(session, &failure.diagnostic);
    yt_failure_cache_remember(session, failure_key, status);
  }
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
