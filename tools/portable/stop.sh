#!/bin/sh
# Stops the dedicated server started from this folder. Nothing else is touched.
set -u
DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
found=0
for pid in $(pgrep -f "$DIR/server/bin/r1xo_dedrun|$DIR/server/r1xo_dedrun" 2>/dev/null); do
    [ "$pid" = "$$" ] && continue
    if kill "$pid" 2>/dev/null; then
        echo "stopped $pid"
        found=1
    fi
done
[ "$found" = 0 ] && echo "nothing from this folder is running"
exit 0
