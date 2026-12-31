#!/bin/sh
# r1xo dedicated server launcher for POSIX hosts (native bin/r1xo_dedrun or Wine r1xo_dedrun.exe).
#
#   ./start-server.sh -GameDir /games/CODOL_3.19.26.22     first time (saved in data/local.json)
#   ./start-server.sh                                      mp, war on mp_nuked, UDP 28962
#   ./start-server.sh -Map mp_raid -Gametype dm
#   ./start-server.sh -Mode private                        UDP 28970
#   ./start-server.sh -BindIp 0.0.0.0 -Rcon 'change-me'    public listing on the default master
#   ./start-server.sh -NoMaster                            no master listing
#   ./start-server.sh -DryRun                              print command line without starting
#   ./start-server.sh -PrepareOnly                         write home/config, print exe and arguments

set -u

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
DATA="$ROOT/data"
BIN="$ROOT/bin"

Mode=mp
Port=
Map=mp_nuked
Gametype=war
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
Mod=
FastDl=
PrepareOnly=0
DryRun=0

usage() {
    sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'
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
        -Background|--background|-Hidden|--hidden) Background=1; shift ;;
        -GameDir|--gamedir) GameDir=${2:-}; shift 2 ;;
        -Exe|--exe) Exe=${2:-}; shift 2 ;;
        -Mod|--mod) Mod=${2:-}; shift 2 ;;
        -FastDl|--fastdl) FastDl=${2:-}; shift 2 ;;
        -PrepareOnly|--prepareonly) PrepareOnly=1; shift ;;
        -DryRun|--dryrun) DryRun=1; shift ;;
        -h|-help|--help) usage; exit 0 ;;
        *) echo "unknown option: $1 (try --help)" >&2; exit 2 ;;
    esac
done

case "$Mode" in
    mp|private) ;;
    *) echo "invalid -Mode '$Mode' (mp, private)" >&2; exit 2 ;;
esac

if [ ! -d "$DATA" ]; then
    echo "missing $DATA (extract the server package here)" >&2
    exit 1
fi

# Resolve 3.19 game directory: -GameDir -> R1_GAME_DIR -> data/local.json
if [ -z "$GameDir" ] && [ -n "${R1_GAME_DIR:-}" ]; then
    GameDir=$R1_GAME_DIR
fi
if [ -z "$GameDir" ] && [ -f "$DATA/local.json" ]; then
    GameDir=$(sed -n 's/.*"GameDir"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$DATA/local.json" 2>/dev/null | head -n 1)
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

# Shared login key
SecurityKey="$DATA/state/securitykey.bin"
for candidate in "$ROOT/../backend/state/securitykey.bin" "$ROOT/../client/backend/state/securitykey.bin"; do
    if [ -f "$candidate" ]; then SecurityKey=$candidate; break; fi
done
if [ ! -f "$SecurityKey" ]; then
    mkdir -p "$DATA/state"
    head -c 16 /dev/urandom > "$SecurityKey"
fi
mkdir -p "$DATA/state/profiles"

private=0
[ "$Mode" = private ] && private=1
defaultPort=28962
[ "$private" = 1 ] && defaultPort=28970
Port=${Port:-$defaultPort}

if [ -z "$Master" ] && [ "$private" = 0 ] && [ "$NoMaster" = 0 ]; then
    Master=${R1_MASTER:-master.imaginary.network:20810}
fi
[ "$private" = 0 ] && [ "$Cheats" = 1 ] && Master=

if [ -z "$Exe" ] && [ "$private" = 1 ]; then Exe=${R1_PRIVATE_EXE:-}; fi
if [ -z "$Exe" ]; then
    if [ -x "$BIN/r1xo_dedrun" ]; then
        Exe="$BIN/r1xo_dedrun"; Runner=native
    elif [ -f "$BIN/r1xo_dedrun.exe" ]; then
        Exe="$BIN/r1xo_dedrun.exe"; Runner=wine
    else
        echo "not built: $BIN/r1xo_dedrun or $BIN/r1xo_dedrun.exe" >&2
        exit 1
    fi
elif [ "${Exe#/}" = "$Exe" ] && [ -f "$BIN/$Exe" ]; then
    Exe="$BIN/$Exe"
fi
[ -f "$Exe" ] || { echo "not built: $Exe" >&2; exit 1; }
# Pre-launch manifest verification for release r1xo_dedrun(.exe)
case "$(basename "$Exe")" in
    r1xo_dedrun|r1xo_dedrun.exe)
        ManifestPath=
        if [ -f "$ROOT/manifest.json" ]; then ManifestPath="$ROOT/manifest.json"
        elif [ -f "$(dirname "$Exe")/manifest.json" ]; then ManifestPath="$(dirname "$Exe")/manifest.json"; fi
        if [ -z "$ManifestPath" ]; then
            echo "missing r1xo-server manifest.json next to $Exe (re-download official r1xo-server release)" >&2
            exit 1
        fi
        if command -v python3 >/dev/null 2>&1 && [ -f "$ROOT/tools/gen_server_manifest.py" ]; then
            python3 "$ROOT/tools/gen_server_manifest.py" verify "$ManifestPath" --binary "$Exe" || exit 1
        fi
        ;;
esac
if [ -z "$Runner" ]; then
    case "$Exe" in *.exe|*.EXE) Runner=wine ;; *) Runner=native ;; esac
fi
if [ "$Runner" = wine ] && ! command -v "$WineBin" >/dev/null 2>&1; then
    echo "$Exe needs Wine: '$WineBin' is not in PATH (install wine, or set R1_WINE)" >&2
    exit 1
fi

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

