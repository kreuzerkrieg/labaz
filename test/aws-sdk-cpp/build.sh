#!/bin/bash
# Copyright (C) 2026 The Labaz Authors
# SPDX-License-Identifier: Apache-2.0
#
# Builds aws-sdk-cpp's S3 integration test program, of the SDK release in
# ./pins, and packs it into
# <output dir>/aws-sdk-cpp-tests-<architecture>.tar.zst.
# Run it as root in the image container/Containerfile builds Labaz in: the
# program links that image's libraries.
#
#   build.sh <work dir> <output dir>

set -euo pipefail

if [ $# -ne 2 ]; then
    echo "Usage: $0 <work dir> <output dir>" >&2
    exit 1
fi
here=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$1" "$2"
work=$(cd "$1" && pwd)
out=$(cd "$2" && pwd)
. "$here/pins"
program=aws-cpp-sdk-s3-integration-tests

dnf install -y libcurl-devel

# Of the SDK's hundreds of clients only S3's is checked out: 0.6 GB, not 2.
git clone --quiet --depth 1 --branch "$AWS_SDK_CPP_VERSION" --filter=blob:none --sparse \
    https://github.com/aws/aws-sdk-cpp.git "$work/src"
git -C "$work/src" sparse-checkout set cmake toolchains src crt generated/src/aws-cpp-sdk-s3 tests
git -C "$work/src" submodule update --quiet --init --recursive --depth 1
git -C "$work/src" apply "$here/skip-bucket-tagging.patch"

# GCC 16 warns about the SDK's S3 client on aarch64, and the SDK builds with
# -Werror unless told not to.
cmake -S "$work/src" -B "$work/build" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DBUILD_ONLY=s3 \
    -DBUILD_SHARED_LIBS=OFF \
    -DENABLE_TESTING=ON \
    -DAUTORUN_UNIT_TESTS=OFF \
    -DAWS_SDK_WARNINGS_ARE_ERRORS=OFF
ninja -C "$work/build" "$program"

rm -rf "$work/tests"
mkdir "$work/tests"
strip -o "$work/tests/$program" "$work/build/tests/$program/$program"
git -C "$work/src" rev-parse HEAD > "$work/tests/AWS_SDK_CPP_COMMIT"

archive=$out/aws-sdk-cpp-tests-$(uname -m).tar.zst
tar -C "$work/tests" --sort=name --owner=0 --group=0 --numeric-owner --mtime=@0 -cf - . | zstd -19 -T0 -q -f -o "$archive"
sha256sum "$archive"
