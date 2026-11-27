#!/usr/bin/env bash
set -euo pipefail

if [[ $# != 1 ]]; then
    echo "Usage: $0 BUILD_DIRECTORY" >&2
    exit 2
fi

: "${QNX_HOST:?Initialize the QNX SDP environment first}"
: "${QNX_TARGET:?Initialize the QNX SDP environment first}"
qt_target_path=${QT_TARGET_PATH:-${SDK_Qt_DIR:+$SDK_Qt_DIR/nto_aarch64}}
: "${qt_target_path:?Set QT_TARGET_PATH to the QNX Qt 6 installation}"
qt_host_path=${QT_HOST_PATH:-$qt_target_path/gcc_64}

script_dir=$(cd "$(dirname "$0")" && pwd)
repo_dir=$(cd "$script_dir/.." && pwd)
revision=$(git -C "$repo_dir" rev-parse HEAD)
mkdir -p "$1"
work_dir=$(cd "$1" && pwd)
source_dir="$work_dir/source"
sdk_dir="$work_dir/sdk"

if [[ -d "$source_dir" ]]; then
    if [[ ! -f "$source_dir/.libpag-qnx-revision" ]] ||
        [[ $(<"$source_dir/.libpag-qnx-revision") != "$revision" ]]; then
        echo "Source cache belongs to a different revision. Use a separate build directory." >&2
        exit 2
    fi
else
    staging_dir=$(mktemp -d "$work_dir/source.XXXXXX")
    trap 'rm -rf -- "$staging_dir"' EXIT
    git -C "$repo_dir" archive "$revision" | tar -x -C "$staging_dir"

    fetch() {
        local repo=$1 revision=$2 dest=$3
        mkdir -p "$staging_dir/$dest"
        curl --fail --silent --show-error --location --retry 3 \
            "https://codeload.github.com/$repo/tar.gz/$revision" |
            tar -xz --strip-components=1 -C "$staging_dir/$dest"
    }

    fetch libpag/vendor_tools fdcd3c28c02c9d39aeef5aefede96645b8bc593b third_party/vendor_tools
    fetch libpag/tgfx a3349d9a5aa8d948fbee4a2360e02c10788b0918 third_party/tgfx
    fetch libpag/libavc 11425ab670b84afd2c204a5fbfcf92473cc76f5d third_party/libavc
    fetch lz4/lz4 cacca37747572717ceb1f156eb9840644205ca4f third_party/lz4

    tgfx_deps=third_party/tgfx/third_party
    fetch libpag/pathkit 42bc7c38776623baa102f726ea14ac2a237972e4 "$tgfx_deps/pathkit"
    fetch libpag/skcms 0a4e501a0e61d62dc38a0157e4355a58f5b01b81 "$tgfx_deps/skcms"
    fetch cameron314/concurrentqueue 6dd38b8a1dbaa7863aa907045f32308a56a6ff5d "$tgfx_deps/concurrentqueue"
    fetch google/highway a523516d35e22a4ba8e2e70a319062cb87352de6 "$tgfx_deps/highway"
    fetch freetype/freetype 0a0221a1347e2f1e07c395263540026e9a0aa7c7 "$tgfx_deps/freetype"
    fetch glennrp/libpng 3061454d980de7d53608f594194cfac722721d2a "$tgfx_deps/libpng"
    fetch webmproject/libwebp 233960a0ad8c640acd458a6966dea09e12c1325a "$tgfx_deps/libwebp"
    fetch libjpeg-turbo/libjpeg-turbo 0a9b9721782d3a60a5c16c8c9a7abf3d4b1ecd42 "$tgfx_deps/libjpeg-turbo"
    ln -s ../../vendor_tools "$staging_dir/$tgfx_deps/vendor_tools"
    patch -d "$staging_dir" --fuzz=0 -p1 < "$staging_dir/qnx/libpag-qnx.patch"
    printf '%s\n' "$revision" > "$staging_dir/.libpag-qnx-revision"
    mv "$staging_dir" "$source_dir"
    trap - EXIT
fi

cmake -S "$source_dir" -B "$work_dir/build" -G Ninja \
    -DCMAKE_TOOLCHAIN_FILE="$source_dir/qnx/nto_aarch64.cmake" \
    -DCMAKE_ASM_COMPILER="$QNX_HOST/usr/bin/ntoaarch64-gcc" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_C_VISIBILITY_PRESET=hidden \
    -DCMAKE_CXX_VISIBILITY_PRESET=hidden \
    -DCMAKE_VISIBILITY_INLINES_HIDDEN=ON \
    -DCMAKE_PREFIX_PATH="$qt_target_path" \
    -DQT_HOST_PATH="$qt_host_path" \
    -DTGFX_DIR="$source_dir/third_party/tgfx" \
    -DPAG_USE_QT=ON -DPAG_BUILD_TESTS=OFF -DPAG_BUILD_SHARED=OFF \
    -DPAG_USE_LIBAVC=ON -DPAG_USE_FREETYPE=ON \
    -DPAG_USE_PNG_DECODE=ON -DPAG_USE_PNG_ENCODE=OFF \
    -DPAG_USE_JPEG_DECODE=ON -DPAG_USE_JPEG_ENCODE=OFF \
    -DPAG_USE_WEBP_DECODE=ON -DPAG_USE_WEBP_ENCODE=OFF
cmake --build "$work_dir/build" --target pag --parallel "${CMAKE_BUILD_PARALLEL_LEVEL:-8}"

fork_tag=$(git -C "$repo_dir" describe --tags --exact-match "$revision" 2>/dev/null || echo "untagged")
staging_sdk=$(mktemp -d "$work_dir/sdk.XXXXXX")
trap 'rm -rf -- "$staging_sdk"' EXIT

mkdir -p "$staging_sdk/include" "$staging_sdk/lib" "$staging_sdk/licenses"
cp -R "$source_dir/include/pag" "$staging_sdk/include"
cp "$work_dir/build/libpag.a" "$staging_sdk/lib"
cat > "$staging_sdk/BUILD_INFO.txt" <<EOF
upstream: https://github.com/Tencent/libpag/tree/ef3fa3db8a532967ba3c21aa0a22005be51ccfe3
fork_repo: https://github.com/ruiqichen/libpag
fork_tag: $fork_tag
fork_commit: $revision
platform: nto_aarch64 (QNX 7.1, Qt 6.7)
build_type: Release
visibility: hidden
script: qnx/libpag-build.sh
EOF
deps="$source_dir/third_party"
tgfx_deps="$deps/tgfx/third_party"
cp "$source_dir/LICENSE.txt" "$staging_sdk/licenses/libpag.txt"
cp "$deps/tgfx/LICENSE.txt" "$staging_sdk/licenses/tgfx.txt"
cp "$deps/libavc/NOTICE" "$staging_sdk/licenses/libavc.txt"
cp "$deps/lz4/lib/LICENSE" "$staging_sdk/licenses/lz4.txt"
cp "$tgfx_deps/pathkit/LICENSE" "$staging_sdk/licenses/pathkit.txt"
cp "$tgfx_deps/skcms/LICENSE" "$staging_sdk/licenses/skcms.txt"
cp "$tgfx_deps/concurrentqueue/LICENSE.md" "$staging_sdk/licenses/concurrentqueue.txt"
cp "$tgfx_deps/highway/LICENSE" "$staging_sdk/licenses/highway.txt"
cp "$tgfx_deps/highway/LICENSE-BSD3" "$staging_sdk/licenses/highway-bsd3.txt"
cp "$tgfx_deps/freetype/docs/FTL.TXT" "$staging_sdk/licenses/freetype.txt"
cp "$tgfx_deps/libpng/LICENSE" "$staging_sdk/licenses/libpng.txt"
cp "$tgfx_deps/libwebp/COPYING" "$staging_sdk/licenses/libwebp.txt"
cp "$tgfx_deps/libwebp/PATENTS" "$staging_sdk/licenses/libwebp-patents.txt"
cp "$tgfx_deps/libjpeg-turbo/LICENSE.md" "$staging_sdk/licenses/libjpeg-turbo.txt"
cp "$tgfx_deps/libjpeg-turbo/README.ijg" "$staging_sdk/licenses/libjpeg-turbo-ijg.txt"

mkdir -p "$sdk_dir/include" "$sdk_dir/lib" "$sdk_dir/licenses"
rm -rf -- "$sdk_dir/include/pag" "$sdk_dir/licenses"
mv "$staging_sdk/include/pag" "$sdk_dir/include/pag"
mv "$staging_sdk/lib/libpag.a" "$sdk_dir/lib/libpag.a"
mv "$staging_sdk/licenses" "$sdk_dir/licenses"
mv "$staging_sdk/BUILD_INFO.txt" "$sdk_dir/BUILD_INFO.txt"
rm -rf -- "$staging_sdk"
trap - EXIT
printf 'libpag SDK: %s\n' "$sdk_dir"
