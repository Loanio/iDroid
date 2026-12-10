#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later

# Stages the current JimVulkan PanVK driver and builds its app-local Android loader hooks.
# Run from Linux or WSL with curl, unzip, CMake, Ninja and Android NDK 29 installed.
set -eu
REPO=$(cd "$(dirname "$0")/.." && pwd)
SDK=${ANDROID_HOME:-$HOME/dev/env/android-sdk}
NDK=${ANDROID_NDK:-$SDK/ndk/29.0.14206865}
SRC=$REPO/work/src
TOOLS=$SRC/libadrenotools
OUT=$REPO/build/gpu
PANVK_PACKAGE=$OUT/mali-panvk-27.0.0-devel-r10.zip
PANVK_URL=https://github.com/JimVulkan/mali-panvk/releases/download/v1.6.0/mali-panvk-27.0.0-devel-r10.zip
PANVK_SHA256=7e97db4d79d81ec9461d1e0676b62a865561cb56e21c151693aa25ffbe749f1c

mkdir -p "$SRC" "$OUT/panvk" "$OUT/adrenotools"
curl -fL --retry 3 "$PANVK_URL" -o "$PANVK_PACKAGE"
printf '%s  %s\n' "$PANVK_SHA256" "$PANVK_PACKAGE" | shasum -a 256 -c -
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
unzip -oq "$PANVK_PACKAGE" -d "$stage"
cp "$stage/libvulkan_panfrost.so" "$OUT/panvk/"
cp "$stage/meta.json" "$OUT/panvk/"
cp "$stage/NOTICE.txt" "$OUT/panvk/"
if [ ! -d "$TOOLS/.git" ]; then
  git clone --depth 1 --recurse-submodules https://github.com/bylaws/libadrenotools.git "$TOOLS"
fi
git -C "$TOOLS" fetch --depth 1 origin 8fae8ce254dfc1344527e05301e43f37dea2df80
tools_rev=$(git -C "$TOOLS" rev-parse FETCH_HEAD)
if [ "$(git -C "$TOOLS" rev-parse HEAD)" != "$tools_rev" ]; then
  [ -z "$(git -C "$TOOLS" status --porcelain)" ] || { echo "build-panvk.sh: adrenotools source has local edits" >&2; exit 1; }
  git -C "$TOOLS" checkout --detach "$tools_rev"
fi
git -C "$TOOLS" submodule update --init --recursive

{
  cat "$TOOLS/LICENSE"
  printf '\n'
  cat "$TOOLS/lib/linkernsbypass/LICENSE"
} > "$OUT/panvk/ADRENOTOOLS-LICENSE.txt"

cmake -S "$TOOLS" -B "$OUT/adrenotools-build" -G Ninja -DCMAKE_TOOLCHAIN_FILE="$NDK/build/cmake/android.toolchain.cmake" -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-26 -DBUILD_SHARED_LIBS=ON -DCMAKE_BUILD_TYPE=Release
cmake --build "$OUT/adrenotools-build" --parallel
for lib in libadrenotools.so libmain_hook.so libfile_redirect_hook.so libgsl_alloc_hook.so libhook_impl.so; do
  built=$(find "$OUT/adrenotools-build" -type f -name "$lib" -print -quit)
  [ -n "$built" ] || { echo "build-panvk.sh: $lib missing" >&2; exit 1; }
  cp "$built" "$OUT/adrenotools/"
done
echo "PanVK ready in build/gpu; scripts/build-apk.sh will include it in the APK."
