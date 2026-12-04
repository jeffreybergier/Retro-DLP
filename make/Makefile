PROGRAM := retro-dlp
VERSION_PLIST := source/library/shared/Info.plist
VERSION ?= $(shell awk '/<key>CFBundleShortVersionString<\/key>/{getline; gsub(/.*<string>|<\/string>.*/, ""); print; exit}' $(VERSION_PLIST))
PROJECT_ROOT := $(abspath $(dir $(firstword $(MAKEFILE_LIST)))/..)
BUILD_ROOT ?= $(PROJECT_ROOT)/build
override BUILD_ROOT := $(abspath $(if $(filter /%,$(BUILD_ROOT)),$(BUILD_ROOT),$(PROJECT_ROOT)/$(BUILD_ROOT)))
export BUILD_ROOT
BUILD_DIR := $(BUILD_ROOT)
CONFIG ?= release
ifneq ($(words $(CONFIG)),1)
$(error CONFIG must select exactly one configuration)
endif
ifeq ($(filter $(CONFIG),debug release),)
$(error CONFIG must be debug or release)
endif
INTERMEDIATE_DIR := $(BUILD_DIR)/linux/$(CONFIG)/retro-dlp/Intermediates
MACOS_BUILD_DIR := $(BUILD_DIR)/macOS
MACOS_LEGACY_BUILD_DIR := $(MACOS_BUILD_DIR)/ppc-i386
IOS_BUILD_DIR := $(BUILD_DIR)/iOS
LINUX_BUILD_DIR := $(BUILD_DIR)/linux/$(CONFIG)/retro-dlp

CLI_SOURCES := source/cli/main.c source/cli/cli.c \
	source/cli/cli_options.c source/cli/cli_render.c \
	source/cli/cli_assets.c source/cli/cli_asset_store.c
CORE_SOURCES := source/library/shared/retrodlp.c \
	source/library/shared/retrodlp_assets.c source/library/shared/rdlp_curl.c \
	source/library/shared/rdlp_ejs_manifest.c \
	source/library/shared/yt_http.c source/library/shared/yt_resolver.c \
	source/library/shared/yt_formats.c source/library/shared/yt_challenges.c \
	source/library/shared/yt_failure_cache.c \
	source/library/shared/yt_innertube.c \
	source/library/shared/yt_playlist.c source/library/shared/yt_session.c \
	source/library/shared/yt_util.c source/library/shared/yt_webpage.c \
	source/library/shared/yt_cache.c source/library/shared/yt_crypto.c source/library/shared/yt_cookies.c \
	source/library/shared/yt_ejs.c source/library/shared/yt_ejs_assets.c \
	source/library/shared/yt_hls.c
DOWNLOAD_SOURCES := source/library/shared/retrodlp_download.c source/library/shared/yt_mux.c
SHARED_SOURCES := $(CLI_SOURCES) $(CORE_SOURCES) $(DOWNLOAD_SOURCES)
TEST_SOURCES := \
	source/library/shared/tests/audio_track_test.c \
	source/library/shared/tests/allocation_test.c source/library/shared/tests/cache_test.c \
	source/library/shared/tests/cookie_test.c \
	source/library/shared/tests/ejs_test.c source/library/shared/tests/ejs_test_data.c \
	source/cli/tests/self_test.c source/cli/tests/self_test_data.c \
	source/cli/tests/playlist_metadata_test.c \
	source/library/shared/tests/hls_test.c \
	source/library/shared/tests/yt_formats_test_support.c
MACOS_COMMON_SOURCES := $(CLI_SOURCES)
IOS_COMMON_SOURCES := $(CLI_SOURCES)
CJSON_DIR := source/deps/cJSON
CJSON_SOURCE := $(CJSON_DIR)/cJSON.c
QUICKJS_DIR := source/deps/QuickJS
QUICKJS_VERSION := $(shell cat $(QUICKJS_DIR)/VERSION 2>/dev/null)
QUICKJS_SOURCE_NAMES := quickjs.c dtoa.c libregexp.c libunicode.c cutils.c \
	quickjs-libc.c
