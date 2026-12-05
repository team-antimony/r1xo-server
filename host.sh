#!/bin/sh
# POSIX counterpart of host.cmd / host.sh: run the server from this folder.
#   ./host.sh -GameDir /games/CODOL_3.19.26.22   first time (saved in server/data/local.json)
#   ./host.sh                                    mp, war on mp_nuked, UDP 28962
cd "$(dirname "$0")" || exit 1
exec ./start-server.sh "$@"
