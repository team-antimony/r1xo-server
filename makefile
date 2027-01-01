############################################
# A test makefile for incremental building.#
############################################
############################################################################
# By default, building non-OFFICIAL, non-DEBUG version.                    #
# If you want to get a debug version, use                                  #
# `make DEBUG=true`                                                        #
# If you want to get a official version, which does always autoupdate, use #
# `make release`                                                     #
############################################################################

##############################
# A name of server executable.


# r1xo_dedrun: the dedicated server for CoD Online 3.19.26.22 clients (build 1649370), and the only thing this tree builds.
# The QA server has its own tree. GAME stays so that `make GAME=codol319` and obj/codol319 keep working.
GAME ?= codol319
ifneq ($(GAME),codol319)
$(error this tree builds r1xo_dedrun only: GAME must be codol319; the QA server is a separate tree)
endif
# PROFILE=dedicated (default), worker, or listen; see src/r1xo_profile.h.
PROFILE ?= dedicated
ifeq ($(PROFILE),worker)
PROFILE_SUFFIX=_worker
PROFILE_DEFINE=-DR1XO_PROFILE_WORKER=1
else ifeq ($(PROFILE),listen)
PROFILE_SUFFIX=_listen
PROFILE_DEFINE=-DR1XO_PROFILE_LISTEN=1
else ifeq ($(PROFILE),dedicated)
PROFILE_SUFFIX=
PROFILE_DEFINE=-DR1XO_PROFILE_DEDICATED=1
else
$(error PROFILE must be dedicated, worker, or listen)
endif
ifeq ($(PROFILE),listen)
ifeq ($(DEBUG), true)
TARGETNAME=r1xo-listen_debug
else
TARGETNAME=r1xo-listen
endif
else
ifeq ($(DEBUG), true)
TARGETNAME=r1xo_dedrun$(PROFILE_SUFFIX)_debug
else
TARGETNAME=r1xo_dedrun$(PROFILE_SUFFIX)
endif
endif

###################################################################
# Build system specific information.
# In git not exist there will be some errors, but nothing critical.
BUILD_NUMBER=$(shell git rev-list --count HEAD)
BUILD_BRANCH=$(shell git rev-parse --abbrev-ref HEAD)
BUILD_REVISION=$(shell git rev-parse HEAD)

ifneq ($(OS),Windows_NT)
VERSION=$(shell grep '\#define SYS_COMMONVERSION' src/version/version.c | cut -d' ' -f3)
$(info You build CoD4 version: $(VERSION))
endif

ifeq ($(BUILD_NUMBER), )
BUILD_NUMBER:=0
endif

ifeq ($(BUILD_BRANCH), )
BUILD_BRANCH:=no-branch
endif

ifeq ($(BUILD_REVISION), )
BUILD_REVISION:=no-revision
endif

###################
# Compiler options.
CC=gcc
CPP=g++
WIN_DEFINES=WINVER=0x501
LINUX_DEFINES=_GNU_SOURCE
COMMON_FLAGS=$(PROFILE_DEFINE) -m32 -msse2 -mfpmath=sse -Wall -fno-omit-frame-pointer -fmax-errors=15 -MMD -MP $(CODOL_INC)
CFLAGS=$(COMMON_FLAGS) -std=gnu11
CXXFLAGS=$(COMMON_FLAGS) -std=gnu++11 -fno-rtti

ifeq ($(DEBUG), true)
DCFLAGS=-fno-pie -O0 -ggdb3 -fno-strict-aliasing -fstack-protector-strong -DCODOL_DEBUG_BUILD=1
WIN_DEBUG_LFLAGS=-g -Wl,-Map,$(BIN_DIR)/$(TARGETNAME).map
WIN_DEBUG_LLIBS=
LINUX_DEBUG_LFLAGS=-g -Wl,-Map,$(BIN_DIR)/$(TARGETNAME).map
WINDRES_FLAGS=-DCODOL_DEBUG_BUILD=1
SERVER_ICON=src/win32/r1xo-server-dev.ico
else
DCFLAGS=-fno-pie -O2 -fno-strict-aliasing -DNDEBUG -msse4.1 -fno-math-errno -fno-trapping-math -fstack-protector-strong -D_FORTIFY_SOURCE=2 -ffunction-sections -flto=auto
WIN_DEBUG_LFLAGS=-flto=auto -Wl,--gc-sections
WIN_DEBUG_LLIBS=
LINUX_DEBUG_LFLAGS=-flto=auto -Wl,--gc-sections
WINDRES_FLAGS=
SERVER_ICON=src/win32/r1xo-server.ico
endif

ifeq ($(PROFILE),listen)
WIN_LFLAGS=-m32 -shared src/codol/listen/r1xo_listen.def -Wl,--nxcompat,--large-address-aware,--dynamicbase,--exclude-all-symbols,--kill-at $(WIN_DEBUG_LFLAGS) -static-libgcc -static-libstdc++ -static -lm
else
WIN_LFLAGS=-m32 -Wl,--nxcompat,--large-address-aware,--stack,0x800000 $(WIN_DEBUG_LFLAGS) -mwindows -static-libgcc -static -lm
endif
WIN_LLIBS=tomcrypt mbedtls mbedcrypto mbedx509 ws2_32 wsock32 iphlpapi gdi32 winmm crypt32 stdc++ ssp $(WIN_DEBUG_LLIBS)
LINUX_LFLAGS=-m32 $(LINUX_DEBUG_LFLAGS) -static-libgcc -rdynamic -Wl,-rpath=./
LINUX_LLIBS=tomcrypt mbedtls mbedcrypto mbedx509 dl pthread m stdc++
BSD_LLIBS=tomcrypt mbedtls mbedcrypto mbedx509 pthread m execinfo stdc++
SERVER_DEFINES=BUILD_NUMBER=$(BUILD_NUMBER) BUILD_BRANCH=$(BUILD_BRANCH) BUILD_REVISION=$(BUILD_REVISION)
SERVER_DEFINES+=CODOL_SERVER

########################
# Setup directory names.
SRC_DIR=src
BIN_DIR=bin
LIB_DIR=lib
ifeq ($(DEBUG), true)
OBJ_DIR=obj/$(GAME)$(PROFILE_SUFFIX)-debug
else
OBJ_DIR=obj/$(GAME)$(PROFILE_SUFFIX)
endif
ZLIB_DIR=$(SRC_DIR)/zlib
WIN_DIR=$(SRC_DIR)/win32
LINUX_DIR=$(SRC_DIR)/unix
ASSETS_DIR=$(SRC_DIR)/xassets
#####################################
# CoDOL sources live under src/codol/<area>/ (see docs/CODOL_SOURCE_LAYOUT.md).
# Every area directory is an include path so `#include "codol_x.h"` keeps
# working from anywhere; object files stay flat in $(OBJ_DIR).
CODOL_DIR=$(SRC_DIR)/codol
CODOL_AREAS=net snapshot player weapon vehicle script assets assets/v461 collision stats r319 r319/pmweapon listen
CODOL_DIRS=$(CODOL_DIR) $(addprefix $(CODOL_DIR)/,$(CODOL_AREAS))
CODOL_INC=-I$(SRC_DIR) $(addprefix -I,$(CODOL_DIRS))
EXTERNAL=mbedtls tomcrypt

# The native test suite cannot use lib/: a cross-build leaves PE archives
# there, and the mbedtls and tomcrypt makefiles compile their objects next to
# their sources, so rebuilding them for the host would fight the cross-build
# over the same object files. test-external copies both trees into the object
# directory and builds host copies into TEST_LIB_DIR, leaving lib/ and the
# in-tree objects exactly as the cross-build left them.
TEST_LIB_DIR=lib-native
TEST_EXT_DIR=$(OBJ_DIR)/native-ext
# Build the copied libraries into the root without passing the absolute
# workspace path (which may contain spaces) through their prerequisite lists.
TEST_LIB_TARGET_REL=$(shell realpath -m --relative-to=$(TEST_EXT_DIR)/mbedtls $(TEST_LIB_DIR))

##############################
# Setup external applications.
NASM=nasm