# Base pack & archive keys preflight
BasePack="$DATA/base/main/r1xo_svr_scripts.iwd"
if [ ! -f "$BasePack" ]; then
    echo "missing server script pack: $BasePack (use the release package)" >&2
    exit 1
fi
KeyExe="$GameDir/codoMP_client_shipRetail.exe"
if [ ! -f "$DATA/base/c1_keys.bin" ] && [ ! -f "$KeyExe" ]; then
    echo "missing archive keys: neither $DATA/base/c1_keys.bin nor $KeyExe" >&2
    exit 1
fi

if [ "$private" = 1 ]; then name="private-$Port"
elif [ "$Port" != "$defaultPort" ]; then name="$Mode-$Port"
else name=$Mode; fi
ServerHome="$DATA/home/$name"

# Ephemeral runtime home & config
mkdir -p "$ServerHome/main"
cfgTemplate="$ROOT/config/codomp319.mp.cfg.in"
[ -f "$cfgTemplate" ] || { echo "missing $cfgTemplate" >&2; exit 1; }
cfg="$ServerHome/main/codomp319.cfg"
cp -f "$cfgTemplate" "$cfg"
sed -i "s|^set g_gametype .*|set g_gametype $Gametype|" "$cfg"
if [ -n "$Motd" ]; then
    printf 'set sv_motd "%s"\n' "$(printf '%s' "$Motd" | sed 's/"/'"'"'/g')" >> "$cfg"
fi
if [ -n "$FastDl" ]; then
    case "$FastDl" in
        http://*|https://*) ;;
        *) echo "Invalid -FastDl URL (must start with http:// or https://): $FastDl" >&2; exit 2 ;;
    esac
    printf 'set sv_wwwDownload 1\nset sv_wwwBaseURL "%s"\n' "${FastDl%/}" >> "$cfg"
fi

# Build argument list
set -- \
    +set rcon_password "$Rcon" +set dedicated 1 \
    +set fs_basepath "$(wpath "$DATA/base")" +set fs_homepath "$(wpath "$ServerHome")" \
    +set net_enabled 1 +set net_ip "$BindIp" +set net_port "$Port" \
    +set logfile 1 +set developer 0 +set sv_fps 30 \
    +set codol_securityKeyPath "$(wpath "$SecurityKey")" \
    +set codol_admissionPath "$(wpath "$DATA/state/game_admissions.txt")" \
    +set codol_zoneType mp
case "$Map:$Gametype" in
    zm_*|za_*|*:zm|*:zarena) ;;
    *) set -- "$@" +set sv_maxclients 18 ;;
esac
[ -d "$DATA/overlays/r1dbg" ] && set -- "$@" +set codol_scriptOverlay "$(wpath "$DATA/overlays/r1dbg")"
[ -d "$DATA/models" ] && set -- "$@" +set codol_319ModelPath "$(wpath "$DATA/models")"
if [ "$private" = 1 ]; then
    [ "$Cheats" = 1 ] && hostname='r1xo private match' || hostname='r1xo hosted match'
    set -- +set sv_hostname "$hostname" "$@"
fi

levelMap=$Map
case "$Map" in coop_survival_*) levelMap=${Map#coop_survival_} ;; esac
case "$Map" in
    coop_survival_*) sessionMap=$Map ;;
    *) [ "$Gametype" = coop ] && sessionMap="coop_survival_$Map" || sessionMap=$Map ;;
esac

usermaps=${R1_USERMAPS:-$GameDir/usermaps}
case "$usermaps" in /*) ;; *) usermaps="$ROOT/$usermaps" ;; esac

set -- "$@" \
    +set codol_sessionMap "$sessionMap" \
    +exec codomp319.cfg \
    +set codol_319IipsPath "$(wpath "$GameDir")" \
    +set codol_319ZonePath "$(wpath "$GameDir/client_shipRetail/chinese")" \
    +set codol_usermapsPath "$(wpath "$usermaps")"

if [ "$private" = 1 ]; then
    trace=${R1_PRIVATE_TRACE:-0}
    case "$Exe" in *_debug*) [ -n "${R1_PRIVATE_TRACE:-}" ] || trace=1 ;; esac
    set -- "$@" +set codol_319TracePmWeapon "$trace" +set codol_quitAfterMatch 1
fi
set -- "$@" +set g_gametype "$Gametype"
[ -n "$Master" ] && [ "$Master" != - ] && set -- "$@" +set sv_master1 "$Master"
[ -n "$JoinPassword" ] && [ "$JoinPassword" != - ] && set -- "$@" +set r1_joinPassword "$JoinPassword"
if [ -n "$Mod" ]; then
    case "$Mod" in *[!A-Za-z0-9_.-]*|*..*) echo "Invalid -Mod name: $Mod" >&2; exit 2 ;; esac
    modDir=
    for candidate in "$ROOT/mods/$Mod" "$DATA/overlays/$Mod" "$ROOT/../client/mods/$Mod" "$ROOT/../mods/$Mod"; do
        if [ -d "$candidate" ]; then modDir=$candidate; break; fi
    done
    [ -n "$modDir" ] && set -- "$@" +set codol_scriptOverlay "$(wpath "$modDir")" +set codol_modPath "$(wpath "$modDir")"
    set -- "$@" +set r1_clientMod "$Mod"
fi
case "$Gametype" in
    coop|survival) set -- "$@" +set fs_game coop ;;
    dmz) set -- "$@" +set fs_game dmz ;;
esac
[ "$Cheats" = 1 ] && set -- "$@" +devmap "$levelMap" || set -- "$@" +map "$levelMap"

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

if command -v ss >/dev/null 2>&1 && ss -lun 2>/dev/null | awk '{print $5}' | grep -q ":$Port\$"; then
    echo "UDP port $Port is already in use (another server?). Pick another with -Port." >&2
    exit 1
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