LSMASH_DIR := source/deps/L-SMASH
LSMASH_SOURCE_NAMES := common/alloc.c common/bits.c common/bytes.c \
	common/list.c common/multibuf.c common/osdep.c common/utils.c \
	codecs/a52.c codecs/alac.c codecs/description.c codecs/dts.c \
	codecs/h264.c codecs/hevc.c codecs/id.c codecs/mp4sys.c codecs/mp4a.c \
	codecs/mp4v.c codecs/nalu.c codecs/qt_wfex.c codecs/vc1.c codecs/wma.c \
	importer/a52_imp.c importer/adts_imp.c importer/als_imp.c \
	importer/amr_imp.c importer/dts_imp.c importer/importer.c \
	importer/isobm_imp.c importer/mp3_imp.c importer/nalu_imp.c \
	importer/vc1_imp.c importer/wave_imp.c core/box.c core/box_default.c \
	core/box_type.c core/chapter.c core/file.c core/fragment.c core/isom.c \
	core/meta.c core/print.c core/read.c core/summary.c core/timeline.c \
	core/write.c
LSMASH_CPPFLAGS := -I$(LSMASH_DIR)
LSMASH_CFLAGS := $(CFLAGS) -std=c99 -Wall -Wextra -Wno-unused-parameter
LINUX_SOURCES := $(CLI_SOURCES)
LINUX_TEST_PROGRAM := retro-dlp-tests
LINUX_CONSUMER_TEST_PROGRAM := retro-dlp-consumer-test
LINUX_DOWNLOAD_CONSUMER_TEST_PROGRAM := retro-dlp-download-consumer-test
LINUX_LIBRARY := $(LINUX_BUILD_DIR)/libretrodlp.a
LINUX_DOWNLOAD_LIBRARY := $(LINUX_BUILD_DIR)/libretrodlp-download.a
MACOS_LIBRARY := $(MACOS_BUILD_DIR)/libretrodlp.a
MACOS_DOWNLOAD_LIBRARY := $(MACOS_BUILD_DIR)/libretrodlp-download.a
MACOS_LEGACY_PROGRAM := $(MACOS_LEGACY_BUILD_DIR)/$(PROGRAM)
IOS_LIBRARY := $(IOS_BUILD_DIR)/libretrodlp.a
IOS_DOWNLOAD_LIBRARY := $(IOS_BUILD_DIR)/libretrodlp-download.a
LINUX_CONSUMER_TEST_SOURCE := source/library/linux/tests/public_consumer.c
LINUX_DOWNLOAD_CONSUMER_TEST_SOURCE := source/library/linux/tests/download_consumer.c
LINUX_EXAMPLE_DIR := $(LINUX_BUILD_DIR)/examples
LINUX_RESOLVER_EXAMPLE_NAMES := resolve authenticated playlist custom_transport
LINUX_RESOLVER_EXAMPLES := $(addprefix $(LINUX_EXAMPLE_DIR)/, \
	$(LINUX_RESOLVER_EXAMPLE_NAMES))
LINUX_DOWNLOAD_EXAMPLE := $(LINUX_EXAMPLE_DIR)/download
LINUX_EXAMPLE_OBJECTS := $(addprefix $(LINUX_INT_DIR)/source/library/shared/examples/, \
	$(addsuffix .o,$(LINUX_RESOLVER_EXAMPLE_NAMES) download))
LINUX_TEST_SOURCES := $(filter-out source/cli/main.c, \
	$(SHARED_SOURCES)) $(TEST_SOURCES) source/cli/tests/test_main.c \
	source/library/linux/platform.c $(CJSON_SOURCE)

ALTIVEC_ROOT ?= /altivec
# Linux-only targets must remain usable outside the Apple build container.
-include $(ALTIVEC_ROOT)/altivec_toolchains.mk

ALTIVECCORE_DIR ?= $(ALTIVEC_ROOT)/libs/core/build-mac
ALTIVECCORE := $(ALTIVECCORE_DIR)/lib/libAltivecCore.a
ALTIVEC_CRYPTO := $(ALTIVECCORE_DIR)/lib/libcrypto.a
MACOS_CA_SOURCE := $(ALTIVECCORE_DIR)/lib/cacert.pem
MACOS_CA_BUNDLE := $(MACOS_BUILD_DIR)/cacert.pem

