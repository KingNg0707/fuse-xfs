#!/bin/bash
# make-test-image.sh - Create a small V4 XFS image for local, non-destructive testing.
#
# The bundled mkfs.xfs in this repository is xfsprogs 3.1.4, which predates CRC
# superblocks, so whatever it builds is a V4 filesystem by construction. On
# macOS an image file must be passed with -d file,name=...,size=... ; on Linux
# use 'mkfs.xfs -m crc=0 <img>' instead.
#
#   ./scripts/make-test-image.sh [path] [size in MiB]     # default tmp/test-v4.img 64
set -eu

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IMG="${1:-$REPO/tmp/test-v4.img}"
SIZE_MIB="${2:-64}"
MKFS="$REPO/build/bin/mkfs.xfs"

[ -x "$MKFS" ] || { echo "build first: cd src && make   (looked for $MKFS)" >&2; exit 1; }

mkdir -p "$(dirname "$IMG")"
if [ -e "$IMG" ]; then
  read -r -p "$IMG already exists - overwrite? [y/N] " a
  [ "${a:-N}" = y ] || exit 0
fi

echo "== zeroing $IMG ($SIZE_MIB MiB) =="
dd if=/dev/zero of="$IMG" bs=1m count="$SIZE_MIB" status=none

echo "== mkfs.xfs (V4, internal log) =="
"$MKFS" -f -d file,name="$IMG",size=${SIZE_MIB}m

echo
echo "probe:  $REPO/build/bin/fuse-xfs -p $IMG"
echo "mount:  sudo $REPO/build/bin/fuse-xfs -rw $IMG -- -o fsname=testv4 <mountpoint>"
