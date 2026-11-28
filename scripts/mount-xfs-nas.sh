#!/bin/bash
# mount-xfs-nas.sh - Mount an XFS volume through fuse-xfs, pinned by GPT partition UUID.
#
# Why pin by UUID: /dev/diskN changes every time a USB/Thunderbolt disk is
# replugged, so hardcoding the device node breaks on the next reconnect.
#
# Configuration comes from environment variables (or a config file sourced
# below), so this file itself contains no machine-specific values:
#
#   XFS_PART_UUID   GPT PartUUID of the XFS partition (required unless XFS_DEV is set)
#   XFS_DEV         device node to use directly, e.g. /dev/disk4s2 (skips UUID lookup)
#   XFS_MOUNT_POINT where to mount                       (default /Volumes/XFS)
#   XFS_BIN         path to the fuse-xfs binary          (default /usr/local/bin/fuse-xfs)
#   XFS_MODE        ro | rw                              (default ro - start read-only!)
#   XFS_FAKE_UID    uid recorded for files this mount creates  (default current uid)
#   XFS_FAKE_GID    gid recorded for files this mount creates  (default current gid)
#   XFS_FSNAME      name shown by 'mount' / Finder       (default xfs-fuse)
#   XFS_LOG         log file                             (default /tmp/xfs_nas_mount.log)
#
# Find your partition UUID:
#   diskutil info -plist /dev/diskNs2 | grep -A1 -i partuuid
#
# Usage:
#   sudo XFS_PART_UUID=... XFS_MODE=ro ./mount-xfs-nas.sh     # verify read-only first
#   sudo XFS_PART_UUID=... XFS_MODE=rw ./mount-xfs-nas.sh
set -u

CONFIG_FILE="${XFS_CONFIG_FILE:-/usr/local/etc/fuse-xfs-nas/config.sh}"
[ -r "$CONFIG_FILE" ] && . "$CONFIG_FILE"

XFS_MOUNT_POINT="${XFS_MOUNT_POINT:-/Volumes/XFS}"
MP="$XFS_MOUNT_POINT"
XFS_BIN="${XFS_BIN:-/usr/local/bin/fuse-xfs}"
XFS_MODE="${XFS_MODE:-ro}"
XFS_FAKE_UID="${XFS_FAKE_UID:-$(id -u)}"
XFS_FAKE_GID="${XFS_FAKE_GID:-$(id -g)}"
XFS_FSNAME="${XFS_FSNAME:-xfs-fuse}"
XFS_LOG="${XFS_LOG:-/tmp/xfs_nas_mount.log}"

log() { echo "[$(date '+%F %T')] $*" >>"$XFS_LOG"; }

if [ "$(id -u)" != 0 ]; then
  echo "need root: sudo $0" >&2
  exit 1
fi
case "$XFS_MODE" in ro|rw) ;; *) echo "XFS_MODE must be ro or rw" >&2; exit 1 ;; esac

# --- is a fuse-xfs process already serving $MP, and on which device? ---
served_dev() {
  ps -eo args | grep '[f]use-xfs' | grep -- "$MP" | tr ' ' '\n' | grep -E '^/dev/disk' | head -1
}

mounted=0
mount | grep -q " on $MP " && mounted=1

# --- locate the partition (only needed when we actually have to act) ---
DEV="${XFS_DEV:-}"
if [ -z "$DEV" ] && [ -n "${XFS_PART_UUID:-}" ]; then
  for d in /dev/disk[0-9]*s[0-9]; do
    [ -b "$d" ] || continue
    if diskutil info -plist "$d" 2>/dev/null | grep -qi "$XFS_PART_UUID"; then DEV="$d"; break; fi
  done
fi

if [ "$mounted" = 1 ]; then
  # Health check deliberately avoids ls/stat: reading an allow_other macFUSE
  # mount from root can fail with EPERM even when the mount is perfectly fine,
  # which would make a supervisor tear it down and remount forever. A fuse-xfs
  # process serving $MP on exactly the device diskutil reports is sufficient.
  served="$(served_dev)"
  if [ -n "$DEV" ] && [ "$served" = "$DEV" ]; then
    exit 0
  fi
  log "stale mount at $MP (served=[$served] expected=[$DEV]) - remounting"
  pkill -f "fuse-xfs .* $MP" 2>/dev/null
  sleep 1
  diskutil unmount force "$MP" >>"$XFS_LOG" 2>&1 || umount -f "$MP" >>"$XFS_LOG" 2>&1
  sleep 1
fi

if [ -z "$DEV" ]; then
  [ -n "${XFS_PART_UUID:-}" ] || echo "set XFS_PART_UUID (or XFS_DEV) first" >&2
  exit 0                      # drive not connected right now
fi

# --- probe before mounting: never hand a half-read filesystem to the kernel ---
log "found XFS partition at $DEV, probing"
if ! env XFS_FAKE_UID="$XFS_FAKE_UID" XFS_FAKE_GID="$XFS_FAKE_GID" "$XFS_BIN" -p "$DEV" >>"$XFS_LOG" 2>&1; then
  log "probe failed - not mounting"
  exit 1
fi

mkdir -p "$MP"
opt="-ro"; [ "$XFS_MODE" = rw ] && opt="-rw"
log "mounting $DEV ($XFS_MODE) at $MP"
{ env XFS_FAKE_UID="$XFS_FAKE_UID" XFS_FAKE_GID="$XFS_FAKE_GID" \
    "$XFS_BIN" $opt "$DEV" -- -o allow_other,fsname="$XFS_FSNAME" "$MP" >>"$XFS_LOG" 2>&1 & } ; disown
sleep 3
if mount | grep -q " on $MP "; then
  log "mounted OK ($XFS_MODE)"
else
  log "mount FAILED"
  exit 1
fi
exit 0
