#!/bin/sh
# Copyright (C) 2026 The Labaz Authors
# SPDX-License-Identifier: Apache-2.0
#
# Builds aws-sdk-cpp's S3 integration tests for run.py:
#
#   build.sh <directory>
#
# fetches the SDK into <directory>/src, builds in <directory>/build and
# leaves the test program in <directory>/bin. It needs git, cmake, ninja, a
# C++ compiler and the development files of libcurl, OpenSSL and zlib.

set -eu

# The SDK release the tests are of. exclusions.txt and the patch go with it.
tag=1.11.942
program=aws-cpp-sdk-s3-integration-tests

here=$(dirname "$(readlink -f "$0")")
dir=$1
mkdir -p "$dir"

# Of the SDK's hundreds of clients only S3's is checked out: 0.6 GB, not 2.
git clone --quiet --depth 1 --branch "$tag" --filter=blob:none --sparse \
    https://github.com/aws/aws-sdk-cpp.git "$dir/src"
git -C "$dir/src" sparse-checkout set cmake toolchains src crt generated/src/aws-cpp-sdk-s3 tests
git -C "$dir/src" submodule update --quiet --init --recursive --depth 1
git -C "$dir/src" apply "$here/skip-bucket-tagging.patch"

cmake -S "$dir/src" -B "$dir/build" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DBUILD_ONLY=s3 \
    -DBUILD_SHARED_LIBS=OFF \
    -DENABLE_TESTING=ON \
    -DAUTORUN_UNIT_TESTS=OFF \
    -DAWS_SDK_WARNINGS_ARE_ERRORS=OFF
ninja -C "$dir/build" "$program"

mkdir -p "$dir/bin"
cp "$dir/build/tests/$program/$program" "$dir/bin/"
