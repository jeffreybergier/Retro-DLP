#ifndef RETRO_DLP_YT_HLS_H
#define RETRO_DLP_YT_HLS_H

#include <stddef.h>

#include "cJSON.h"
#include "yt_innertube.h"
#include "yt_resolver.h"

/* HLS fallback support (2026-12). YouTube responses that dropped direct
   progressive/DASH formats may still expose streamingData.hlsManifestUrl.
   Apple-server manifests carry H.264/AAC fragmented-MP4 playlists when the
   player response comes from TV-family clients (matching yt-dlp 2026.10.26
   which lists those m3u8 formats with mp4 extensions). Legacy MPEG-TS
   playlists are detected but unsupported: Retro-DLP never writes TS. */

typedef struct {
  char *uri;         /* stream or playlist URI, exactly as listed */
  char *codecs;      /* CODECS="..." value or NULL */
  char *audio_group; /* AUDIO="..." group id or NULL */
  int width;
  int height;
  long long bandwidth;
} YTHlsStream;

typedef struct {
  char *uri;
  char *group_id;
  char *name;
  char *codecs;
  int is_default;
} YTHlsMedia;

typedef struct {
  char *init_uri; /* EXT-X-MAP URI or NULL when the playlist is not fMP4 */
  char **segments;
  size_t segment_count;
  int has_map; /* 1 when an EXT-X-MAP tag was present */
  int unsupported; /* 1 when EXT-X-KEY or EXT-X-BYTERANGE tags appear */
} YTHlsPlaylist;

/* Master playlist parsing. On success the caller owns the outputs. */
int yt_hls_parse_master(const char *text, size_t length,
                        YTHlsStream **streams, size_t *stream_count,
                        YTHlsMedia **audios, size_t *audio_count);
void yt_hls_streams_free(YTHlsStream *streams, size_t stream_count);
void yt_hls_medias_free(YTHlsMedia *audios, size_t audio_count);

/* Media playlist parsing: EXT-X-MAP init URI plus raw segment URIs. */
int yt_hls_parse_playlist(const char *text, size_t length,
                          YTHlsPlaylist *playlist);
void yt_hls_playlist_free(YTHlsPlaylist *playlist);

/* Resolves a possibly-relative playlist URI against its manifest URL. */
char *yt_hls_resolve_url(const char *base, const char *uri);

/* Selects an H.264 video-only variant plus an AAC rendition from the
   response's HLS manifest. Fills an adaptive selection whose media requests
   carry hls=1 and playlist URLs; only fragmented-MP4 video playlists are
   accepted. Safe to call on any document: returns an error status when no
   manifest or usable variant exists. */
YTStatus yt_hls_try_selection(YTHttpSession *session, cJSON *document,
                              const YTInnertubeClient *client, int max_height,
                              YTMediaSelection *result);

#endif