IOS_ALTIVECCORE_DIR ?= $(ALTIVEC_ROOT)/libs/core/build-phone
IOS_ALTIVECCORE := $(IOS_ALTIVECCORE_DIR)/lib/libAltivecCore.a
IOS_ALTIVEC_CRYPTO := $(IOS_ALTIVECCORE_DIR)/lib/libcrypto.a
IOS_CA_SOURCE := $(IOS_ALTIVECCORE_DIR)/lib/cacert.pem
IOS_CA_BUNDLE := $(IOS_BUILD_DIR)/cacert.pem

SDK_MAC_OLD := 10.5
MAC_MIN_OLD := 10.4
IOS_MIN_ARMV7 := 5.0
IOS_MIN_ARM64 := 7.0

CPPFLAGS ?=
PROJECT_CPPFLAGS := -Isource/library/shared/include -Isource/library/shared -Isource/cli -I$(QUICKJS_DIR) \
	-Isource/deps/L-SMASH \
	-DRETRO_DLP_VERSION=\"$(VERSION)\"
MACOS_BASE_CPPFLAGS := $(CPPFLAGS) $(PROJECT_CPPFLAGS) \
	-I$(ALTIVECCORE_DIR)/include
LINUX_CPPFLAGS := $(CPPFLAGS) $(PROJECT_CPPFLAGS) -I$(CJSON_DIR)
QUICKJS_CPPFLAGS := -I$(QUICKJS_DIR) -D_GNU_SOURCE \
	-DCONFIG_VERSION=\"$(QUICKJS_VERSION)\"
CFLAGS ?= $(if $(filter debug,$(CONFIG)),-O0,-O3) -g
LDFLAGS ?=
LDLIBS ?=
PREFIX ?= /usr/local
DESTDIR ?=
INSTALL ?= install
ZERO_AR_DATE ?= 1
export ZERO_AR_DATE
COMMON_CFLAGS := $(CFLAGS) -std=c99 -Wall -Wextra -Werror
QUICKJS_CFLAGS := $(CFLAGS) -std=gnu11 -Wall -Wextra -funsigned-char \
	-fwrapv -Wno-sign-compare -Wno-missing-field-initializers \
	-Wno-unused-parameter -Wno-discarded-qualifiers \
	-Wno-implicit-fallthrough
MACOS_BASE_LIBRARIES := $(ALTIVECCORE) -framework Foundation \
	-framework CoreFoundation -framework SystemConfiguration -lobjc \
	$(ALTIVEC_CRYPTO)

MACOS_INT_DIR := $(INTERMEDIATE_DIR)/macOS
IOS_INT_DIR := $(INTERMEDIATE_DIR)/iOS
LINUX_INT_DIR := $(INTERMEDIATE_DIR)
QUICKJS_INT_DIR := $(LINUX_INT_DIR)/QuickJS
QUICKJS_OBJECTS := $(addprefix $(QUICKJS_INT_DIR)/, \
	$(QUICKJS_SOURCE_NAMES:.c=.o))
QUICKJS_LIBRARY := $(LINUX_INT_DIR)/libquickjs.a
LINUX_LSMASH_INT_DIR := $(LINUX_INT_DIR)/L-SMASH
LINUX_LSMASH_OBJECTS := $(addprefix $(LINUX_LSMASH_INT_DIR)/, \
	$(LSMASH_SOURCE_NAMES:.c=.o))
LINUX_LSMASH_LIBRARY := $(LINUX_INT_DIR)/liblsmash.a
LINUX_LIBRARIES := -Wl,--whole-archive $(QUICKJS_LIBRARY) \
	-Wl,--no-whole-archive $(LINUX_LSMASH_LIBRARY) \
	-lcurl -lcrypto -lm -ldl -lpthread
LINUX_OBJECTS := $(LINUX_SOURCES:%.c=$(LINUX_INT_DIR)/%.o)
LINUX_TEST_OBJECTS := $(LINUX_TEST_SOURCES:%.c=$(LINUX_INT_DIR)/%.o)
LINUX_LIBRARY_SOURCES := $(CORE_SOURCES) source/library/linux/platform.c \
	$(CJSON_SOURCE)
LINUX_LIBRARY_OBJECTS := $(LINUX_LIBRARY_SOURCES:%.c=$(LINUX_INT_DIR)/%.o)
LINUX_DOWNLOAD_OBJECTS := $(DOWNLOAD_SOURCES:%.c=$(LINUX_INT_DIR)/%.o)
LINUX_CONSUMER_TEST_OBJECT := \
	$(LINUX_INT_DIR)/$(LINUX_CONSUMER_TEST_SOURCE:.c=.o)