###########################################################
# Setup OS-specific variables (All the garbage goes there).
ifeq ($(OS),Windows_NT)
####################
# Windows variables.
ifeq ($(PROFILE),listen)
BIN_EXT=.dll
else
BIN_EXT=.exe
endif
NASMFLAGS=-f win -dWin32 --prefix _
OS_SOURCES=$(wildcard $(WIN_DIR)/*.c)
OS_OBJ=$(patsubst $(WIN_DIR)/%.c,$(OBJ_DIR)/%.o,$(OS_SOURCES))
C_DEFINES=$(addprefix -D,$(SERVER_DEFINES) $(WIN_DEFINES))
LFLAGS=$(WIN_LFLAGS)
LLIBS=-L$(LIB_DIR)/ $(addprefix -l,$(WIN_LLIBS))
# Prefer the explicitly cross-prefixed windres, but fall back to the plain
# name: an msys2 mingw32 install ships only C:/msys64/mingw32/bin/windres.exe,
# and the hardcoded prefixed name failed the resource step with "Error 127"
# (command not found) -- which only surfaces on a forced rebuild, because the
# .res is otherwise never remade. Put mingw32/bin ahead of usr/bin on PATH so
# the plain name resolves to the 32-bit one (tools/BUILD-CODOL.ps1 does).
WINDRES?=$(shell command -v windres >/dev/null 2>&1 && echo windres || echo i686-w64-mingw32-windres)
ifeq ($(PROFILE),listen)
RESOURCE_FILE=
else
RESOURCE_FILE=$(OBJ_DIR)/win_codol.res
endif
CLEAN=-del $(subst /,\\,$(OBJ_DIR)/*.o)
else
#################
# LINUX variables.
BIN_EXT=
NASMFLAGS=-f elf
OS_SOURCES=$(wildcard $(LINUX_DIR)/*.c)
OS_OBJ=$(patsubst $(LINUX_DIR)/%.c,$(OBJ_DIR)/%.o,$(OS_SOURCES))
C_DEFINES=$(addprefix -D,$(SERVER_DEFINES) $(LINUX_DEFINES))
LFLAGS=$(LINUX_LFLAGS)

UNAME := $(shell uname)
ifeq ($(UNAME),FreeBSD)
LLIBS=-L./$(LIB_DIR) $(addprefix -l,$(BSD_LLIBS))
else
LLIBS=-L./$(LIB_DIR) $(addprefix -l,$(LINUX_LLIBS))
endif

RESOURCE_FILE=
ADDITIONAL_OBJ=
CLEAN=-rm $(OBJ_DIR)/*.o

endif

#####################
# Source files lists.
NASMFLAGS+=-dCODOL_SERVER
TARGET=$(addprefix $(BIN_DIR)/,$(TARGETNAME)$(BIN_EXT))
ASM_SOURCES=$(wildcard $(SRC_DIR)/asmsource/*.asm)
ifeq ($(PROFILE),listen)
ASM_SOURCES:=$(filter-out $(SRC_DIR)/asmsource/pluginexports.asm,$(ASM_SOURCES))
endif
C_SOURCES=$(wildcard $(SRC_DIR)/*.c) $(foreach d,$(CODOL_DIRS),$(wildcard $(d)/*.c))
CPP_SOURCES=$(wildcard $(SRC_DIR)/*.cpp) $(foreach d,$(CODOL_DIRS),$(wildcard $(d)/*.cpp))
ZLIB_SOURCES=$(wildcard $(ZLIB_DIR)/*.c)
ASSETS_SOURCES=$(wildcard $(ASSETS_DIR)/*.c)

#################################################################
# Object files lists. (prefixes for rules may be required later).
ASM_OBJ=$(patsubst $(SRC_DIR)/asmsource/%.asm,$(OBJ_DIR)/%.o,$(ASM_SOURCES))
C_OBJ=$(patsubst %.c,$(OBJ_DIR)/%.o,$(notdir $(C_SOURCES)))
CPP_OBJ=$(patsubst %.cpp,$(OBJ_DIR)/%.o,$(notdir $(CPP_SOURCES)))
ZLIB_OBJ=$(patsubst $(ZLIB_DIR)/%.c,$(OBJ_DIR)/%.o,$(ZLIB_SOURCES))
ASSETS_OBJ=$(patsubst $(ASSETS_DIR)/%.c,$(OBJ_DIR)/%.o,$(ASSETS_SOURCES))

#############################################################
#############################################################
#############################################################
#############################################################
#############################################################


###############################
# Default rule: rebuild server.
all: notify $(EXTERNAL) $(TARGET)
	@echo Server done

notify:
	@echo Server start

###############################
# Compile every object WITHOUT linking.
#
# `all` links $(TARGET), and ld DELETES its output when a link fails -- which
# is how a bare `make` destroyed bin/codol_dedrun.exe on 2026-09-17. This
# target is the safe "does it still compile?" check: it can never remove or
# replace a deployed binary. tools/BUILD-CODOL.ps1 -ObjectsOnly drives it.
.PHONY: objects print-objects
objects: $(OS_OBJ) $(C_OBJ) $(CPP_OBJ) $(ZLIB_OBJ) $(ASSETS_OBJ) $(ASM_OBJ) $(OBJ_DIR)/version.o
	@echo Objects done

# The object list on one line, for a driver that wants to build a subset.
print-objects:
	@echo $(OS_OBJ) $(C_OBJ) $(CPP_OBJ) $(ZLIB_OBJ) $(ASSETS_OBJ) $(ASM_OBJ) $(OBJ_DIR)/version.o

# defines this new target for tagging and releasing
.PHONY: release
release:
	$(error CoDOL is an incomplete port; the upstream publishing target is disabled)

# defines warning message and buildtype official
.PHONY: releaseprolog
releaseprolog:
	@echo ""
ifneq ($(OS),Windows_NT)
	@echo "Are you sure you want to create a GitHub Release? [y/N] " && read ans && [ $${ans:-N} = y ]
endif

.PHONY: gittagging
gittagging:
ifneq ($(OS),Windows_NT)
	git tag -a v$(VERSION)
	git push origin --tags
endif	

#################################
# A rule to make mbedtls library.
mbedtls:
	@echo   $(MAKE)  $@
	@$(MAKE) -C $(SRC_DIR)/$@

##################################
# A rule to make tomcrypt library.
tomcrypt:
	@echo   $(MAKE)  $@
	@$(MAKE) -C $(SRC_DIR)/$@ TARGET=libtomcrypt.a

##################################
# A rule to make bot library.
botlib:
	@echo   sh  $@
ifeq ($(OS),Windows_NT)
#	@cmd.exe /C "@cd $(SRC_DIR)/$@ && @comp.cmd"
else
#	cd $(SRC_DIR)/$@ && ./comp.sh
endif

###############################
# A rule to link server binary.
$(TARGET): $(OS_OBJ) $(C_OBJ) $(CPP_OBJ) $(ZLIB_OBJ) $(ASSETS_OBJ) $(ASM_OBJ) $(OBJ_DIR)/version.o $(RESOURCE_FILE) | $(EXTERNAL)
	@echo   $(CC) $(TARGET)
# bin/ is build output (not in the repository): a fresh checkout has none, and ld does not create it.
	@mkdir -p $(dir $@)
# CFLAGS for compiler, LFLAGS for linker.
	@$(CC) $(LFLAGS) -o $@ $^ $(LLIBS)
ifneq ($(DEBUG), true)
	@strip --strip-debug --strip-unneeded $@
endif

ifeq ($(OS),Windows_NT)
$(RESOURCE_FILE): src/win32/win_cod4.rc $(SERVER_ICON)
	$(WINDRES) $(WINDRES_FLAGS) -I src/win32 -i $< -O coff -o $@
endif

################################
# A rule to make version module.
$(OBJ_DIR)/version.o: src/version/version.c FORCE
	@echo   $(CC)  $@ $(C_DEFINES)
	@$(CC) -c $(CFLAGS) $(DCFLAGS) $(C_DEFINES) -o $@ $<

############################################
# An empty rule to force rebuild other rule.
FORCE:

# Separate profiles cannot reuse objects compiled with different wire formats.
$(OS_OBJ) $(C_OBJ) $(CPP_OBJ) $(ZLIB_OBJ) $(ASSETS_OBJ) $(ASM_OBJ) $(OBJ_DIR)/version.o: | $(OBJ_DIR)
$(OBJ_DIR):
ifneq ($(findstring sh,$(SHELL)),)
	@mkdir -p "$@"
else
	@if not exist "$(subst /,\,$@)" mkdir "$(subst /,\,$@)"
endif

-include $(wildcard $(OBJ_DIR)/*.d)

#####################################
# A rule to build common server code.
# -march=nocona
$(OBJ_DIR)/%.o: $(SRC_DIR)/%.c
	@echo   $(CC)  $@
	@$(CC) -c $(CFLAGS) $(DCFLAGS) $(C_DEFINES) -o $@ $<

#####################################
# A rule to build common c++ server code.
# -march=nocona
$(OBJ_DIR)/%.o: $(SRC_DIR)/%.cpp
	@echo   $(CPP)  $@
	@$(CPP) -c $(CXXFLAGS) $(DCFLAGS) $(C_DEFINES) -o $@ $<

# Strict C11 flags scoped to src/codol/ (leaving retained IW3 src/*.c untouched).
# -Werror=switch enforces exhaustive handling of every discriminated-union switch without default:.
CODOL_STRICT_CFLAGS=-Werror=implicit-function-declaration -Werror=return-type -Werror=switch

#########################################
# Rules to build CoDOL code from src/codol/<area>/.
define CODOL_AREA_RULES
$(OBJ_DIR)/%.o: $(1)/%.c
	@echo   $(CC)  $$@
	@$(CC) -c $(CFLAGS) $(CODOL_STRICT_CFLAGS) $(DCFLAGS) $(C_DEFINES) -o $$@ $$<
$(OBJ_DIR)/%.o: $(1)/%.cpp
	@echo   $(CPP)  $$@
	@$(CPP) -c $(CXXFLAGS) $(DCFLAGS) $(C_DEFINES) -o $$@ $$<
endef
$(foreach d,$(CODOL_DIRS),$(eval $(call CODOL_AREA_RULES,$(d))))

.PHONY: compile-db lint
compile-db:
	python3 tools/gen_compile_db.py

UNAME_S := $(shell uname -s 2>/dev/null)
ifneq (,$(filter Windows_NT,$(OS)))
PYTHON ?= python
else ifneq (,$(findstring MSYS,$(UNAME_S))$(findstring MINGW,$(UNAME_S)))
PYTHON ?= python
else
PYTHON ?= python3
endif

lint:
	$(PYTHON) tools/lint_codol.py
	$(PYTHON) tools/lint_gsc.py scripts/r1xo
	$(PYTHON) tools/lint_gsc.py --syntax-only --allow-println --allow-legacy-numeric-font scripts/overlay319

################################
# A rule to build assemler code.
$(OBJ_DIR)/_bg_animation_mp.o: src/codol/player/codol_animation_moves.inc src/codol/player/codol_animation_conditions.inc src/codol/player/codol_animation_events.inc

$(OBJ_DIR)/%.o: $(SRC_DIR)/asmsource/%.asm
	@echo   $(NASM)  $@
	@$(NASM) $(NASMFLAGS) $< -o $@

###################################
# A rule to build zlib source code.
$(OBJ_DIR)/%.o: $(ZLIB_DIR)/%.c
	@echo   $(CC)  $@
	@$(CC) -c $(CFLAGS) $(DCFLAGS) $(C_DEFINES) -o $@ $<

######################################
# A rule to build xassets source code.
$(OBJ_DIR)/%.o: $(ASSETS_DIR)/%.c
	@echo   $(CC)  $@
	@$(CC) -c $(CFLAGS) $(DCFLAGS) $(C_DEFINES) -o $@ $<

########################################
# A rule to build Windows specific code.
$(OBJ_DIR)/%.o: $(WIN_DIR)/%.c
	@echo   $(CC)  $@
	@$(CC) -c $(CFLAGS) $(DCFLAGS) $(C_DEFINES) -o $@ $<

########################################
# A rule to build Linux specific code.
$(OBJ_DIR)/%.o: $(LINUX_DIR)/%.c
	@echo   $(CC)  $@
	@$(CC) -c $(CFLAGS) $(DCFLAGS) $(C_DEFINES) -o $@ $<

############################
# Delete built object files. (Server only)
clean:
	@echo   clean Server
	@$(CLEAN)

############################
# Delete built object files. (Server only)
clean_all:
	@echo   clean Server
	@$(CLEAN)
	@echo   clean Mbedtls
	@$(MAKE) -C $(SRC_DIR)/mbedtls clean
	@echo   clean Tomcrypt
	@$(MAKE) -C $(SRC_DIR)/tomcrypt clean

CODOL_INFLATE_SOURCES=src/zlib/inflate.c src/zlib/inffast.c src/zlib/inftrees.c src/zlib/adler32.c src/zlib/crc32.c
.PHONY: codol-archive
codol-archive: $(BIN_DIR)/codol_archive$(BIN_EXT)
$(BIN_DIR)/codol_archive$(BIN_EXT): tools/codol_archive.c src/codol/assets/codol_assets.c src/codol/assets/codol_fastfile.c src/codol/assets/codol_client_crypto.c $(CODOL_INFLATE_SOURCES) | $(EXTERNAL)
	$(CC) -m32 -O2 $(CODOL_INC) $^ -L$(TEST_LIB_DIR) -lmbedcrypto -o $@

.PHONY: test-codol
ifeq ($(OS),Windows_NT)
test-codol:
	$(error Run the native integration test under Linux/WSL; the portable Python wire tests also support Windows)
else
.PHONY: test-external
test-external: | $(OBJ_DIR)
	@mkdir -p $(TEST_EXT_DIR) $(TEST_LIB_DIR)
	@cp -r $(SRC_DIR)/mbedtls $(SRC_DIR)/tomcrypt $(TEST_EXT_DIR)/
	@find $(TEST_EXT_DIR) -name '*.o' -delete
	@$(MAKE) -s -C $(TEST_EXT_DIR)/mbedtls TARGETDIR=$(TEST_LIB_TARGET_REL) CC=gcc
	@$(MAKE) -s -C $(TEST_EXT_DIR)/tomcrypt TARGETDIR=$(TEST_LIB_TARGET_REL) CC=gcc

.PHONY: test-codol-missile
test-codol-missile: | $(OBJ_DIR)
	$(CC) -m32 -O1 -g -DCODOL_SERVER $(CODOL_INC) -ffunction-sections -fdata-sections tests/test_codol_missile_stuck.c src/codol/script/codol_equipment_lifecycle.c -Wl,--gc-sections -o $(OBJ_DIR)/test_codol_missile_stuck
	./$(OBJ_DIR)/test_codol_missile_stuck
	$(CC) -m32 -O1 -g -DCODOL_SERVER $(CODOL_INC) tests/test_codol_missile_pickup.c src/codol/weapon/codol_missile_pickup.c src/codol/weapon/codol_knife_pickup.c -o $(OBJ_DIR)/test_codol_missile_pickup$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_missile_pickup$(BIN_EXT)

.PHONY: test-codol-match-status
test-codol-match-status: | $(OBJ_DIR)
	$(CC) -m32 -O1 -g -DCODOL_SERVER $(CODOL_INC) tests/test_codol_match_status.c src/codol/net/codol_match_status.c -o $(OBJ_DIR)/test_codol_match_status$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_match_status$(BIN_EXT)

.PHONY: test-codol-radius-distance
test-codol-radius-distance: | $(OBJ_DIR)
	$(CC) -m32 -O1 -g $(CODOL_INC) tests/test_codol_radius_distance.c src/codol/weapon/codol_radius_distance.c -lm -o $(OBJ_DIR)/test_codol_radius_distance$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_radius_distance$(BIN_EXT)

.PHONY: test-codol-peer-pool
test-codol-peer-pool: | $(OBJ_DIR)
	$(CC) -m32 -msse2 -O1 -g -DCODOL_SERVER -D_GNU_SOURCE $(CODOL_INC) -ffunction-sections -fdata-sections tests/test_codol_peer_pool.c -Wl,--gc-sections -o $(OBJ_DIR)/test_codol_peer_pool$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_peer_pool$(BIN_EXT)

.PHONY: test-codol-session-reservation
test-codol-session-reservation: | $(OBJ_DIR)
	$(CC) -m32 -msse2 -O1 -g -DCODOL_SERVER -D_GNU_SOURCE $(CODOL_INC) -ffunction-sections -fdata-sections tests/test_codol_session_reservation.c -Wl,--gc-sections -o $(OBJ_DIR)/test_codol_session_reservation$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_session_reservation$(BIN_EXT)

.PHONY: test-codol-weapon-state-map
test-codol-weapon-state-map: | $(OBJ_DIR)
	$(CC) -m32 -O1 -g $(CODOL_INC) tests/test_codol_319_weapon_state_map.c src/codol/r319/codol_319_weapon_state_map.c -o $(OBJ_DIR)/test_codol_319_weapon_state_map$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_319_weapon_state_map$(BIN_EXT)

.PHONY: test-codol-atomic-file
test-codol-atomic-file: | $(OBJ_DIR)
	$(CC) -m32 -O1 -g -D_GNU_SOURCE -Isrc/codol/net tests/test_codol_atomic_file.c src/codol/net/codol_atomic_file.c -o $(OBJ_DIR)/test_codol_atomic_file$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_atomic_file$(BIN_EXT)

test-codol: test-external test-codol-weapon-state-map test-codol-pmweapon-diff test-codol-altfire test-codol-v461-cache test-codol-baseline test-codol-missile test-codol-match-status test-codol-radius-distance test-codol-peer-pool test-codol-session-reservation test-codol-atomic-file | $(OBJ_DIR)
	$(CC) -m32 -msse2 -O1 -g -DCODOL_SERVER -D_GNU_SOURCE $(CODOL_INC) -ffunction-sections -fdata-sections tests/test_codol_pure.c src/codol/net/codol_pure.c src/sv_client.c -Wl,--gc-sections -o $(OBJ_DIR)/test_codol_pure
	./$(OBJ_DIR)/test_codol_pure
	$(CC) -m32 -O1 -g $(CODOL_INC) tests/test_codol_stats.c src/codol/stats/codol_stats.c src/codol/stats/codol_profile_updates.c -o $(OBJ_DIR)/test_codol_stats
	./$(OBJ_DIR)/test_codol_stats
	$(CC) -m32 -O1 -g $(CODOL_INC) tests/test_codol_structured_data.c src/codol/stats/codol_structured_data.c -o $(OBJ_DIR)/test_codol_structured_data$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_structured_data$(BIN_EXT)
	$(CC) -m32 -O1 -g $(CODOL_INC) tests/test_codol_structured_schema.c src/codol/stats/codol_structured_schema.c -o $(OBJ_DIR)/test_codol_structured_schema$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_structured_schema$(BIN_EXT)
	$(CC) -m32 -O1 -g $(CODOL_INC) tests/test_codol_matchdata.c src/codol/stats/codol_matchdata.c src/codol/stats/codol_structured_schema.c -o $(OBJ_DIR)/test_codol_matchdata$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_matchdata$(BIN_EXT)
	$(CC) -m32 -O1 -g $(CODOL_INC) tests/test_codol_matchdata_wire.c src/codol/stats/codol_matchdata_wire.c src/codol/net/codol_msg.c -o $(OBJ_DIR)/test_codol_matchdata_wire$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_matchdata_wire$(BIN_EXT)
	$(CC) -m32 -O1 -g $(CODOL_INC) tests/test_codol_profile.c src/codol/stats/codol_profile.c src/codol/stats/codol_stats.c src/codol/stats/codol_profile_updates.c src/codol/stats/codol_structured_schema.c src/codol/stats/codol_structured_data.c -o $(OBJ_DIR)/test_codol_profile$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_profile$(BIN_EXT)
	$(CC) -m32 -O1 -g $(CODOL_INC) tests/test_codol_profile_storage.c src/codol/stats/codol_profile_storage.c src/codol/assets/codol_assets.c $(CODOL_INFLATE_SOURCES) -o $(OBJ_DIR)/test_codol_profile_storage$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_profile_storage$(BIN_EXT)
	$(CC) -m32 -O1 -g $(CODOL_INC) tests/test_codol_handshake.c src/codol/net/codol_handshake.c src/codol/net/codol_ecdh.c src/codol/net/codol_association.c src/codol/net/codol_crypto.c src/codol/net/codol_wire.c src/codol/net/codol_connect.c -L$(TEST_LIB_DIR) -ltomcrypt -lmbedcrypto -o $(OBJ_DIR)/test_codol_handshake
	./$(OBJ_DIR)/test_codol_handshake
	$(CC) -m32 -msse2 -O1 -g -DCODOL_SERVER -D_GNU_SOURCE $(CODOL_INC) -ffunction-sections -fdata-sections tests/test_codol_connect.c src/codol/net/codol_connect.c src/sv_client.c -Wl,--gc-sections -o $(OBJ_DIR)/test_codol_connect
	./$(OBJ_DIR)/test_codol_connect
	$(CC) -m32 -O1 -g $(CODOL_INC) tests/test_codol_association.c src/codol/net/codol_association.c src/codol/net/codol_crypto.c src/codol/net/codol_wire.c -L$(TEST_LIB_DIR) -ltomcrypt -lmbedcrypto -o $(OBJ_DIR)/test_codol_association
	./$(OBJ_DIR)/test_codol_association
	$(CC) -m32 -O1 -g $(CODOL_INC) tests/test_codol_ecdh.c src/codol/net/codol_ecdh.c -L$(TEST_LIB_DIR) -lmbedcrypto -o $(OBJ_DIR)/test_codol_ecdh
	./$(OBJ_DIR)/test_codol_ecdh
	$(CC) -m32 -O1 -g -DCODOL_SERVER $(CODOL_INC) -ffunction-sections -fdata-sections tests/test_codol_frame_hud.c src/codol/snapshot/codol_sv_frame.c -Wl,--gc-sections -o $(OBJ_DIR)/test_codol_frame_hud
	./$(OBJ_DIR)/test_codol_frame_hud
	$(CC) -m32 -O1 -g -DCODOL_SERVER $(CODOL_INC) -ffunction-sections -fdata-sections tests/test_codol_player_links.c src/codol/snapshot/codol_player_links_wire.c src/codol/snapshot/codol_playerstate.c -Wl,--gc-sections -o $(OBJ_DIR)/test_codol_player_links
	./$(OBJ_DIR)/test_codol_player_links
	$(CC) -m32 -O1 -g -DCODOL_SERVER $(CODOL_INC) -ffunction-sections -fdata-sections tests/test_codol_hud_fontscale.c src/codol/script/codol_script_hud_fontscale.c src/g_hud.c src/codol/snapshot/codol_engine_state.c src/codol/player/codol_sway_phase.c src/codol/weapon/codol_variable_zoom.c src/codol/snapshot/codol_player_links_wire.c src/codol/snapshot/codol_player_arrays.c -Wl,--gc-sections -lm src/codol/snapshot/codol_radar_state.c -o $(OBJ_DIR)/test_codol_hud_fontscale
	./$(OBJ_DIR)/test_codol_hud_fontscale
	$(NASM) -f elf -DCODOL_SERVER src/asmsource/_player_use_mp.asm -o $(OBJ_DIR)/test_codol_usability_asm.o
	$(NASM) -f elf tests/codol_usability_dependencies.asm -o $(OBJ_DIR)/test_codol_usability_dependencies.o
	$(CC) -m32 -O1 -g -no-pie -DCODOL_SERVER $(CODOL_INC) tests/test_codol_usability.c src/codol/script/codol_script_weapon_controls.c $(OBJ_DIR)/test_codol_usability_asm.o $(OBJ_DIR)/test_codol_usability_dependencies.o -o $(OBJ_DIR)/test_codol_usability
	./$(OBJ_DIR)/test_codol_usability
	$(CC) -m32 -O1 -g -DCODOL_SERVER $(CODOL_INC) -ffunction-sections -fdata-sections tests/test_codol_offhand_controls.c src/codol/script/codol_script_weapon_controls.c src/codol/snapshot/codol_engine_state.c src/codol/player/codol_sway_phase.c src/codol/weapon/codol_variable_zoom.c src/codol/snapshot/codol_player_links_wire.c src/codol/snapshot/codol_playerstate.c -Wl,--gc-sections -lm src/codol/snapshot/codol_radar_state.c -o $(OBJ_DIR)/test_codol_offhand_controls
	./$(OBJ_DIR)/test_codol_offhand_controls
	$(CC) -m32 -O1 -g -ffunction-sections -fdata-sections $(CODOL_INC) tests/test_codol_event_parameters.c src/codol/snapshot/codol_events.c src/codol/player/codol_usercmd.c src/codol/net/codol_msg.c -Wl,--gc-sections -o $(OBJ_DIR)/test_codol_event_parameters
	./$(OBJ_DIR)/test_codol_event_parameters
	$(CC) -m32 -O1 -g -DCODOL_SERVER -D_GNU_SOURCE $(CODOL_INC) -ffunction-sections -fdata-sections tests/test_codol_frame_entities.c src/codol/snapshot/codol_playerstate.c src/codol/snapshot/codol_sv_entities.c src/codol/player/codol_loop_sound.c src/codol/snapshot/codol_playerstate_ext.c src/codol/snapshot/codol_engine_state.c src/codol/player/codol_sway_phase.c src/codol/weapon/codol_variable_zoom.c src/codol/snapshot/codol_player_links_wire.c src/codol/snapshot/codol_events.c src/codol/snapshot/codol_entities.c src/codol/snapshot/codol_entitystate_ext.c src/codol/player/codol_usercmd.c src/codol/weapon/codol_missile_positions.c src/codol/script/codol_script_model_scale.c -Wl,--gc-sections -lm src/codol/snapshot/codol_radar_state.c -o $(OBJ_DIR)/test_codol_frame_entities
	./$(OBJ_DIR)/test_codol_frame_entities
	$(CC) -m32 -msse2 -O1 -g -DCODOL_SERVER $(CODOL_INC) -ffunction-sections -fdata-sections tests/test_codol_viewmodels.c src/msg.c src/codol/snapshot/codol_playerstate_ext.c -Wl,--gc-sections -lm -o $(OBJ_DIR)/test_codol_viewmodels
	./$(OBJ_DIR)/test_codol_viewmodels
	$(CC) -m32 -msse2 -O1 -g -DCODOL_SERVER $(CODOL_INC) -ffunction-sections -fdata-sections tests/test_codol_client_appearance.c src/msg.c src/codol/snapshot/codol_clientstate_ext.c src/codol/snapshot/codol_clients.c -Wl,--gc-sections -lm -o $(OBJ_DIR)/test_codol_client_appearance
	./$(OBJ_DIR)/test_codol_client_appearance
	$(CC) -m32 -O1 -g $(CODOL_INC) -ffunction-sections -fdata-sections tests/test_codol_loadout_recipe.c src/codol/script/codol_script_profile_loadout.c src/codol/weapon/codol_weapon_compose.c src/codol/assets/codol_character_item.c -Wl,--gc-sections -lm -o $(OBJ_DIR)/test_codol_loadout_recipe
	./$(OBJ_DIR)/test_codol_loadout_recipe
	$(CC) -m32 -O1 -DCODOL_SERVER $(CODOL_INC) tests/test_codol_path_nodes.c src/codol/script/codol_script_path_nodes.c -lm -o $(OBJ_DIR)/test_codol_path_nodes$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_path_nodes$(BIN_EXT)
	$(CC) -m32 -O1 -g -D_GNU_SOURCE $(CODOL_INC) -ffunction-sections -fdata-sections tests/test_codol_physics_brush.c src/codol/collision/codol_physics_native.c -Wl,--gc-sections -lm -o $(OBJ_DIR)/test_codol_physics_brush
	./$(OBJ_DIR)/test_codol_physics_brush
	$(CC) -m32 -O1 $(CODOL_INC) tests/test_codol_inherited.c src/codol/snapshot/codol_configstrings.c src/codol/net/codol_msg.c src/codol/snapshot/codol_sv_state.c -o $(OBJ_DIR)/test_codol_inherited
	./$(OBJ_DIR)/test_codol_inherited
	$(CC) -m32 -msse2 -O1 -g -ffunction-sections -fdata-sections -DCODOL_SERVER -D_GNU_SOURCE $(CODOL_INC) tests/test_codol_native.c src/codol/assets/codol_zone_path.c src/netchan.c src/msg.c src/codol/net/codol_netchan.c src/codol/net/codol_wire.c src/codol/net/codol_crypto.c src/codol/snapshot/codol_game.c src/codol/player/codol_usercmd.c src/codol/net/codol_msg.c src/codol/snapshot/codol_configstrings.c src/codol/snapshot/codol_sv_state.c src/codol/snapshot/codol_engine_state.c src/codol/player/codol_sway_phase.c src/codol/weapon/codol_variable_zoom.c src/codol/player/codol_recoil_state.c src/codol/player/codol_sprint_state.c src/codol/player/codol_loop_sound.c src/codol/player/codol_perks.c src/codol/snapshot/codol_player_links_wire.c src/codol/script/codol_script_events.c src/codol/script/codol_script_model_scale.c src/codol/script/codol_obituary.c src/codol/snapshot/codol_playerstate.c src/codol/snapshot/codol_clients.c src/codol/snapshot/codol_entities.c src/codol/snapshot/codol_events.c src/codol/snapshot/codol_sv_frame.c src/codol/snapshot/codol_sv_snapshot.c src/codol/stats/codol_matchdata.c src/codol/stats/codol_matchdata_wire.c src/codol/stats/codol_structured_schema.c src/codol/snapshot/codol_frame_builder.c src/codol/snapshot/codol_snapshot.c src/codol/snapshot/codol_player_arrays.c src/codol/snapshot/codol_delta.c src/codol/snapshot/codol_actors.c src/codol/snapshot/codol_animcmd.c src/codol/snapshot/codol_history.c src/codol/weapon/codol_weapon_bits.c src/codol/weapon/codol_weapon_lock.c src/codol/weapon/codol_weapon_lock_clients.c src/codol/snapshot/codol_playerstate_ext.c src/codol/snapshot/codol_entitystate_ext.c -Wl,--gc-sections,--wrap=NET_SendPacket -L$(TEST_LIB_DIR) -ltomcrypt -lmbedcrypto -lm src/codol/snapshot/codol_radar_state.c src/codol/snapshot/codol_radar_input.c -o $(OBJ_DIR)/test_codol_native$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_native$(BIN_EXT)
	$(CC) -m32 -O1 -g -ffunction-sections -fdata-sections -D_GNU_SOURCE $(CODOL_INC) tests/test_codol_assets.c src/codol/assets/codol_effects_native.c src/codol/assets/codol_effects.c src/codol/collision/codol_dynents.c src/codol/collision/codol_physics_native.c src/codol/collision/codol_physics.c src/codol/assets/codol_material_native.c src/codol/assets/codol_stream_model.c src/codol/assets/codol_xsurface_native.c src/codol/assets/codol_xsurface.c src/codol/assets/codol_xmodel_native.c src/codol/assets/codol_load_blocks.c src/codol/assets/codol_xmodel_bounds.c src/codol/assets/codol_asset_stream.c src/codol/assets/codol_xmodel_collision.c src/codol/assets/codol_xmodel_skeleton.c src/codol/collision/codol_collision_static_models.c src/codol/collision/codol_zone_collision.c src/codol/collision/codol_collision_map.c src/codol/collision/codol_collision_brush_tree.c src/codol/collision/codol_collision_leaves.c src/codol/collision/codol_collision_materials.c src/codol/collision/codol_world_planes.c src/codol/collision/codol_collision_brushes.c src/codol/collision/codol_collision_terrain.c src/codol/collision/codol_collision_stream.c src/codol/collision/codol_map_entities.c src/codol/assets/codol_stringtable.c src/codol/assets/codol_assets.c src/codol/assets/codol_fastfile.c src/codol/assets/codol_client_crypto.c src/codol/assets/codol_asset_registry.c src/codol/assets/codol_sound_native.c src/codol/assets/codol_sound_source.c src/codol/script/codol_script_source.c src/codol/assets/codol_caseless.c src/codol/stats/codol_structured_schema.c src/codol/weapon/codol_weapon_native.c src/codol/weapon/codol_weapon_attachment.c src/codol/weapon/codol_weapon_compose.c src/codol/weapon/codol_missile_stickiness.c src/codol/collision/codol_glass_groups.c src/codol/assets/codol_glass_map.c src/codol/assets/codol_glass_load.c src/codol/script/codol_script_profile_vm.c src/codol/assets/codol_xanim_native.cpp $(CODOL_INFLATE_SOURCES) -L$(TEST_LIB_DIR) -lmbedcrypto -Wl,--gc-sections -o $(OBJ_DIR)/test_codol_assets$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_assets$(BIN_EXT)
	$(CC) -m32 -msse2 -O1 -ffunction-sections -fdata-sections -DCODOL_SERVER -D_GNU_SOURCE $(CODOL_INC) tests/test_codol_send.c src/sv_snapshot.c src/sv_net_chan.c src/codol/net/codol_wire.c src/msg.c src/codol/snapshot/codol_sv_frame.c src/codol/snapshot/codol_sv_snapshot.c src/codol/stats/codol_matchdata.c src/codol/stats/codol_matchdata_wire.c src/codol/stats/codol_structured_schema.c src/codol/snapshot/codol_frame_builder.c src/codol/snapshot/codol_engine_state.c src/codol/player/codol_sway_phase.c src/codol/weapon/codol_variable_zoom.c src/codol/snapshot/codol_player_links_wire.c src/codol/script/codol_script_events.c src/codol/player/codol_usercmd.c src/codol/snapshot/codol_events.c src/codol/snapshot/codol_sv_state.c src/codol/snapshot/codol_entitystate_ext.c src/codol/snapshot/codol_configstrings.c src/codol/snapshot/codol_history.c src/codol/snapshot/codol_snapshot.c src/codol/net/codol_msg.c src/codol/snapshot/codol_delta.c src/codol/snapshot/codol_playerstate.c src/codol/snapshot/codol_player_arrays.c src/codol/snapshot/codol_entities.c src/codol/snapshot/codol_clients.c src/codol/snapshot/codol_actors.c src/codol/snapshot/codol_animcmd.c src/codol/snapshot/codol_playerstate_ext.c src/codol/weapon/codol_weapon_bits.c src/codol/player/codol_sprint_state.c src/codol/player/codol_recoil_state.c src/codol/snapshot/codol_glass_snapshot.c src/codol/script/codol_script_player_builtins.c -lm -Wl,--gc-sections src/codol/snapshot/codol_radar_state.c src/codol/snapshot/codol_killcam_state.c -o $(OBJ_DIR)/test_codol_send$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_send$(BIN_EXT)
	$(CC) -m32 -msse2 -O1 -ffunction-sections -fdata-sections -DCODOL_SERVER -D_GNU_SOURCE $(CODOL_INC) tests/test_codol_asset_names.c src/codol/snapshot/codol_snapshot.c src/codol/snapshot/codol_delta.c src/codol/net/codol_msg.c src/codol/snapshot/codol_actors.c src/codol/snapshot/codol_animcmd.c src/codol/snapshot/codol_sv_gameframe.c src/codol/snapshot/codol_frame_builder.c src/codol/snapshot/codol_sv_entities.c src/codol/player/codol_usercmd.c src/codol/snapshot/codol_playerstate.c src/codol/snapshot/codol_events.c src/codol/snapshot/codol_sv_frame.c src/codol/script/codol_script_hud_fontscale.c src/codol/assets/codol_sv_assets.c src/codol/snapshot/codol_sv_state.c src/codol/snapshot/codol_configstrings.c src/codol/snapshot/codol_engine_state.c src/codol/player/codol_sway_phase.c src/codol/weapon/codol_variable_zoom.c src/codol/snapshot/codol_player_links_wire.c src/codol/script/codol_script_events.c src/codol/snapshot/codol_entities.c src/codol/snapshot/codol_clients.c src/codol/snapshot/codol_player_arrays.c src/codol/weapon/codol_weapon_lock.c src/codol/weapon/codol_weapon_lock_clients.c src/codol/snapshot/codol_playerstate_ext.c src/codol/snapshot/codol_entitystate_ext.c src/codol/weapon/codol_missile_positions.c src/codol/weapon/codol_weapon_bits.c src/codol/snapshot/codol_glass_snapshot.c src/codol/player/codol_perks.c src/codol/player/codol_loop_sound.c src/codol/snapshot/codol_usehint_wire.c src/codol/script/codol_equipment_support.c src/codol/player/codol_action_slots.c src/codol/player/codol_killstreak_hud.c src/codol/snapshot/codol_radar_types.c src/codol/weapon/codol_weapon_state.c src/codol/snapshot/codol_clientstate_ext.c src/codol/script/codol_script_hud_notifications.c src/codol/player/codol_recoil_state.c src/codol/player/codol_sprint_state.c src/codol/script/codol_script_model_scale.c src/codol/script/codol_obituary.c src/codol/snapshot/codol_radar_input.c src/codol/script/codol_script_objectives.c src/codol/script/codol_script_player_builtins.c src/codol/script/codol_script_client_material.c -Wl,--gc-sections -lm src/codol/snapshot/codol_radar_state.c -o $(OBJ_DIR)/test_codol_asset_names$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_asset_names$(BIN_EXT)
	$(NASM) -f elf src/asmsource/_xmodel_utils.asm -o $(OBJ_DIR)/test_codol_model_access.o
	$(CPP) -m32 -O1 -ffunction-sections -fdata-sections -D_GNU_SOURCE $(CODOL_INC) tests/test_codol_model_lookup.cpp src/xmodel_utils.cpp $(OBJ_DIR)/test_codol_model_access.o -Wl,--gc-sections -o $(OBJ_DIR)/test_codol_model_lookup$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_model_lookup$(BIN_EXT)
	$(NASM) -f elf src/asmsource/_xmodel.asm -o $(OBJ_DIR)/test_codol_model_trace_asm.o
	$(CC) -m32 -msse2 -O1 -ffunction-sections -fdata-sections -DCODOL_SERVER -D_GNU_SOURCE $(CODOL_INC) tests/test_codol_model_trace.c src/codol/assets/codol_xmodel_native.c src/cm_trace.c $(OBJ_DIR)/test_codol_model_trace_asm.o -Wl,--gc-sections -lm -o $(OBJ_DIR)/test_codol_model_trace$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_model_trace$(BIN_EXT)
	$(CC) -m32 -O1 -ffunction-sections -fdata-sections $(CODOL_INC) tests/test_codol_collision_native.c src/codol/collision/codol_dynents_native.c src/codol/collision/codol_collision_native.c src/codol/collision/codol_trigger_native.c src/codol/collision/codol_map_entities.c src/cm_load.c src/cm_test.c -Wl,--gc-sections -lm -o $(OBJ_DIR)/test_codol_collision_native$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_collision_native$(BIN_EXT)
	$(CC) -m32 -O1 $(CODOL_INC) tests/test_codol_effects_native.c src/codol/assets/codol_effects_native.c -o $(OBJ_DIR)/test_codol_effects_native$(BIN_EXT)
	$(CC) -m32 -O1 -ffunction-sections -fdata-sections -DCODOL_SERVER $(CODOL_INC) tests/test_codol_weapon_native.c src/codol/weapon/codol_weapon_native.c src/codol/weapon/codol_qa_weapon_native.c src/codol/weapon/codol_qa_damage_curve.c src/codol/weapon/codol_missile_stickiness.c src/codol/weapon/codol_weapon_attachment.c -Wl,--gc-sections -lm -o $(OBJ_DIR)/test_codol_weapon_native$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_weapon_native$(BIN_EXT)
	$(CC) -m32 -O1 -Isrc/codol/weapon tests/test_codol_qa_damage_curve.c src/codol/weapon/codol_qa_damage_curve.c -lm -o $(OBJ_DIR)/test_codol_qa_damage_curve$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_qa_damage_curve$(BIN_EXT)
	$(CC) -m32 -O1 -ffunction-sections -fdata-sections -DCODOL_SERVER $(CODOL_INC) tests/test_codol_qa_weapon_native.c src/codol/weapon/codol_qa_weapon_native.c src/codol/weapon/codol_qa_damage_curve.c -Wl,--gc-sections -lm -o $(OBJ_DIR)/test_codol_qa_weapon_native$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_qa_weapon_native$(BIN_EXT)
	$(CC) -m32 -O1 -ffunction-sections -fdata-sections -DCODOL_SERVER $(CODOL_INC) tests/test_codol_script_weapon_queries.c src/codol/script/codol_script_weapon_queries.c -Wl,--gc-sections -o $(OBJ_DIR)/test_codol_script_weapon_queries$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_script_weapon_queries$(BIN_EXT)
	$(CC) -m32 -O1 -ffunction-sections -fdata-sections -DCODOL_SERVER $(CODOL_INC) tests/test_codol_script_class.c src/codol/script/codol_script_class.c src/codol/script/codol_script_profile_vm.c src/codol/script/codol_script_profile_loadout.c src/codol/stats/codol_stats.c src/codol/stats/codol_profile_updates.c src/codol/stats/codol_profile.c src/codol/stats/codol_structured_schema.c src/codol/stats/codol_structured_data.c src/codol/assets/codol_character_item.c -Wl,--gc-sections -o $(OBJ_DIR)/test_codol_script_class$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_script_class$(BIN_EXT)
	$(CC) -m32 -O1 $(CODOL_INC) tests/test_codol_weapon_loader.c src/codol/weapon/codol_weapon_loader.c src/codol/weapon/codol_weapon_native.c src/codol/weapon/codol_qa_weapon_native.c src/codol/weapon/codol_qa_damage_curve.c src/codol/assets/codol_sound_native.c src/codol/weapon/codol_weapon_registry.c src/codol/weapon/codol_weapon_attachment.c src/codol/weapon/codol_missile_stickiness.c src/codol/assets/codol_sound_source.c -lm -o $(OBJ_DIR)/test_codol_weapon_loader$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_weapon_loader$(BIN_EXT)
	$(CC) -m32 -O1 -g -ffunction-sections -fdata-sections -DCODOL_SERVER $(CODOL_INC) tests/test_codol_weapon_timing_metadata.c src/codol/weapon/codol_weapon_state.c src/codol/weapon/codol_variable_zoom.c -Wl,--gc-sections -lm -o $(OBJ_DIR)/test_codol_weapon_timing_metadata$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_weapon_timing_metadata$(BIN_EXT)
	$(CC) -m32 -O1 -g $(CODOL_INC) tests/test_codol_variable_zoom.c src/codol/weapon/codol_variable_zoom.c -lm -o $(OBJ_DIR)/test_codol_variable_zoom$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_variable_zoom$(BIN_EXT)
	$(CC) -m32 -msse2 -O1 -g -ffunction-sections -fdata-sections -DCODOL_SERVER $(CODOL_INC) tests/test_codol_weapon_registry.c src/codol/weapon/codol_weapon_registry.c src/codol/snapshot/codol_engine_state.c src/codol/player/codol_sway_phase.c src/codol/weapon/codol_variable_zoom.c src/codol/snapshot/codol_player_links_wire.c src/codol/player/codol_usercmd.c -Wl,--gc-sections src/codol/snapshot/codol_radar_state.c -o $(OBJ_DIR)/test_codol_weapon_registry$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_weapon_registry$(BIN_EXT)
	$(CC) -m32 -O1 -g -ffunction-sections -fdata-sections -DCODOL_SERVER $(CODOL_INC) tests/test_codol_sv_weapons.c src/codol/snapshot/codol_game.c src/codol/weapon/codol_sv_weapons.c src/codol/snapshot/codol_engine_state.c src/codol/player/codol_sway_phase.c src/codol/weapon/codol_variable_zoom.c src/codol/snapshot/codol_player_links_wire.c src/codol/weapon/codol_weapon_registry.c src/codol/player/codol_usercmd.c src/codol/snapshot/codol_sv_state.c src/codol/snapshot/codol_configstrings.c src/codol/weapon/codol_weapon_lock.c src/codol/weapon/codol_weapon_lock_clients.c src/codol/weapon/codol_weapon_bits.c src/codol/weapon/codol_weapon_state.c src/codol/snapshot/codol_playerstate_ext.c -Wl,--gc-sections src/codol/snapshot/codol_radar_state.c src/codol/snapshot/codol_radar_input.c -lm -o $(OBJ_DIR)/test_codol_sv_weapons$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_sv_weapons$(BIN_EXT)
	$(CPP) -m32 -O1 -static-libgcc -static-libstdc++ $(CODOL_INC) tests/test_codol_xanim_abi.cpp -o $(OBJ_DIR)/test_codol_xanim_abi$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_xanim_abi$(BIN_EXT)
	$(CC) -m32 -O1 $(CODOL_INC) tests/test_codol_script_source.c src/codol/script/codol_script_source.c src/codol/assets/codol_caseless.c -o $(OBJ_DIR)/test_codol_script_source$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_script_source$(BIN_EXT)
	$(CC) -m32 -O1 -g -D_GNU_SOURCE $(CODOL_INC) tests/test_codol_admission.c src/codol/net/codol_admission.c src/codol/net/codol_crypto.c src/codol/net/codol_wire.c -L$(TEST_LIB_DIR) -ltomcrypt -lmbedcrypto -o $(OBJ_DIR)/test_codol_admission$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_admission$(BIN_EXT)
	$(CC) -m32 -O1 -g -D_GNU_SOURCE -DCODOL_TEST_COARSE_STAT $(CODOL_INC) tests/test_codol_admission.c src/codol/net/codol_admission.c src/codol/net/codol_crypto.c src/codol/net/codol_wire.c -L$(TEST_LIB_DIR) -ltomcrypt -lmbedcrypto -o $(OBJ_DIR)/test_codol_admission_coarse$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_admission_coarse$(BIN_EXT)
	$(CC) -m32 -O1 -ffunction-sections -fdata-sections -DCODOL_SERVER $(CODOL_INC) tests/test_codol_script_entity.c src/codol/script/codol_script_entity.c -Wl,--gc-sections -o $(OBJ_DIR)/test_codol_script_entity$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_script_entity$(BIN_EXT)
	$(CC) -m32 -O1 -ffunction-sections -fdata-sections -DCODOL_SERVER $(CODOL_INC) tests/test_codol_script_math.c src/codol/script/codol_script_math.c -Wl,--gc-sections -lm -o $(OBJ_DIR)/test_codol_script_math$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_script_math$(BIN_EXT)
	$(CC) -m32 -O2 -ffunction-sections -fdata-sections -DCODOL_SERVER $(CODOL_INC) tests/test_codol_anim_release_names.c src/codol/assets/codol_model_animation.c -Wl,--gc-sections -o $(OBJ_DIR)/test_codol_anim_release_names$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_anim_release_names$(BIN_EXT)
	$(CC) -m32 -msse2 -mfpmath=sse -O1 $(CODOL_INC) tests/test_codol_ability_math.c src/codol/weapon/codol_ability_math.c -lm -o $(OBJ_DIR)/test_codol_ability_math$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_ability_math$(BIN_EXT)
	$(CC) -m32 -O1 $(CODOL_INC) tests/test_codol_profile_push.c src/codol/stats/codol_profile_push.c -o $(OBJ_DIR)/test_codol_profile_push$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_profile_push$(BIN_EXT)
	$(CC) -m32 -O1 -ffunction-sections -fdata-sections -DCODOL_SERVER $(CODOL_INC) tests/test_codol_script_dvar.c src/codol/script/codol_script_dvar.c -Wl,--gc-sections -o $(OBJ_DIR)/test_codol_script_dvar$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_script_dvar$(BIN_EXT)
	$(CC) -m32 -O1 $(CODOL_INC) tests/test_codol_unlock_rules.c src/codol/stats/codol_unlock_rules.c -o $(OBJ_DIR)/test_codol_unlock_rules$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_unlock_rules$(BIN_EXT)
	$(CC) -m32 -O1 $(CODOL_INC) tests/test_codol_csv.c src/codol/assets/codol_stringtable.c -o $(OBJ_DIR)/test_codol_csv$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_csv$(BIN_EXT)
	$(CC) -m32 -O1 $(CODOL_INC) -ffunction-sections -fdata-sections -Wl,--gc-sections tests/test_codol_profile_challenge.c src/codol/stats/codol_profile_challenge.c src/codol/stats/codol_profile.c src/codol/stats/codol_structured_schema.c src/codol/stats/codol_structured_data.c -lm -o $(OBJ_DIR)/test_codol_profile_challenge$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_profile_challenge$(BIN_EXT)
	$(CC) -m32 -O1 $(CODOL_INC) -ffunction-sections -fdata-sections -Wl,--gc-sections tests/test_codol_profile_experience.c src/codol/stats/codol_profile_experience.c src/codol/stats/codol_profile.c src/codol/stats/codol_structured_schema.c src/codol/stats/codol_structured_data.c -o $(OBJ_DIR)/test_codol_profile_experience$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_profile_experience$(BIN_EXT)
	$(CC) -m32 -O1 $(CODOL_INC) -ffunction-sections -fdata-sections -Wl,--gc-sections tests/test_codol_profile_unlock.c src/codol/stats/codol_profile_unlock.c src/codol/stats/codol_unlock_rules.c src/codol/stats/codol_profile_experience.c src/codol/stats/codol_profile_challenge.c src/codol/stats/codol_profile.c src/codol/stats/codol_structured_schema.c src/codol/stats/codol_structured_data.c -lm -o $(OBJ_DIR)/test_codol_profile_unlock$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_profile_unlock$(BIN_EXT)
	$(CC) -m32 -O1 $(CODOL_INC) -ffunction-sections -fdata-sections -Wl,--gc-sections tests/test_codol_profile_clients.c src/codol/stats/codol_profile_clients.c src/codol/stats/codol_profile.c -o $(OBJ_DIR)/test_codol_profile_clients$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_profile_clients$(BIN_EXT)
	$(CC) -m32 -O1 $(CODOL_INC) tests/test_codol_map_custom.c src/codol/assets/codol_map_custom.c -o $(OBJ_DIR)/test_codol_map_custom$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_map_custom$(BIN_EXT)
	$(CC) -m32 -O1 -DCODOL_SERVER -D_GNU_SOURCE $(CODOL_INC) -ffunction-sections -fdata-sections -Wl,--gc-sections tests/test_codol_team_fx.c src/codol/player/codol_team_fx.c src/codol/script/codol_script_fx.c src/codol/snapshot/codol_configstrings.c src/codol/assets/codol_sv_assets.c -o $(OBJ_DIR)/test_codol_team_fx$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_team_fx$(BIN_EXT)
	$(CC) -m32 -O1 $(CODOL_INC) -ffunction-sections -fdata-sections tests/test_codol_profile_character.c src/codol/stats/codol_profile_character.c src/codol/stats/codol_profile.c src/codol/stats/codol_structured_schema.c src/codol/stats/codol_structured_data.c -Wl,--gc-sections -o $(OBJ_DIR)/test_codol_profile_character$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_profile_character$(BIN_EXT)
	$(CC) -m32 -O1 $(CODOL_INC) tests/test_codol_character_variant.c src/codol/assets/codol_character_variant.c -o $(OBJ_DIR)/test_codol_character_variant$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_character_variant$(BIN_EXT)
	$(CC) -m32 -O1 $(CODOL_INC) tests/test_codol_character_item.c src/codol/assets/codol_character_item.c src/codol/assets/codol_character_variant.c -o $(OBJ_DIR)/test_codol_character_item$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_character_item$(BIN_EXT)
	$(CC) -m32 -O1 $(CODOL_INC) -ffunction-sections -fdata-sections tests/test_codol_character_defaults.c src/codol/assets/codol_character_defaults.c src/codol/assets/codol_character_item.c -Wl,--gc-sections -o $(OBJ_DIR)/test_codol_character_defaults$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_character_defaults$(BIN_EXT)
	$(CC) -m32 -O1 $(CODOL_INC) -ffunction-sections -fdata-sections tests/test_codol_character_rig.c src/codol/assets/codol_character_defaults.c src/codol/assets/codol_character_item.c -Wl,--gc-sections -o $(OBJ_DIR)/test_codol_character_rig$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_character_rig$(BIN_EXT)
	$(CC) -m32 -O1 $(CODOL_INC) tests/test_codol_character_visibility.c src/codol/assets/codol_character_visibility.c -o $(OBJ_DIR)/test_codol_character_visibility$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_character_visibility$(BIN_EXT)
	$(CC) -m32 -O1 $(CODOL_INC) tests/test_codol_pose_budget.c src/codol/player/codol_pose_budget.c -o $(OBJ_DIR)/test_codol_pose_budget$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_pose_budget$(BIN_EXT)
	$(CC) -m32 -O1 -g $(CODOL_INC) -ffunction-sections -fdata-sections tests/test_codol_character_composition.c src/codol/player/codol_player_appearance.c src/codol/assets/codol_character_composition.c src/codol/stats/codol_profile_character.c src/codol/stats/codol_profile.c src/codol/stats/codol_structured_schema.c src/codol/stats/codol_structured_data.c src/codol/assets/codol_character_item.c src/codol/assets/codol_character_defaults.c src/codol/assets/codol_character_visibility.c src/codol/assets/codol_character_variant.c -Wl,--gc-sections -o $(OBJ_DIR)/test_codol_character_composition$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_character_composition$(BIN_EXT)
	$(CC) -m32 -O1 -g $(CODOL_INC) -ffunction-sections -fdata-sections tests/test_codol_weapon_lock.c src/codol/weapon/codol_weapon_lock.c src/codol/snapshot/codol_playerstate.c -Wl,--gc-sections -o $(OBJ_DIR)/test_codol_weapon_lock$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_weapon_lock$(BIN_EXT)
	$(CC) -m32 -O1 -g -DCODOL_SERVER $(CODOL_INC) -ffunction-sections -fdata-sections tests/test_codol_weapon_lock_clients.c src/codol/weapon/codol_weapon_lock.c src/codol/weapon/codol_weapon_lock_clients.c src/codol/snapshot/codol_playerstate_ext.c src/codol/player/codol_recoil_state.c src/codol/player/codol_sprint_state.c src/codol/snapshot/codol_game.c src/codol/snapshot/codol_game_reset.c src/codol/player/codol_usercmd.c -Wl,--gc-sections src/codol/snapshot/codol_radar_state.c src/codol/snapshot/codol_radar_input.c -o $(OBJ_DIR)/test_codol_weapon_lock_clients$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_weapon_lock_clients$(BIN_EXT)
	$(CC) -m32 -O1 -g -DCODOL_SERVER $(CODOL_INC) -ffunction-sections -fdata-sections tests/test_codol_weapon_lock_missile.c src/codol/weapon/codol_weapon_lock_missile.c src/codol/weapon/codol_weapon_lock.c src/codol/weapon/codol_weapon_lock_clients.c src/codol/snapshot/codol_playerstate_ext.c src/codol/weapon/codol_missile_positions.c -Wl,--gc-sections -o $(OBJ_DIR)/test_codol_weapon_lock_missile$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_weapon_lock_missile$(BIN_EXT)
	$(CC) -m32 -O1 -g -DCODOL_SERVER $(CODOL_INC) -ffunction-sections -fdata-sections tests/test_codol_weapon_lock_fire.c src/codol/weapon/codol_weapon_lock_fire.c src/codol/weapon/codol_weapon_native.c src/codol/weapon/codol_weapon_lock.c src/codol/weapon/codol_weapon_lock_clients.c src/codol/snapshot/codol_playerstate_ext.c -Wl,--gc-sections -o $(OBJ_DIR)/test_codol_weapon_lock_fire$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_weapon_lock_fire$(BIN_EXT)
	$(CC) -m32 -O1 -g -DCODOL_SERVER $(CODOL_INC) -ffunction-sections -fdata-sections tests/test_codol_script_weapon_lock.c src/codol/script/codol_script_weapon_lock.c src/codol/weapon/codol_weapon_lock.c src/codol/weapon/codol_weapon_lock_clients.c src/codol/snapshot/codol_playerstate_ext.c -Wl,--gc-sections -o $(OBJ_DIR)/test_codol_script_weapon_lock$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_script_weapon_lock$(BIN_EXT)
	$(CC) -m32 -O1 -DCODOL_SERVER $(CODOL_INC) tests/test_codol_script_server.c src/codol/script/codol_script_server.c -o $(OBJ_DIR)/test_codol_script_server$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_script_server$(BIN_EXT)
	$(CC) -m32 -O1 -DCODOL_SERVER $(CODOL_INC) tests/test_codol_vehicle_nodes.c src/codol/script/codol_script_vehicle_nodes.c -lm -o $(OBJ_DIR)/test_codol_vehicle_nodes$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_vehicle_nodes$(BIN_EXT)
	$(CC) -m32 -O1 -ffunction-sections -fdata-sections -DCODOL_SERVER $(CODOL_INC) tests/test_codol_animation_tables.c src/codol/player/codol_animation_tables.c -Wl,--gc-sections -o $(OBJ_DIR)/test_codol_animation_tables$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_animation_tables$(BIN_EXT)
	$(NASM) -f elf -dCODOL_SERVER src/asmsource/_bg_animation_mp.asm -o $(OBJ_DIR)/test_codol_dive_bg_anim.o
	$(CC) -m32 -msse2 -mfpmath=sse -O1 -g -DCODOL_SERVER -DBG_AnimScriptEvent=test_BG_AnimScriptEvent $(CODOL_INC) -c src/codol/player/codol_dive.c -o $(OBJ_DIR)/test_codol_dive_obj.o
	$(CC) -m32 -msse2 -mfpmath=sse -O1 -g -no-pie -DCODOL_SERVER -D_GNU_SOURCE $(CODOL_INC) tests/test_codol_dive_and_anim_eflags.c src/codol/player/codol_animation_tables.c $(OBJ_DIR)/test_codol_dive_obj.o $(OBJ_DIR)/test_codol_dive_bg_anim.o -lm -o $(OBJ_DIR)/test_codol_dive_and_anim_eflags$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_dive_and_anim_eflags$(BIN_EXT)
	$(CC) -m32 -O1 $(CODOL_INC) tests/test_codol_trigger_models.c src/codol/collision/codol_map_entities.c -lm -o $(OBJ_DIR)/test_codol_trigger_models$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_trigger_models$(BIN_EXT)
	$(CC) -m32 -O1 -ffunction-sections -fdata-sections -DCODOL_SERVER $(CODOL_INC) tests/test_codol_script_menu.c src/codol/script/codol_script_menu.c src/codol/snapshot/codol_configstrings.c src/codol/snapshot/codol_sv_state.c -Wl,--gc-sections -o $(OBJ_DIR)/test_codol_script_menu$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_script_menu$(BIN_EXT)
	$(CPP) -m32 -O1 $(CODOL_INC) tests/test_codol_script_lower.cpp src/codol/script/codol_script_lower.cpp src/codol/script/codol_script_macros.cpp -o $(OBJ_DIR)/test_codol_script_lower$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_script_lower$(BIN_EXT)
	$(CPP) -m32 -O1 -static-libgcc -static-libstdc++ $(CODOL_INC) tests/test_codol_xanim_native.cpp src/codol/assets/codol_xanim_native.cpp -o $(OBJ_DIR)/test_codol_xanim_native$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_xanim_native$(BIN_EXT)
	$(NASM) -f elf src/asmsource/_xanim_calc.asm -o $(OBJ_DIR)/test_codol_xanim_eval_asm.o
	$(NASM) -f elf tests/codol_xanim_eval_adapter.asm -o $(OBJ_DIR)/test_codol_xanim_eval_adapter.o
	$(NASM) -f elf src/asmsource/_codol_xanim_eval.asm -o $(OBJ_DIR)/test_codol_xanim_dispatch.o
	$(CPP) -m32 -msse2 -O1 -no-pie $(CODOL_INC) tests/test_codol_xanim_eval.cpp src/codol/assets/codol_xanim_native.cpp $(OBJ_DIR)/test_codol_xanim_eval_asm.o $(OBJ_DIR)/test_codol_xanim_eval_adapter.o $(OBJ_DIR)/test_codol_xanim_dispatch.o -o $(OBJ_DIR)/test_codol_xanim_eval$(BIN_EXT)
	timeout 15s ./$(OBJ_DIR)/test_codol_xanim_eval$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_effects_native$(BIN_EXT)
	$(NASM) -f elf src/asmsource/_xmodel_load_obj.asm -o $(OBJ_DIR)/test_codol_model_flags_asm.o
	$(CC) -m32 -O1 $(CODOL_INC) tests/test_codol_model_flags.c $(OBJ_DIR)/test_codol_model_flags_asm.o -Wl,--gc-sections -o $(OBJ_DIR)/test_codol_model_flags$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_model_flags$(BIN_EXT)
	python3 tests/test_codol_stream_models.py
	$(CC) -m32 -O1 -ffunction-sections -fdata-sections -DCODOL_SERVER -D_GNU_SOURCE $(CODOL_INC) tests/test_codol_stream_fs.c src/codol/assets/codol_sv_xmodel.c src/codol/assets/codol_stream_model.c -Wl,--gc-sections -o $(OBJ_DIR)/test_codol_stream_fs$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_stream_fs$(BIN_EXT)
	python3 tests/test_codol_iwd_crypto.py
endif

# Standalone portable 32-bit C & Python tests (run on both Windows MSYS2 and Linux/CI).
.PHONY: test-codol-weapon-state-map-portable
test-codol-weapon-state-map-portable: | $(OBJ_DIR)
	$(CC) -m32 -O1 -g $(CODOL_INC) tests/test_codol_319_weapon_state_map.c src/codol/r319/codol_319_weapon_state_map.c -o $(OBJ_DIR)/test_codol_319_weapon_state_map$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_319_weapon_state_map$(BIN_EXT)

.PHONY: test-codol-v461-cache
test-codol-v461-cache: | $(OBJ_DIR)
	$(CC) -m32 -O1 -g -Wall -Wextra -Werror $(CODOL_INC) tests/test_codol_v461_cache.c src/codol/assets/v461/v461_bin_cache.c -o $(OBJ_DIR)/test_codol_v461_cache$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_v461_cache$(BIN_EXT)

.PHONY: test-codol-baseline
test-codol-baseline: | $(OBJ_DIR)
	$(CC) -m32 -O1 -g -Wall -Wextra -Werror -DCODOL_SERVER $(CODOL_INC) tests/test_codol_baseline_319_c.c src/codol/r319/codol_319_weapon_state_map.c -o $(OBJ_DIR)/test_codol_baseline_319_c$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_baseline_319_c$(BIN_EXT)
	$(PYTHON) tests/test_codol_baseline_319.py

.PHONY: test-codol-manifest
test-codol-manifest: | $(OBJ_DIR)
	$(CC) -m32 -O1 -g -Wall -Wextra -Werror $(CODOL_INC) tests/test_codol_manifest.c src/codol/codol_manifest.c -o $(OBJ_DIR)/test_codol_manifest$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_manifest$(BIN_EXT)
	$(PYTHON) tests/test_gen_server_manifest.py

.PHONY: test-r1xo-bot-spatial
test-r1xo-bot-spatial: | $(OBJ_DIR)
	$(CC) -m32 -O1 -g -Wall -Wextra -Werror -DR1XO_BOT_SPATIAL_STANDALONE $(CODOL_INC) tests/test_r1xo_bot_spatial.c src/codol/player/r1xo_bot_spatial.c -lm -o $(OBJ_DIR)/test_r1xo_bot_spatial$(BIN_EXT)
	./$(OBJ_DIR)/test_r1xo_bot_spatial$(BIN_EXT)

.PHONY: test-codol-portable
test-codol-portable: lint test-codol-weapon-state-map-portable test-codol-pmweapon-diff test-codol-altfire test-codol-v461-cache test-codol-manifest test-r1xo-bot-spatial test-codol-baseline
	$(PYTHON) tools/verify_script_provenance.py --skip-if-missing
	$(PYTHON) tests/oracle_319/test_oracle_319.py
	$(PYTHON) tests/test_codol_dmz_wire.py
	$(PYTHON) tests/test_survival_pve_319.py
	$(PYTHON) tests/test_winners_circle_319.py
	$(PYTHON) tests/test_pre010_ufo_roundstart.py
	$(PYTHON) tests/test_r1xo_static_spawn_event_parity.py
	$(PYTHON) tests/test_codol_audit_hardening.py
	$(PYTHON) tests/test_r1xo_ff.py
	$(PYTHON) tests/test_r1xo_voice_optin.py
	$(PYTHON) tests/test_r1xo_zhunt_td_319.py
	$(PYTHON) tests/test_r1xo_bot_player_isolation.py
ifeq ($(PYTHON),python3)
	$(PYTHON) tests/test_codol_stream_models.py
	$(PYTHON) tests/test_codol_iwd_crypto.py
endif

# Differential/golden test for the 3.19 PM_Weapon modules, including one
# scenario per weapon state 23..34. Standalone (no gen.c oracle); works on the
# Windows tree too, unlike the Linux-only block above.
.PHONY: test-codol-pmweapon-diff
test-codol-pmweapon-diff: | $(OBJ_DIR)
	$(CC) -m32 -msse2 -mfpmath=sse -O1 -g -DCODOL_SERVER $(CODOL_INC) tests/test_codol_319_pmweapon_diff.c $(wildcard src/codol/r319/pmweapon/*.c) src/codol/r319/codol_319_iw4_timings.c -lm -o $(OBJ_DIR)/test_codol_319_pmweapon_diff$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_319_pmweapon_diff$(BIN_EXT)

# Regression test for 3.19 alt-fire wire aliasing, ADS reload, Class 2
# alt-slot leakage, and UATT underbarrels (standalone, works on Windows & Linux).
.PHONY: test-codol-altfire
test-codol-altfire: | $(OBJ_DIR)
	$(CC) -m32 -msse2 -mfpmath=sse -O1 -g -Wall -Wextra -Werror -DCODOL_SERVER $(CODOL_INC) -c tests/test_codol_319_altfire_reload.c -o $(OBJ_DIR)/test_codol_319_altfire_reload_main.o
	$(CC) -m32 -msse2 -mfpmath=sse -O1 -g -DCODOL_SERVER $(CODOL_INC) $(OBJ_DIR)/test_codol_319_altfire_reload_main.o src/codol/snapshot/codol_qa_inventory.c src/codol/r319/codol_319_pmweapon_bridge.c src/codol/r319/codol_319_iw4_timings.c src/codol/r319/codol_319_weapon_state_map.c $(wildcard src/codol/r319/pmweapon/*.c) src/codol/weapon/codol_weapon_bits.c -lm -o $(OBJ_DIR)/test_codol_319_altfire_reload$(BIN_EXT)
	./$(OBJ_DIR)/test_codol_319_altfire_reload$(BIN_EXT)

PM319_OBJS=$(OBJ_DIR)/pm319_defs.o $(OBJ_DIR)/pm319_util.o $(OBJ_DIR)/pm319_ads.o $(OBJ_DIR)/pm319_sprint_move.o $(OBJ_DIR)/pm319_switch.o $(OBJ_DIR)/pm319_reload.o $(OBJ_DIR)/pm319_fire.o $(OBJ_DIR)/pm319_weapon.o
V461_OBJS=$(OBJ_DIR)/v461_ncs.o $(OBJ_DIR)/v461_weapon.o $(OBJ_DIR)/v461_attach.o $(OBJ_DIR)/v461_tables.o $(OBJ_DIR)/v461_ifs_cache.o
$(PM319_OBJS) $(V461_OBJS): DCFLAGS += -Wall -Wextra

# Stack-canary build of the ported 3.19 weapon code (make ... CODOL_SSP=1): finds a local buffer overrun;
# __stack_chk_fail logs the overrunning function before it stops the server.
ifdef CODOL_SSP
$(PM319_OBJS) $(OBJ_DIR)/codol_319_pmweapon_bridge.o: DCFLAGS += -fstack-protector-all -DCODOL_SSP
endif
