#include "hls_test.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "yt_hls.h"

/* Deterministic fixtures modelled on TV-family HLS manifests: quoted
   CODECS containing commas, muxed variants that must not win over
   video-only variants, and one media playlist with an EXT-X-MAP init
   segment. */
static const char master_manifest[] =
    "#EXTM3U\n"
    "#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"audio-aac\",NAME=\"English\",DEFAULT=YES,"
    "AUTOSELECT=YES,LANGUAGE=\"en\",CODECS=\"mp4a.40.2\",URI=\"audio/en.m3u8\"\n"
    "#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"audio-ec3\",NAME=\"English EC3\","
    "DEFAULT=YES,CODECS=\"ec-3\",URI=\"audio/ec3.m3u8\"\n"
    "#EXT-X-STREAM-INF:BANDWIDTH=1848640,AVERAGE-BANDWIDTH=1651740,"
    "CODECS=\"avc1.4d401f,mp4a.40.2\",RESOLUTION=1280x720,FRAME-RATE=29.970,"
    "AUDIO=\"audio-aac\"\n"
    "muxed/720.m3u8\n"
    "#EXT-X-STREAM-INF:BANDWIDTH=2638640,CODECS=\"avc1.640028\","
    "RESOLUTION=1920x1080,AUDIO=\"audio-aac\"\n"
    "video/1080.m3u8\n"
    "#EXT-X-STREAM-INF:BANDWIDTH=1028640,CODECS=\"avc1.4d401f\","
    "RESOLUTION=1280x720,AUDIO=\"audio-aac\"\n"
    "https://example.invalid/video/720-direct.m3u8\n"
    "#EXT-X-STREAM-INF:BANDWIDTH=828640,CODECS=\"avc1.4d401e\","
    "RESOLUTION=854x480,AUDIO=\"audio-aac\"\n"
    "video/480.m3u8\n"
    "#EXT-X-STREAM-INF:BANDWIDTH=480000,CODECS=\"vp09.00.31.08\","
    "RESOLUTION=1280x720,AUDIO=\"audio-ec3\"\n"
    "video/720-vp9.m3u8\n";

static const char media_playlist[] =
    "#EXTM3U\n"
    "#EXT-X-TARGETDURATION:5\n"
    "#EXT-X-MAP:URI=\"init.mp4?x=1\"\n"
    "#EXTINF:5.005,\n"
    "seg-0.m4s\n"
    "#EXT-X-DISCONTINUITY\n"
    "#EXTINF:4.938,\n"
    "seg-1.m4s\n"
    "#EXT-X-ENDLIST\n";

static const char encrypted_playlist[] =
    "#EXTM3U\n"
    "#EXT-X-TARGETDURATION:5\n"
    "#EXT-X-MAP:URI=\"init.mp4\"\n"
    "#EXT-X-KEY:METHOD=AES-128,URI=\"https://example.invalid/key\"\n"
    "#EXTINF:5.005,\n"
    "seg-0.m4s\n";

static const char byterange_playlist[] =
    "#EXTM3U\n"
    "#EXT-X-TARGETDURATION:5\n"
    "#EXT-X-MAP:URI=\"init.mp4\"\n"
    "#EXT-X-BYTERANGE:1000@0\n"
    "#EXTINF:5.005,\n"
    "seg-0.m4s\n";

static const char ts_playlist[] =
    "#EXTM3U\n"
    "#EXT-X-TARGETDURATION:10\n"
    "#EXTINF:10.0,\n"
    "seg-0.ts\n";

static const char *manifest_base =
    "https://manifest.googlevideo.com/api/manifest/hls_playlist/id/abc";

static int expect(int condition, const char *description) {
  if (!condition)
    fprintf(stderr, "FAIL: %s\n", description);
  return condition ? 0 : 1;
}