LINUX_DOWNLOAD_CONSUMER_TEST_OBJECT := \
	$(LINUX_INT_DIR)/$(LINUX_DOWNLOAD_CONSUMER_TEST_SOURCE:.c=.o)



OTOOL_MODERN ?= $(MODERN_BIN)/otool

APPLICATION_DEPENDENCIES := $(LINUX_OBJECTS:.o=.d) \
	$(LINUX_TEST_OBJECTS:.o=.d) $(PPC_OBJECTS:.o=.d) \
	$(LINUX_CONSUMER_TEST_OBJECT:.o=.d) \
	$(LINUX_DOWNLOAD_CONSUMER_TEST_OBJECT:.o=.d) \
	$(LINUX_EXAMPLE_OBJECTS:.o=.d) \
	$(LINUX_LSMASH_OBJECTS:.o=.d) \
	$(I386_OBJECTS:.o=.d) \
	$(IOS_OBJECTS:.o=.d) $(PPC_LSMASH_OBJECTS:.o=.d) \
	$(I386_LSMASH_OBJECTS:.o=.d) $(IOS_ARMV7_LSMASH_OBJECTS:.o=.d) \
	$(IOS_ARM64_LSMASH_OBJECTS:.o=.d)
-include $(APPLICATION_DEPENDENCIES)

$(LINUX_INT_DIR)/source/library/shared/yt_ejs.o \
$(MACOS_INT_DIR)/ppc/source/library/shared/yt_ejs.o \
$(MACOS_INT_DIR)/i386/source/library/shared/yt_ejs.o: \
	SOURCE_WARNING_FLAGS := -Wno-unused-parameter

$(IOS_INT_DIR)/source/library/shared/yt_ejs.o: \
	SOURCE_WARNING_FLAGS := -Wno-unused-parameter -Wno-sign-conversion

$(LINUX_INT_DIR)/source/cli/tests/self_test.o \
$(MACOS_INT_DIR)/ppc/source/cli/tests/self_test.o \
$(MACOS_INT_DIR)/i386/source/cli/tests/self_test.o: \
	SOURCE_WARNING_FLAGS := -Wno-unused-parameter

$(IOS_INT_DIR)/source/cli/tests/self_test.o: \
	SOURCE_WARNING_FLAGS := -Wno-unused-parameter -Wno-sign-conversion

.DEFAULT_GOAL := release

release: linux

linux: $(LINUX_BUILD_DIR)/$(PROGRAM) $(LINUX_LIBRARY) \
	$(LINUX_DOWNLOAD_LIBRARY)

test: linux $(BUILD_ROOT)/tests/linux/cli/$(LINUX_TEST_PROGRAM) \
		$(BUILD_ROOT)/tests/linux/cli/$(LINUX_CONSUMER_TEST_PROGRAM) \
		$(BUILD_ROOT)/tests/linux/cli/$(LINUX_DOWNLOAD_CONSUMER_TEST_PROGRAM) \
		validate-package validate-examples
	@echo "--- Running retro-dlp Linux tests ---"
	@source/cli/tests/cli_test.sh \
		"$(abspath $(LINUX_BUILD_DIR)/$(PROGRAM))" \
		"$(abspath $(BUILD_ROOT)/tests/linux/cli/$(LINUX_TEST_PROGRAM))"
	@$(BUILD_ROOT)/tests/linux/cli/$(LINUX_CONSUMER_TEST_PROGRAM)
	@source/library/linux/tests/download_test.sh \
		"$(abspath $(BUILD_ROOT)/tests/linux/cli/$(LINUX_DOWNLOAD_CONSUMER_TEST_PROGRAM))"

examples: $(LINUX_RESOLVER_EXAMPLES) $(LINUX_DOWNLOAD_EXAMPLE)

validate-examples: examples
	@$(LINUX_EXAMPLE_DIR)/custom_transport
	@echo "PASS: public API examples compile and offline example runs"

