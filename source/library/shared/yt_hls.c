#include "yt_hls.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "yt_http.h"
#include "yt_util.h"

#define YT_HLS_MAX_MANIFEST (512u * 1024u)

static char *copy_range(const char *start, size_t length) {
  char *value = (char *)malloc(length + 1);
  if (value == NULL)
    return NULL;
  if (length != 0)
    memcpy(value, start, length);
  value[length] = '\0';
  return value;
}

/* Iterates logical lines without requiring a NUL-terminated buffer. */
static int next_line(const char **cursor, const char *end, const char **line,
                     const char **line_end) {
  const char *start = *cursor;
  const char *stop;
  if (start >= end)
    return 0;
  stop = memchr(start, '\n', (size_t)(end - start));
  while (stop != NULL && stop > start && stop[-1] == '\r')
    --stop;
  *line = start;
  *line_end = stop == NULL ? end : stop;
  if (stop == NULL)
    stop = end;
  *cursor = stop == end ? end : stop + 1;
  return 1;
}

static int line_has_prefix(const char *line, const char *line_end,
                           const char *prefix) {
  size_t length = strlen(prefix);
  return (size_t)(line_end - line) >= length &&
         strncmp(line, prefix, length) == 0;
}

/* Returns the value position for a key at an attribute-list boundary
   (list start or an unquoted comma), or NULL. */
static const char *find_attribute(const char *start, const char *end,
                                  const char *key) {
  size_t key_length = strlen(key);
  int in_quotes = 0;
  const char *cursor;
  for (cursor = start; cursor < end; ++cursor) {
    int boundary;
    if (*cursor == '"')
      in_quotes = !in_quotes;
    boundary = in_quotes ? 0
                         : (cursor == start || cursor[-1] == ',' ||
                            cursor[-1] == ':');
    if (boundary && (size_t)(end - cursor) >= key_length + 1 &&
        strncmp(cursor, key, key_length) == 0 && cursor[key_length] == '=')
      return cursor + key_length + 1;
  }
  return NULL;
}

static char *attribute_value(const char *start, const char *end,
                             const char *key) {
  const char *value;
  const char *stop;
  value = find_attribute(start, end, key);
  if (value == NULL)
    return NULL;
  while (value < end && *value == ' ')
    ++value;
  if (value < end && *value == '"') {
    ++value;
    stop = value;
    while (stop < end && *stop != '"')
      ++stop;
  } else {
    stop = value;
    while (stop < end && *stop != ',')
      ++stop;
  }
  return copy_range(value, (size_t)(stop - value));
}

static int attribute_resolution(const char *start, const char *end, int *width,
                                int *height) {
  char *value = attribute_value(start, end, "RESOLUTION");
  char *separator;
  int ok = 0;
  *width = 0;
  *height = 0;
  if (value == NULL)
    return 0;
  separator = strchr(value, 'x');
  if (separator != NULL) {
    *separator = '\0';
    *width = atoi(value);
    *height = atoi(separator + 1);
    ok = *width > 0 && *height > 0;
  }
  free(value);
  return ok;
}

static int append_stream(YTHlsStream **streams, size_t *count,
                         const char *attributes_start,
                         const char *attributes_end, const char *uri_start,
                         const char *uri_end) {
  YTHlsStream *resized;
  YTHlsStream *stream;
  char *bandwidth;
  resized = (YTHlsStream *)realloc(
      *streams, (*count + 1) * sizeof(**streams));
  if (resized == NULL)
    return 0;
  *streams = resized;
  stream = &resized[*count];
  memset(stream, 0, sizeof(*stream));
  stream->uri = copy_range(uri_start, (size_t)(uri_end - uri_start));
  stream->codecs = attribute_value(attributes_start, attributes_end, "CODECS");
  stream->audio_group =
      attribute_value(attributes_start, attributes_end, "AUDIO");
  bandwidth = attribute_value(attributes_start, attributes_end, "BANDWIDTH");
  if (bandwidth != NULL) {
    stream->bandwidth = atoll(bandwidth);
    free(bandwidth);
  }
  attribute_resolution(attributes_start, attributes_end, &stream->width,
                       &stream->height);
  if (stream->uri == NULL || stream->uri[0] == '\0') {
    free(stream->codecs);
    free(stream->audio_group);
    free(stream->uri);
    return 0;
  }
  ++*count;
  return 1;
}

