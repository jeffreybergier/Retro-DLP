#ifndef RETRO_DLP_CLI_OPTIONS_H
#define RETRO_DLP_CLI_OPTIONS_H

#include <stddef.h>

/* Unified quality ladder (2026-12): identical in the CLI, iOS, and macOS
   apps. Every tier includes all lower tiers as "/" fallbacks so one
   preference degrades gracefully as YouTube drops itags, ending with
   legacy progressive itag 18 for the few clients that still serve it.
   The resolver adds an HLS fallback when direct formats vanish entirely. */
#define CLI_PRESET_LOW_FORMAT "134+140/133+140/18"
#define CLI_PRESET_MED_FORMAT "136+140/135+140/134+140/133+140/18"
#define CLI_PRESET_HIGH_FORMAT \
  "137+140/136+140/135+140/134+140/133+140/18"

typedef enum {
  CLI_ACTION_RUN = 0,
  CLI_ACTION_HELP,
  CLI_ACTION_VERSION,
  CLI_ACTION_ASSETS
} CLIAction;

typedef struct {
  CLIAction action;
  const char *input;
  const char *format_expression;
  const char *output;
  const char *cookie_file;
  const char *asset_command;
  int cookies_default;
  int list_formats;
  int dump_json;
  int simulate;
  int flat_playlist;
} CLIOptions;

int cli_options_parse(int argc, char **argv, CLIOptions *options,
                      char *error, size_t error_size);

#endif
