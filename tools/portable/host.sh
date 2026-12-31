#!/bin/sh
# r1xo-server launcher for POSIX hosts: mirrors host.cmd and hands off to server/start-server.sh.
# The server binary is the Windows r1xo_dedrun.exe run through Wine unless a native bin/r1xo_dedrun exists.
#   ./host.sh -GameDir /games/CODOL_3.19.26.22   first run, saved in server/data/local.json
#   ./host.sh                                    multiplayer, war on mp_nuked, UDP 28962
#   ./host.sh -Map mp_raid -Gametype dm
#   ./host.sh -BindIp 0.0.0.0 -Rcon 'change-me'  public hosting
set -u
DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
exec "$DIR/server/start-server.sh" "$@"