int yt_hls_parse_master(const char *text, size_t length,
                        YTHlsStream **streams, size_t *stream_count,
                        YTHlsMedia **audios, size_t *audio_count) {
  const char *end = text + length;
  const char *cursor = text;
  const char *line;
  const char *line_end;
  const char *pending_attributes = NULL;
  const char *pending_attributes_end = NULL;
  *streams = NULL;
  *stream_count = 0;
  *audios = NULL;
  *audio_count = 0;
  if (text == NULL)
    return 0;
  while (next_line(&cursor, end, &line, &line_end)) {
    if (line_has_prefix(line, line_end, "#EXT-X-STREAM-INF:")) {
      pending_attributes = line;
      pending_attributes_end = line_end;
      continue;
    }
    if (line_has_prefix(line, line_end, "#EXT-X-MEDIA:")) {
      char *type = attribute_value(line, line_end, "TYPE");
      if (type != NULL && strcmp(type, "AUDIO") == 0) {
        YTHlsMedia *resized;
        YTHlsMedia *media;
        char *uri;
        char *group;
        char *name;
        char *codecs;
        char *value;
        resized = (YTHlsMedia *)realloc(
            *audios, (*audio_count + 1) * sizeof(**audios));
        if (resized == NULL) {
          free(type);
          return 0;
        }
        *audios = resized;
        media = &resized[*audio_count];
        memset(media, 0, sizeof(*media));
        uri = attribute_value(line, line_end, "URI");
        group = attribute_value(line, line_end, "GROUP-ID");
        name = attribute_value(line, line_end, "NAME");
        codecs = attribute_value(line, line_end, "CODECS");
        value = attribute_value(line, line_end, "DEFAULT");
        media->uri = uri;
        media->group_id = group;
        media->name = name;
        media->codecs = codecs;
        media->is_default = value != NULL && strcmp(value, "YES") == 0;
        free(value);
        if (media->uri != NULL && media->uri[0] != '\0')
          ++*audio_count;
        else {
          free(media->uri);
          free(media->group_id);
          free(media->name);
          free(media->codecs);
        }
      }
      free(type);
      continue;
    }
    if (line[0] != '#' && line != line_end) {
      if (pending_attributes != NULL) {
        if (!append_stream(streams, stream_count, pending_attributes,
                           pending_attributes_end, line, line_end))
          return 0;
        pending_attributes = NULL;
        pending_attributes_end = NULL;
      }
      continue;
    }
  }
  return 1;
}

void yt_hls_streams_free(YTHlsStream *streams, size_t stream_count) {
  size_t index;
  if (streams == NULL)
    return;
  for (index = 0; index < stream_count; ++index) {
    free(streams[index].uri);
    free(streams[index].codecs);
    free(streams[index].audio_group);
  }
  free(streams);
}

void yt_hls_medias_free(YTHlsMedia *audios, size_t audio_count) {
  size_t index;
  if (audios == NULL)
    return;
  for (index = 0; index < audio_count; ++index) {
    free(audios[index].uri);
    free(audios[index].group_id);
    free(audios[index].name);
    free(audios[index].codecs);
  }
  free(audios);
}

int yt_hls_parse_playlist(const char *text, size_t length,
                          YTHlsPlaylist *playlist) {
  const char *end = text + length;
  const char *cursor = text;
  const char *line;
  const char *line_end;
  memset(playlist, 0, sizeof(*playlist));
  if (text == NULL)
    return 0;
  while (next_line(&cursor, end, &line, &line_end)) {
    if (line_has_prefix(line, line_end, "#EXT-X-MAP:")) {
      if (playlist->has_map)
        continue;
      playlist->init_uri = attribute_value(line, line_end, "URI");
      playlist->has_map = 1;
      if (playlist->init_uri == NULL)
        return 0;
      continue;
    }
    if (line_has_prefix(line, line_end, "#EXT-X-KEY:")) {
      char *method = attribute_value(line, line_end, "METHOD");
      if (method != NULL && strcmp(method, "NONE") != 0)
        playlist->unsupported = 1;
      free(method);
      continue;
    }
    if (line_has_prefix(line, line_end, "#EXT-X-BYTERANGE")) {
      /* yt-dlp fetches these with HTTP Range requests; Retro-DLP never
         downloads partial segments, so treat them as unsupported. */
      playlist->unsupported = 1;
      continue;
    }
    if (line[0] == '#' || line == line_end)
      continue;
    {
      char **resized;
      char *uri = copy_range(line, (size_t)(line_end - line));
      if (uri == NULL)
        return 0;
      resized = (char **)realloc(playlist->segments,
                                 (playlist->segment_count + 1) *
                                     sizeof(*playlist->segments));
      if (resized == NULL) {
        free(uri);
        return 0;
      }
      playlist->segments = resized;
      playlist->segments[playlist->segment_count++] = uri;
    }
  }
  return 1;
}