install: linux
	@$(INSTALL) -d "$(DESTDIR)$(PREFIX)/include/retrodlp" \
		"$(DESTDIR)$(PREFIX)/lib" "$(DESTDIR)$(PREFIX)/bin"
	@$(INSTALL) -m 644 source/library/shared/include/retrodlp/retrodlp.h \
		source/library/shared/include/retrodlp/assets.h source/library/shared/include/retrodlp/download.h \
		source/library/shared/include/retrodlp/version.h \
		"$(DESTDIR)$(PREFIX)/include/retrodlp/"
	@$(INSTALL) -m 644 $(LINUX_LIBRARY) $(LINUX_DOWNLOAD_LIBRARY) \
		"$(DESTDIR)$(PREFIX)/lib/"
	@$(INSTALL) -m 755 $(LINUX_BUILD_DIR)/$(PROGRAM) \
		"$(DESTDIR)$(PREFIX)/bin/"

validate-package: $(LINUX_LIBRARY) $(LINUX_DOWNLOAD_LIBRARY)
	@source/library/linux/tests/package_consumer_test.sh \
		"$(abspath .)" "$(abspath $(BUILD_ROOT))" "$(CC)" "$(CXX)" \
		"$(CFLAGS)" "$(LDFLAGS)" "$(LDLIBS)"

package-libraries: linux
	@make/package-library.sh linux "$(LINUX_BUILD_DIR)"

sanitize:
	@RETRO_DLP_TEST_EJS_DIR="$(BUILD_ROOT)/generated/ejs" $(MAKE) --no-print-directory -f make/Makefile \
		BUILD_ROOT="$(BUILD_ROOT)/sanitize" \
		CFLAGS="-O1 -g -fno-omit-frame-pointer -fsanitize=address,undefined" \
		LDFLAGS="-fsanitize=address,undefined" test

$(LINUX_BUILD_DIR)/$(PROGRAM): $(LINUX_OBJECTS) \
		$(LINUX_DOWNLOAD_LIBRARY) $(LINUX_LIBRARY)
	@echo "--- Building retro-dlp Linux Release (-O3) ---"
	@mkdir -p $(dir $@)
	@$(CC) $(LDFLAGS) $(LINUX_OBJECTS) $(LINUX_DOWNLOAD_LIBRARY) \
		$(LINUX_LIBRARY) -lcurl -lcrypto -lm -ldl -lpthread \
		$(LDLIBS) -o $@
	@echo "  > $@"

$(BUILD_ROOT)/tests/linux/cli/$(LINUX_TEST_PROGRAM): $(LINUX_TEST_OBJECTS) \
		$(QUICKJS_LIBRARY) $(LINUX_LSMASH_LIBRARY)
	@echo "--- Building retro-dlp Linux Tests ---"
	@mkdir -p $(dir $@)
	@$(CC) $(LDFLAGS) -Wl,--wrap=malloc -Wl,--wrap=calloc -Wl,--wrap=realloc \
		$(LINUX_TEST_OBJECTS) $(LINUX_LIBRARIES) $(LDLIBS) -o $@
	@echo "  > $@"

$(BUILD_ROOT)/tests/linux/cli/$(LINUX_CONSUMER_TEST_PROGRAM): \
		$(LINUX_CONSUMER_TEST_OBJECT) $(LINUX_LIBRARY)
	@echo "--- Building public API consumer test ---"
	@mkdir -p $(dir $@)
	@$(CC) $(LDFLAGS) $(LINUX_CONSUMER_TEST_OBJECT) $(LINUX_LIBRARY) \
		-lcurl -lcrypto -lm -ldl -lpthread \
		$(LDLIBS) -o $@
	@echo "  > $@"

$(BUILD_ROOT)/tests/linux/cli/$(LINUX_DOWNLOAD_CONSUMER_TEST_PROGRAM): \
		$(LINUX_DOWNLOAD_CONSUMER_TEST_OBJECT) $(LINUX_DOWNLOAD_LIBRARY) \
		$(LINUX_LIBRARY)
	@echo "--- Building optional download API consumer test ---"
	@mkdir -p $(dir $@)
	@$(CC) $(LDFLAGS) $(LINUX_DOWNLOAD_CONSUMER_TEST_OBJECT) \
		$(LINUX_DOWNLOAD_LIBRARY) $(LINUX_LIBRARY) \
		-lcurl -lcrypto -lm -ldl -lpthread $(LDLIBS) -o $@
	@echo "  > $@"

