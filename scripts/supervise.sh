#!/bin/bash
# supervise.sh - foreground loop that keeps an XFS volume mounted.
#
# launchd wants a long-running foreground job; it also reaps children that
# exit too early, so the fuse-xfs daemon must be started from inside this same
# job (mount-xfs-nas.sh disowns it) rather than detached into the background.
#
#   /bin/bash /usr/local/etc/fuse-xfs-nas/supervise.sh
set -u

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INTERVAL="${XFS_SUPERVISOR_INTERVAL:-20}"

while :; do
  /bin/bash "$SELF_DIR/mount-xfs-nas.sh"
  sleep "$INTERVAL"
done