void yt_hls_playlist_free(YTHlsPlaylist *playlist) {
  size_t index;
  if (playlist == NULL)
    return;
  free(playlist->init_uri);
  for (index = 0; index < playlist->segment_count; ++index)
    free(playlist->segments[index]);
  free(playlist->segments);
  memset(playlist, 0, sizeof(*playlist));
}

char *yt_hls_resolve_url(const char *base, const char *uri) {
  const char *path;
  size_t base_length;
  size_t uri_length;
  char *value;
  if (uri == NULL)
    return NULL;
  if (strncmp(uri, "https://", 8) == 0 || strncmp(uri, "http://", 7) == 0)
    return yt_copy_string(uri);
  if (base == NULL || strncmp(base, "https://", 8) != 0)
    return NULL;
  path = strchr(base + 8, '/');
  if (uri[0] == '/') {
    base_length = path == NULL ? strlen(base) : (size_t)(path - base);
  } else if (path == NULL) {
    base_length = strlen(base);
  } else {
    const char *last_slash = strrchr(path, '/');
    base_length = last_slash == NULL ? (size_t)(path - base) + 1
                                     : (size_t)(last_slash - base) + 1;
  }
  uri_length = strlen(uri);
  value = (char *)malloc(base_length + uri_length + 2);
  if (value == NULL)
    return NULL;
  memcpy(value, base, base_length);
  if (uri[0] != '/' && base_length > 0 && value[base_length - 1] != '/')
    value[base_length++] = '/';
  memcpy(value + base_length, uri, uri_length + 1);
  return value;
}

static int mime_contains(const char *haystack, const char *needle) {
  return haystack != NULL && strstr(haystack, needle) != NULL;
}

/* A compatible variant may have either in-band AAC or a separate audio
   rendition. The downloader still requires fragmented MP4. */
static int hls_stream_is_video_candidate(const YTHlsStream *stream) {
  return mime_contains(stream->codecs, "avc1.") && stream->height > 0;
}

static int hls_stream_is_better(const YTHlsStream *candidate,
                                const YTHlsStream *selected, int max_height) {
  int candidate_allowed;
  int selected_allowed;
  if (selected == NULL)
    return 1;
  candidate_allowed = candidate->height <= max_height;
  selected_allowed = selected->height <= max_height;
  if (candidate_allowed != selected_allowed)
    return candidate_allowed;
  if (candidate->height != selected->height)
    return candidate->height > selected->height;
  return candidate->bandwidth > selected->bandwidth;
}

static int hls_audio_is_better(const YTHlsMedia *candidate,
                               const YTHlsMedia *selected) {
  int candidate_mp4a;
  int selected_mp4a;
  if (selected == NULL)
    return 1;
  candidate_mp4a = mime_contains(candidate->codecs, "mp4a.");
  selected_mp4a = mime_contains(selected->codecs, "mp4a.");
  if (candidate_mp4a != selected_mp4a)
    return candidate_mp4a;
  if (candidate->is_default != selected->is_default)
    return candidate->is_default;
  return 0;
}