$(LINUX_EXAMPLE_DIR)/%: $(LINUX_INT_DIR)/source/library/shared/examples/%.o $(LINUX_LIBRARY)
	@echo "--- Building public API example $(@F) ---"
	@mkdir -p $(dir $@)
	@$(CC) $(LDFLAGS) $< $(LINUX_LIBRARY) \
		-lcurl -lcrypto -lm -ldl -lpthread $(LDLIBS) -o $@
	@echo "  > $@"

$(LINUX_DOWNLOAD_EXAMPLE): $(LINUX_INT_DIR)/source/library/shared/examples/download.o \
		$(LINUX_DOWNLOAD_LIBRARY) $(LINUX_LIBRARY)
	@echo "--- Building optional download example ---"
	@mkdir -p $(dir $@)
	@$(CC) $(LDFLAGS) $< $(LINUX_DOWNLOAD_LIBRARY) $(LINUX_LIBRARY) \
		-lcurl -lcrypto -lm -ldl -lpthread $(LDLIBS) -o $@
	@echo "  > $@"

$(LINUX_LIBRARY): $(LINUX_LIBRARY_OBJECTS) $(QUICKJS_OBJECTS)
	@echo "  > archiving resolver library"
	@mkdir -p $(dir $@)
	@$(AR) rcs $@ $^

$(LINUX_DOWNLOAD_LIBRARY): $(LINUX_DOWNLOAD_OBJECTS) \
		$(LINUX_LSMASH_OBJECTS)
	@echo "  > archiving optional download library"
	@mkdir -p $(dir $@)
	@$(AR) rcs $@ $^

$(QUICKJS_LIBRARY): $(QUICKJS_OBJECTS)
	@echo "  > archiving QuickJS static library"
	@$(AR) rcs $@ $^

$(LINUX_LSMASH_LIBRARY): $(LINUX_LSMASH_OBJECTS)
	@echo "  > archiving Linux L-SMASH static library"
	@$(AR) rcs $@ $^

$(LINUX_LSMASH_INT_DIR)/%.o: $(LSMASH_DIR)/%.c
	@mkdir -p $(dir $@)
	@$(CC) $(LSMASH_CPPFLAGS) $(LSMASH_CFLAGS) \
		-Wno-sign-compare -Wno-missing-field-initializers \
		-MMD -MP -MF $(@:.o=.d) -c $< -o $@

$(QUICKJS_INT_DIR)/%.o: $(QUICKJS_DIR)/%.c
	@mkdir -p $(dir $@)
	@$(CC) $(QUICKJS_CPPFLAGS) $(QUICKJS_CFLAGS) -c $< -o $@

$(LINUX_INT_DIR)/%.o: %.c
	@mkdir -p $(dir $@)
	@$(CC) $(LINUX_CPPFLAGS) $(COMMON_CFLAGS) $(SOURCE_WARNING_FLAGS) \
		-MMD -MP -MF $(@:.o=.d) -c $< -o $@

# This portable Makefile owns Linux outputs only. Apple cleanup is root-owned.
clean: clean-linux
clean-linux:
	python3 -c 'import pathlib,shutil,sys; \
	  p,r=map(lambda s:pathlib.Path(s).resolve(),sys.argv[1:3]); \
	  targets=list(map(pathlib.Path,sys.argv[3:])); \
	  assert all(s and not any(c.isspace() for c in s) for s in sys.argv[1:]), "Build paths must be nonempty and contain no whitespace"; \
	  assert r!=p and r not in p.parents and r!=pathlib.Path.home() and (not r.is_relative_to(p) or r.relative_to(p).parts[0] not in ("source","src",".git","make","tests")), "Unsafe BUILD_ROOT"; \
	  assert all(t.parent.resolve().is_relative_to(r) for t in targets), "Cleanup parent escapes BUILD_ROOT"; \
	  assert all(t.is_symlink() or not any(f.suffix in (".c",".m",".h",".py",".mk") for f in t.rglob("*")) for t in targets), "Cleanup contains source files"; \
	  [(t.unlink() if t.is_symlink() else shutil.rmtree(t,ignore_errors=True)) for t in targets]' "$(PROJECT_ROOT)" "$(BUILD_ROOT)" "$(BUILD_ROOT)/linux" "$(BUILD_ROOT)/tests/linux"

.PHONY: release macOS iOS linux test sanitize install package-libraries \
	examples validate-examples validate-package validate-apple-artifacts \
	validate validate-iOS clean clean-macOS clean-iOS clean-linux
