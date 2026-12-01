#!/bin/bash
# Copyright (C) 2026 The Labaz Authors
# SPDX-License-Identifier: Apache-2.0
#
# Downloads this architecture's archive of test programs from where ./pins
# says, checks it against the checksum pinned there and unpacks it into
# <tests dir>, for run.py --tests.
#
#   fetch.sh <tests dir>

set -euo pipefail

if [ $# -ne 1 ]; then
    echo "Usage: $0 <tests dir>" >&2
    exit 1
fi
here=$(cd "$(dirname "$0")" && pwd)
. "$here/pins"
name=google-cloud-cpp-tests-$(uname -m).tar.zst
checksum=ARCHIVE_SHA256_$(uname -m)
checksum=${!checksum:-}
if [ -z "$checksum" ]; then
    echo "$here/pins has no checksum of $name; build it with build.sh" >&2
    exit 1
fi

mkdir -p "$1"
archive=$(mktemp)
trap 'rm -f "$archive"' EXIT
curl -fsSL "$ARCHIVE_URL/$name" -o "$archive"
if ! echo "$checksum  $archive" | sha256sum --check --quiet; then
    echo "$ARCHIVE_URL/$name is not the archive $here/pins names" >&2
    exit 1
fi
zstd -dc "$archive" > "$archive.tar"
trap 'rm -f "$archive" "$archive.tar"' EXIT
tar -xf "$archive.tar" -C "$1"
