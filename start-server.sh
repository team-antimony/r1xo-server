#!/bin/sh
# r1xo dedicated server launcher for POSIX hosts.
#
# Mirrors start-server.ps1: same defaults, same preflight, same argument list, but paths are absolute
# POSIX paths and the server runs in the foreground so systemd/supervisors can own it.
#
#   ./start-server.sh -GameDir /games/CODOL_3.19.26.22     first time (saved in data/local.json)
#   ./start-server.sh                                      mp, war on mp_nuked, UDP 28962
#   ./start-server.sh -Map mp_raid -Gametype dm
#   ./start-server.sh -Mode zm                             UDP 28966
#   ./start-server.sh -Mode private                        UDP 28970
#   ./start-server.sh -BindIp 0.0.0.0 -Rcon 'change-me'    public listing on the default master
#   ./start-server.sh -NoMaster                            no master listing
#   ./start-server.sh -DryRun                              print the command line, start nothing
#   ./start-server.sh -PrepareOnly                         write home/config, print exe and arguments
#
# A native bin/codoMP_319 is used when present. Otherwise bin/codoMP_319.exe is run through Wine
# (WoW64) with CODOL_HEADLESS=1 and Z:-mapped paths; no native Linux build is required.

set -u

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
DATA="$ROOT/data"
BIN="$ROOT/bin"

Mode=mp
Port=
Map=
Gametype=
BindIp=127.0.0.1
Rcon=r1modlocal
Master=
NoMaster=0
JoinPassword=
Motd=
Cheats=0
Background=0
GameDir=
Exe=
Runner=
WineBin=${R1_WINE:-wine}
OldKeys=0
Mod=
FastDl=
QaModels=0
QaAnimTrees=0
PrepareOnly=0
DryRun=0

usage() {
    sed -n '2,22p' "$0" | sed 's/^# \{0,1\}//'
}

while [ $# -gt 0 ]; do
    case "$1" in
        -Mode|--mode) Mode=${2:-}; shift 2 ;;
        -Port|--port) Port=${2:-}; shift 2 ;;
        -Map|--map) Map=${2:-}; shift 2 ;;
        -Gametype|--gametype) Gametype=${2:-}; shift 2 ;;
        -BindIp|--bindip) BindIp=${2:-}; shift 2 ;;
        -Rcon|--rcon) Rcon=${2:-}; shift 2 ;;
        -Master|--master) Master=${2:-}; shift 2 ;;
        -NoMaster|--nomaster) NoMaster=1; shift ;;
        -JoinPassword|--joinpassword) JoinPassword=${2:-}; shift 2 ;;
        -Motd|--motd) Motd=${2:-}; shift 2 ;;
        -Cheats|--cheats) Cheats=1; shift ;;
        -Background|--background) Background=1; shift ;;
        -Hidden|--hidden) Background=1; shift ;;
        -GameDir|--gamedir) GameDir=${2:-}; shift 2 ;;
        -Exe|--exe) Exe=${2:-}; shift 2 ;;
        -OldKeys|--oldkeys) OldKeys=1; shift ;;
        -Mod|--mod) Mod=${2:-}; shift 2 ;;
        -FastDl|--fastdl) FastDl=${2:-}; shift 2 ;;
        -QaModels|--qamodels) QaModels=1; shift ;;
        -QaAnimTrees|--qaanimtrees) QaAnimTrees=1; shift ;;
        -PrepareOnly|--prepareonly) PrepareOnly=1; shift ;;
        -DryRun|--dryrun) DryRun=1; shift ;;
        -h|-help|--help) usage; exit 0 ;;
        *) echo "unknown option: $1 (try --help)" >&2; exit 2 ;;
    esac
done

case "$Mode" in
    mp|zm|private) ;;
    *) echo "invalid -Mode '$Mode' (mp, zm, private)" >&2; exit 2 ;;
esac

if [ ! -d "$DATA" ]; then
    echo "missing $DATA (extract the server package here)" >&2
    exit 1
fi