static int master_parsing_tests(void) {
  YTHlsStream *streams;
  YTHlsMedia *audios;
  size_t stream_count;
  size_t audio_count;
  int failures = 0;

  failures += expect(yt_hls_parse_master(master_manifest,
                                         sizeof(master_manifest) - 1,
                                         &streams, &stream_count, &audios,
                                         &audio_count),
                     "master manifest parses");
  failures += expect(stream_count == 5, "master lists five stream variants");
  failures += expect(audio_count == 2, "master lists two audio renditions");
  if (stream_count == 5) {
    /* Quoted CODECS with an embedded comma must not split the attribute. */
    failures += expect(streams[0].width == 1280 && streams[0].height == 720,
                       "muxed variant keeps its RESOLUTION");
    failures += expect(streams[0].codecs != NULL &&
                           strcmp(streams[0].codecs,
                                 "avc1.4d401f,mp4a.40.2") == 0,
                       "quoted CODECS value survives intact");
    failures += expect(streams[0].bandwidth == 1848640,
                       "BANDWIDTH parsed from muxed variant");
    failures += expect(streams[2].uri != NULL &&
                           strcmp(streams[2].uri,
                                 "https://example.invalid/video/"
                                 "720-direct.m3u8") == 0,
                       "absolute stream URI preserved");
  }
  if (audio_count == 2) {
    failures += expect(strcmp(audios[0].group_id, "audio-aac") == 0 &&
                           audios[0].is_default,
                       "default AAC rendition recorded");
    failures += expect(strcmp(audios[1].group_id, "audio-ec3") == 0,
                       "second audio group recorded");
  }
  yt_hls_streams_free(streams, stream_count);
  yt_hls_medias_free(audios, audio_count);
  return failures;
}

static int playlist_parsing_tests(void) {
  YTHlsPlaylist playlist;
  int failures = 0;

  failures += expect(yt_hls_parse_playlist(media_playlist,
                                           sizeof(media_playlist) - 1,
                                           &playlist),
                     "fMP4 media playlist parses");
  failures += expect(playlist.has_map && playlist.init_uri != NULL &&
                         strcmp(playlist.init_uri, "init.mp4?x=1") == 0,
                     "EXT-X-MAP init URI captured");
  failures += expect(playlist.segment_count == 2, "two media segments found");
  if (playlist.segment_count == 2)
    failures += expect(strcmp(playlist.segments[0], "seg-0.m4s") == 0 &&
                           strcmp(playlist.segments[1], "seg-1.m4s") == 0,
                       "segment URIs captured in order");
  yt_hls_playlist_free(&playlist);

  failures += expect(yt_hls_parse_playlist(ts_playlist,
                                           sizeof(ts_playlist) - 1, &playlist),
                     "TS media playlist parses");
  failures += expect(!playlist.has_map && playlist.init_uri == NULL,
                     "TS playlist reports no EXT-X-MAP");
  failures += expect(!playlist.unsupported,
                     "plain TS playlist is not flagged unsupported");
  yt_hls_playlist_free(&playlist);

  failures += expect(
      yt_hls_parse_playlist(encrypted_playlist,
                            sizeof(encrypted_playlist) - 1, &playlist),
      "encrypted media playlist parses");
  failures += expect(playlist.unsupported,
                     "AES-128 EXT-X-KEY flags the playlist unsupported");
  yt_hls_playlist_free(&playlist);

  failures += expect(
      yt_hls_parse_playlist(byterange_playlist,
                            sizeof(byterange_playlist) - 1, &playlist),
      "byterange media playlist parses");
  failures += expect(playlist.unsupported,
                     "EXT-X-BYTERANGE flags the playlist unsupported");
  yt_hls_playlist_free(&playlist);
  return failures;
}

static int url_resolution_tests(void) {
  char *resolved;
  int failures = 0;

  resolved = yt_hls_resolve_url(manifest_base, "video/720.m3u8");
  failures += expect(resolved != NULL &&
                         strcmp(resolved, "https://manifest.googlevideo.com/"
                                          "api/manifest/hls_playlist/id/"
                                          "video/720.m3u8") == 0,
                     "relative URI resolves against manifest directory");
  free(resolved);
  resolved = yt_hls_resolve_url(manifest_base, "/absolute/path.m3u8");
  failures += expect(resolved != NULL &&
                         strcmp(resolved, "https://manifest.googlevideo.com/"
                                          "absolute/path.m3u8") == 0,
                     "root-relative URI resolves against authority");
  free(resolved);
  resolved = yt_hls_resolve_url(manifest_base, "https://other.invalid/x.m3u8");
  failures += expect(resolved != NULL &&
                         strcmp(resolved, "https://other.invalid/x.m3u8") == 0,
                     "absolute URI passes through");
  free(resolved);
  resolved = yt_hls_resolve_url("http://insecure.invalid/master.m3u8",
                                "relative.m3u8");
  failures += expect(resolved == NULL, "non-HTTPS base is rejected");
  free(resolved);
  return failures;
}

int retro_dlp_run_hls_tests(void) {
  int failures = 0;
  failures += master_parsing_tests();
  failures += playlist_parsing_tests();
  failures += url_resolution_tests();
  return failures;
}
