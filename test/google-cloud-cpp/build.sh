#!/bin/bash
# Copyright (C) 2026 The Labaz Authors
# SPDX-License-Identifier: Apache-2.0
#
# Builds google-cloud-cpp's storage integration test programs, of the commit
# in ./pins, and packs them into
# <output dir>/google-cloud-cpp-tests-<architecture>.tar.zst.
# Run it as root in the image container/Containerfile builds Labaz in: the
# programs link that image's libraries.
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

# gRPC is not built or linked, but google-cloud-cpp's CMake files look for it
# whatever is enabled.
dnf install -y abseil-cpp-devel google-crc32c-devel json-devel gtest-devel gmock-devel \
    libcurl-devel openssl-devel google-benchmark-devel grpc-devel grpc-plugins zstd

mkdir -p "$work/opentelemetry-cpp" "$work/google-cloud-cpp"
curl -fsSL "https://github.com/open-telemetry/opentelemetry-cpp/archive/v$OPENTELEMETRY_CPP_VERSION.tar.gz" \
    -o "$work/opentelemetry-cpp.tar.gz"
tar -xzf "$work/opentelemetry-cpp.tar.gz" -C "$work/opentelemetry-cpp" --strip-components=1
cmake -S "$work/opentelemetry-cpp" -B "$work/opentelemetry-cpp-build" -GNinja \
    -DCMAKE_CXX_COMPILER=clang++ -DCMAKE_CXX_STANDARD=17 -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_POSITION_INDEPENDENT_CODE=ON -DBUILD_SHARED_LIBS=OFF -DBUILD_TESTING=OFF \
    -DWITH_EXAMPLES=OFF -DWITH_STL=CXX17 -DOPENTELEMETRY_INSTALL=ON -DOPENTELEMETRY_ABI_VERSION_NO=2 \
    -DCMAKE_INSTALL_PREFIX="$work/opentelemetry-cpp-install"
cmake --build "$work/opentelemetry-cpp-build" --target install

curl -fsSL "https://github.com/googleapis/google-cloud-cpp/archive/$GOOGLE_CLOUD_CPP_COMMIT.tar.gz" \
    -o "$work/google-cloud-cpp.tar.gz"
tar -xzf "$work/google-cloud-cpp.tar.gz" -C "$work/google-cloud-cpp" --strip-components=1
build=$work/google-cloud-cpp-build
cmake -S "$work/google-cloud-cpp" -B "$build" -GNinja \
    -DCMAKE_CXX_COMPILER=clang++ -DCMAKE_CXX_STANDARD=17 -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_PREFIX_PATH="$work/opentelemetry-cpp-install" \
    -DGOOGLE_CLOUD_CPP_ENABLE=storage -DBUILD_TESTING=ON \
    -DGOOGLE_CLOUD_CPP_ENABLE_EXAMPLES=OFF -DGOOGLE_CLOUD_CPP_ENABLE_WERROR=OFF

# The test programs, and nothing else of the tree: one per source file of
# google/cloud/storage/tests that the build knows.
targets=()
for src in "$work"/google-cloud-cpp/google/cloud/storage/tests/*.cc; do
    name=$(basename "$src" .cc)
    if ninja -C "$build" -t query "storage_$name" > /dev/null 2>&1; then
        targets+=("storage_$name")
    fi
done
if [ ${#targets[@]} -lt 50 ]; then
    echo "Only ${#targets[@]} test programs found; has the tests' directory moved?" >&2
    exit 1
fi
ninja -C "$build" "${targets[@]}"

rm -rf "$work/tests"
mkdir "$work/tests"
for target in "${targets[@]}"; do
    program=$build/google/cloud/storage/tests/${target#storage_}
    # storage_include_test is the one whose file keeps the prefix.
    [ -x "$program" ] || program=$build/google/cloud/storage/tests/$target
    strip -o "$work/tests/$(basename "$program")" "$program"
done
echo "$GOOGLE_CLOUD_CPP_COMMIT" > "$work/tests/GOOGLE_CLOUD_CPP_COMMIT"

archive=$out/google-cloud-cpp-tests-$(uname -m).tar.zst
tar -C "$work/tests" --sort=name --owner=0 --group=0 --numeric-owner --mtime=@0 -cf - . | zstd -19 -T0 -q -f -o "$archive"
echo "${#targets[@]} test programs in $archive"
sha256sum "$archive"