# first value of an ini/json style key:  key = "value"  /  "Key":"value"
ini_value() {
    # ini:  game_dir_319 = "path"      json:  {"GameDir":"path"}
    sed -n -e "s/^[[:space:]]*$2[[:space:]]*=[[:space:]]*\"\{0,1\}\([^\"]*\)\"\{0,1\}[[:space:]]*$/\1/p" \
           -e "s/.*\"$2\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" "$1" 2>/dev/null | head -n 1
}

if [ -z "$GameDir" ] && [ -n "${R1_GAME_DIR:-}" ]; then
    GameDir=$R1_GAME_DIR
fi
if [ -z "$GameDir" ] && [ -f "$DATA/local.json" ]; then
    GameDir=$(ini_value "$DATA/local.json" 'GameDir')
    case "$GameDir" in
        /*) ;;
        *) [ -n "$GameDir" ] && GameDir="$ROOT/$GameDir" ;;
    esac
fi
if [ -z "$GameDir" ]; then
    echo '3.19 game folder not configured. Run: ./start-server.sh -GameDir /path/to/CODOL_3.19.26.22' >&2
    exit 1
fi
GameDir=${GameDir%/}
if [ ! -d "$GameDir/client_shipRetail/chinese" ] && [ ! -d "$GameDir/IIPS/IIPSDownload" ]; then
    echo "not a 3.19 client folder (missing client_shipRetail/chinese and IIPS/IIPSDownload): $GameDir" >&2
    exit 1
fi
if [ ! -f "$DATA/local.json" ]; then
    mkdir -p "$DATA"
    printf '{"GameDir":"%s"}\n' "$GameDir" > "$DATA/local.json"
fi

# shared login key: the portable folder keeps the backend's copy beside the server
SecurityKey="$DATA/state/securitykey.bin"
for candidate in "$ROOT/../backend/state/securitykey.bin" "$ROOT/../client/backend/state/securitykey.bin"; do
    if [ -f "$candidate" ]; then SecurityKey=$candidate; break; fi
done
if [ ! -f "$SecurityKey" ]; then
    mkdir -p "$DATA/state"
    head -c 16 /dev/urandom > "$SecurityKey"
fi
mkdir -p "$DATA/state/profiles"

zm=0; private=0
[ "$Mode" = zm ] && zm=1
[ "$Mode" = private ] && private=1
defaultPort=28962
[ "$zm" = 1 ] && defaultPort=28966
[ "$private" = 1 ] && defaultPort=28970
Port=${Port:-$defaultPort}
if [ -z "$Map" ]; then
    if [ "$zm" = 1 ]; then Map=zm_asylum_sh; else Map=mp_nuked; fi
fi
if [ -z "$Gametype" ]; then
    if [ "$zm" = 1 ]; then Gametype=zm; else Gametype=war; fi
fi

if [ -z "$Master" ] && [ "$private" = 0 ] && [ "$NoMaster" = 0 ]; then
    Master=${R1_MASTER:-master.imaginary.network:20810}
fi
[ "$Mode" = mp ] && [ "$Cheats" = 1 ] && Master=

if [ -z "$Exe" ] && [ "$private" = 1 ]; then
    Exe=${R1_PRIVATE_EXE:-}
fi
if [ -z "$Exe" ]; then
    if [ -x "$BIN/codoMP_319" ]; then
        Exe="$BIN/codoMP_319"
        Runner=native
    elif [ -f "$BIN/codoMP_319.exe" ]; then
        Exe="$BIN/codoMP_319.exe"
        Runner=wine
    else
        echo "not built: $BIN/codoMP_319 or $BIN/codoMP_319.exe (run tools/BUILD-CODOL.ps1 or copy bin/)" >&2
        exit 1
    fi
elif [ "${Exe#/}" = "$Exe" ] && [ -f "$BIN/$Exe" ]; then
    Exe="$BIN/$Exe"
fi
if [ ! -f "$Exe" ]; then
    echo "not built: $Exe" >&2
    exit 1
fi
if [ -z "$Runner" ]; then
    case "$Exe" in
        *.exe|*.EXE) Runner=wine ;;
        *) Runner=native ;;
    esac
fi
if [ "$Runner" = wine ] && ! command -v "$WineBin" >/dev/null 2>&1; then
    echo "$Exe needs Wine: '$WineBin' is not in PATH (install wine, or set R1_WINE)" >&2
    exit 1
fi

# A Wine program cannot use POSIX paths. Wine's Z: drive maps the POSIX root, so every path that
# reaches argv or codomp319.cfg is converted when the Windows binary is selected.
wpath() {
    if [ "$Runner" = wine ]; then
        case "$1" in
            [A-Za-z]:*) printf '%s' "$1" ;;
            *) printf 'Z:%s' "$1" | tr '/' '\\' ;;
        esac
    else
        printf '%s' "$1"
    fi
}

if [ "$private" = 1 ]; then
    name="private-$Port"
elif [ "$Port" != "$defaultPort" ]; then
    name="$Mode-$Port"
else
    name=$Mode
fi
ServerHome="$DATA/home/$name"
Template="$DATA/home-template/$([ "$zm" = 1 ] && echo zm || echo mp)"

if [ -e "$DATA/home-template/common/main/sh1x_svr_scripts.iwd" ] && [ ! -e "$DATA/home-template/common/main/r1xo_svr_scripts.iwd" ]; then
    mv "$DATA/home-template/common/main/sh1x_svr_scripts.iwd" "$DATA/home-template/common/main/r1xo_svr_scripts.iwd"
fi
for need in "$DATA/scripts" "$DATA/home-template/common/main/r1xo_svr_scripts.iwd"; do
    if [ ! -e "$need" ]; then
        echo "missing unified server data: $need (run tools/import-data.ps1)" >&2
        exit 1
    fi
done
KeyExe="$GameDir/codoMP_client_shipRetail.exe"
if [ ! -f "$DATA/base/c1_keys.bin" ] && [ ! -f "$KeyExe" ]; then
    echo "missing archive keys: neither $DATA/base/c1_keys.bin nor $KeyExe" >&2
    exit 1
fi

# home: copy the template main pack and mode extras, then write the config
mkdir -p "$ServerHome/main"
rm -f "$ServerHome/main/sh1x_svr_scripts.iwd"
for f in r1xo_svr_scripts.iwd botnames.txt; do
    src="$DATA/home-template/common/main/$f"
    dst="$ServerHome/main/$f"
    if [ -f "$src" ] && { [ ! -f "$dst" ] || ! cmp -s "$src" "$dst"; }; then
        cp -f "$src" "$dst"
    fi
done
if [ -d "$Template" ]; then
    for sub in codol_animtrees codol_rawfiles; do
        if [ -d "$Template/$sub" ] && [ ! -d "$ServerHome/$sub" ]; then
            cp -R "$Template/$sub" "$ServerHome/$sub"
        fi
    done
fi

cfgTemplate="$ROOT/config/codomp319.$([ "$zm" = 1 ] && echo zm || echo mp).cfg.in"
if [ ! -f "$cfgTemplate" ]; then
    echo "missing $cfgTemplate" >&2
    exit 1
fi
if [ -d "$DATA/rawfiles" ]; then RawDir="$DATA/rawfiles"; else RawDir="$DATA/319raw"; fi
cfg="$ServerHome/main/codomp319.cfg"
sed_escape() { printf '%s' "$1" | sed 's/[\\&|]/\\&/g'; }
cfgData=$(wpath "$DATA")
cfgRaw=$(wpath "$RawDir")
cfgGame=$(wpath "$GameDir")
sed -e "s|{DATA}|$(sed_escape "$cfgData")|g" \
    -e "s|{RAW}|$(sed_escape "$cfgRaw")|g" \
    -e "s|{GAME}|$(sed_escape "$cfgGame")|g" \
    "$cfgTemplate" > "$cfg"
sed -i "s|^set g_gametype .*|set g_gametype $Gametype|" "$cfg"
if [ "$QaAnimTrees" = 1 ]; then
    sed -i 's| animtrees/animated_props.atr animtrees/vehicles.atr||' "$cfg"
fi
if [ -n "$Motd" ]; then
    printf 'set sv_motd "%s"\n' "$(printf '%s' "$Motd" | sed 's/"/'"'"'/g')" >> "$cfg"
fi

# argument list: each +set is three argv words, so quoting stays intact
set -- \
    +set codol_qaGamestateProbe 1 +set codol_qaSnapshotProbe 1 +set codol_qaUsermoveProbe 1 \
    +set codol_qaConstChecksum 4290080126 +set codol_pushSecureProfile 0 \
    +set codol_qaEntityTypes 1 +set codol_qaHud 1 \
    +set codol_scriptErrorsFatal 0 +set codol_dtlsQa 1 \
    +set rcon_password "$Rcon" +set dedicated 1 \
    +set fs_basepath "$(wpath "$DATA/base")" +set fs_homepath "$(wpath "$ServerHome")" \
    +set codol_zonePath "$(wpath "$DATA/base/client_shipRetail/chinese")" \
    +set net_enabled 1 +set net_ip "$BindIp" +set net_port "$Port" \
    +set logfile 1 +set developer 0 \
    +set sv_fps "$([ "$zm" = 1 ] && echo 20 || echo 30)" \
    +set codol_scriptPath "$(wpath "$DATA/scripts")" \
    +set codol_scriptOverlay "$(wpath "$DATA/overlays/r1dbg")" \
    +set codol_scriptNativeOverlay "$(wpath "$ROOT/scripts/overlay319")" \
    +set codol_scriptR1Path "$(wpath "$ROOT/scripts/r1")" \
    +set codol_securityKeyPath "$(wpath "$SecurityKey")" \
    +set codol_admissionPath "$(wpath "$DATA/state/game_admissions.txt")" +set codol_admissionRequired 0 \
    +set codol_profilePath "$(wpath "$DATA/state/profiles")" \
    +set codol_zoneType "$([ "$zm" = 1 ] && echo zm || echo mp)"
if [ -d "$DATA/zones-compat" ]; then
    set -- "$@" +set codol_qaZonePath "$(wpath "$DATA/zones-compat")"
fi
if [ "$OldKeys" = 0 ] && [ -f "$KeyExe" ]; then
    set -- "$@" +set codol_clientExe "$(wpath "$KeyExe")"
fi
if [ -d "$DATA/models" ]; then
    set -- "$@" +set codol_319ModelPath "$(wpath "$DATA/models")"
fi
set -- "$@" +set codol_319ModelCachePath "$(wpath "$DATA/cache/models")"
if [ "$QaModels" = 1 ] && [ -d "$DATA/models-qa-3.3.3.3" ]; then
    set -- "$@" +set codol_qaModelPath "$(wpath "$DATA/models-qa-3.3.3.3")"
fi
if [ "$private" = 1 ]; then
    if [ "$Cheats" = 1 ]; then hostname='r1xo private match'; else hostname='r1xo hosted match'; fi
    set -- +set sv_hostname "$hostname" "$@"
fi

levelMap=$Map
case "$Map" in
    coop_survival_*) levelMap=${Map#coop_survival_} ;;
esac
if [ "$zm" = 0 ]; then
    case "$Map" in
        coop_survival_*) sessionMap=$Map ;;
        *) if [ "$Gametype" = coop ]; then sessionMap="coop_survival_$Map"; else sessionMap=$Map; fi ;;
    esac
    set -- "$@" +set codol_sessionMap "$sessionMap"
fi

usermaps=${R1_USERMAPS:-$GameDir/usermaps}
case "$usermaps" in
    /*) ;;
    *) usermaps="$ROOT/$usermaps" ;;
esac
set -- "$@" \
    +exec codomp319.cfg \
    +set codol_319ZonePath "$(wpath "$GameDir/client_shipRetail/chinese")" \
    +set codol_usermapsPath "$(wpath "$usermaps")" \
    +set codol_319IipsPath "$(wpath "$GameDir")" \
    +set codol_319CachePath "$(wpath "$DATA/cache/zones")"

if [ "$private" = 1 ]; then
    trace=${R1_PRIVATE_TRACE:-0}
    case "$Exe" in *_debug*) [ -n "${R1_PRIVATE_TRACE:-}" ] || trace=1 ;; esac
    set -- "$@" +set codol_319TracePmWeapon "$trace"
fi
if [ "$zm" = 1 ]; then
    set -- "$@" +set sv_mapRotation "map $Map" +set sv_mapRotationCurrent "map $Map" +set scr_codol_bots 0
fi
set -- "$@" +set g_gametype "$Gametype" +set codol_319WorldGunLink 1 +set bg_bounces 0
if [ -n "$Master" ] && [ "$Master" != - ]; then
    set -- "$@" +set sv_master1 "$Master"
fi
if [ -n "$JoinPassword" ] && [ "$JoinPassword" != - ]; then
    set -- "$@" +set r1_joinPassword "$JoinPassword"
fi
if [ -n "$Mod" ]; then
    case "$Mod" in
        *[!A-Za-z0-9_.-]*|*..*) echo "Invalid -Mod name: $Mod" >&2; exit 2 ;;
    esac
    modDir=
    for candidate in "$ROOT/mods/$Mod" "$DATA/overlays/$Mod" "$ROOT/../client/mods/$Mod" "$ROOT/../mods/$Mod"; do
        if [ -d "$candidate" ]; then modDir=$candidate; break; fi
    done
    if [ -n "$modDir" ]; then
        set -- "$@" +set codol_scriptOverlay "$(wpath "$modDir")"
    fi
    set -- "$@" +set r1_clientMod "$Mod"
fi
if [ -n "$FastDl" ]; then
    case "$FastDl" in
        http://*|https://*) ;;
        *) echo "Invalid -FastDl URL (must start with http:// or https://): $FastDl" >&2; exit 2 ;;
    esac
    set -- "$@" +set sv_wwwDownload 1 +set sv_wwwBaseURL "${FastDl%/}"
fi
case "$Gametype" in
    coop|survival) set -- "$@" +set fs_game coop ;;
esac
if [ "$Cheats" = 1 ]; then
    set -- "$@" +devmap "$levelMap"
else
    set -- "$@" +map "$levelMap"
fi

if [ "$PrepareOnly" = 1 ]; then
    printf '%s\n' "$Exe"
    for arg in "$@"; do printf '%s\n' "$arg"; done
    exit 0
fi
if [ "$DryRun" = 1 ]; then
    if [ "$Runner" = wine ]; then
        printf 'cd %s && exec env CODOL_HEADLESS=1 WINEDEBUG=%s %s' "$BIN" "${WINEDEBUG:--all}" "$WineBin"
    else
        printf 'cd %s && exec' "$BIN"
    fi
    printf ' %s' "$Exe"
    for arg in "$@"; do printf ' %s' "$arg"; done
    printf '\n'
    exit 0
fi

# UDP port check where the tools exist; the server itself fails cleanly if a port is taken
if command -v ss >/dev/null 2>&1; then
    if ss -lun 2>/dev/null | awk '{print $5}' | grep -q ":$Port\$"; then
        echo "UDP port $Port is already in use (another server?). Pick another with -Port." >&2
        exit 1
    fi
fi

cd "$BIN" || exit 1
if [ "$Runner" = wine ]; then
    if [ "$Background" = 1 ]; then
        nohup env CODOL_HEADLESS=1 WINEDEBUG="${WINEDEBUG:--all}" \
            WINEDLLOVERRIDES="${WINEDLLOVERRIDES:-mscoree,mshtml=}" \
            "$WineBin" "$Exe" "$@" >/dev/null 2>&1 &
        echo "codoMP_319 ($Mode, wine) pid $! on $BindIp:$Port, $Gametype on $Map. Log: $ServerHome/main/qconsole.log"
    else
        echo "codoMP_319 ($Mode, wine) on $BindIp:$Port, $Gametype on $Map. Log: $ServerHome/main/qconsole.log"
        exec env CODOL_HEADLESS=1 WINEDEBUG="${WINEDEBUG:--all}" \
            WINEDLLOVERRIDES="${WINEDLLOVERRIDES:-mscoree,mshtml=}" \
            "$WineBin" "$Exe" "$@"
    fi
elif [ "$Background" = 1 ]; then
    nohup "$Exe" "$@" >/dev/null 2>&1 &
    echo "codoMP_319 ($Mode) pid $! on $BindIp:$Port, $Gametype on $Map. Log: $ServerHome/main/qconsole.log"
else
    echo "codoMP_319 ($Mode) on $BindIp:$Port, $Gametype on $Map. Log: $ServerHome/main/qconsole.log"
    exec "$Exe" "$@"
fi