YTStatus yt_hls_try_selection(YTHttpSession *session, cJSON *document,
                              const YTInnertubeClient *client, int max_height,
                              YTMediaSelection *result) {
  cJSON *streaming;
  const char *master_url;
  const char *user_agent;
  YTHttpResponse response;
  YTHlsStream *streams;
  YTHlsMedia *audios;
  size_t stream_count;
  size_t audio_count;
  size_t index;
  YTHlsStream *video;
  YTHlsMedia *audio;
  int video_width;
  int video_height;
  int video_has_audio;
  char *video_playlist;
  char *audio_playlist;
  char *format_id;
  YTStatus status;

  if (session == NULL || document == NULL || result == NULL ||
      max_height <= 0)
    return YT_ERR_INVALID_RESPONSE;
  streaming = cJSON_GetObjectItemCaseSensitive(document, "streamingData");
  master_url = yt_json_string(streaming, "hlsManifestUrl");
  if (master_url == NULL || strncmp(master_url, "https://", 8) != 0)
    return YT_ERR_NO_PROGRESSIVE_MP4;
  user_agent = client != NULL && client->user_agent[0] != '\0'
                   ? client->user_agent
                   : YT_INNERTUBE_DEFAULT_USER_AGENT;
  status = yt_http_session_get_with_user_agent(session, master_url,
                                               YT_HLS_MAX_MANIFEST,
                                               user_agent, &response);
  if (status != YT_OK)
    return status;
  if (response.status < 200 || response.status >= 300 ||
      response.data == NULL) {
    yt_http_response_free(&response);
    return YT_ERR_HTTP;
  }
  if (!yt_hls_parse_master((const char *)response.data, response.length,
                           &streams, &stream_count, &audios, &audio_count)) {
    yt_hls_streams_free(streams, stream_count);
    yt_hls_medias_free(audios, audio_count);
    yt_http_response_free(&response);
    return YT_ERR_OUT_OF_MEMORY;
  }
  video = NULL;
  audio = NULL;
  for (index = 0; index < stream_count; ++index) {
    YTHlsStream *candidate = &streams[index];
    YTHlsMedia *candidate_audio = NULL;
    size_t i;
    if (!hls_stream_is_video_candidate(candidate) ||
        !hls_stream_is_better(candidate, video, max_height))
      continue;
    if (candidate->audio_group != NULL) {
      for (i = 0; i < audio_count; ++i) {
        if (audios[i].group_id != NULL &&
            strcmp(audios[i].group_id, candidate->audio_group) == 0 &&
            hls_audio_is_better(&audios[i], candidate_audio))
          candidate_audio = &audios[i];
      }
      if (candidate_audio == NULL)
        continue;
    } else if (!mime_contains(candidate->codecs, "mp4a.")) {
      continue;
    }
    video = candidate;
    audio = candidate_audio;
  }
  if (video == NULL) {
    yt_hls_streams_free(streams, stream_count);
    yt_hls_medias_free(audios, audio_count);
    yt_http_response_free(&response);
    return YT_ERR_NO_PROGRESSIVE_MP4;
  }
  video_has_audio = audio == NULL;
  video_playlist = yt_hls_resolve_url(master_url, video->uri);
  audio_playlist = video_has_audio
                       ? NULL
                       : yt_hls_resolve_url(master_url, audio->uri);
  video_width = video->width;
  video_height = video->height;
  yt_hls_streams_free(streams, stream_count);
  yt_hls_medias_free(audios, audio_count);
  yt_http_response_free(&response);
  if (video_playlist == NULL || (!video_has_audio && audio_playlist == NULL)) {
    free(video_playlist);
    free(audio_playlist);
    return YT_ERR_OUT_OF_MEMORY;
  }

  /* The download library fetches the media playlists, requires the
     EXT-X-MAP init segment (fragmented MP4), and concatenates fMP4
     segments; yt_mux then produces a single progressive MP4. */
  yt_media_request_free(&result->video);
  yt_media_request_free(&result->audio);
  result->video.url = video_playlist;
  result->video.mime_type = yt_copy_string("video/mp4");
  result->video.user_agent = yt_copy_string(user_agent);
  result->video.itag = 0;
  result->video.width = video_width;
  result->video.height = video_height;
  result->video.hls = 1;
  if (!video_has_audio) {
    result->audio.hls = 1;
    result->audio.url = audio_playlist;
    result->audio.mime_type = yt_copy_string("audio/mp4");
    result->audio.user_agent = yt_copy_string(user_agent);
    result->audio.itag = 0;
  }
  free(result->format_id);
  result->format_id = NULL;
  if (result->video.mime_type == NULL || result->video.user_agent == NULL ||
      (!video_has_audio && (result->audio.mime_type == NULL ||
                            result->audio.user_agent == NULL))) {
    yt_media_request_free(&result->video);
    yt_media_request_free(&result->audio);
    return YT_ERR_OUT_OF_MEMORY;
  }
  format_id = yt_copy_string("hls");
  if (format_id == NULL) {
    yt_media_request_free(&result->video);
    yt_media_request_free(&result->audio);
    return YT_ERR_OUT_OF_MEMORY;
  }
  result->format_id = format_id;
  result->adaptive = !video_has_audio;
  return YT_OK;
}
