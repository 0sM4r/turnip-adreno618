#!/usr/bin/env bash
# Turnip (KGSL) para Adreno 618 - Android arm64. Rodar em Linux x86_64 (ou GitHub Actions).
set -euo pipefail
MESA_TAG="${MESA_TAG:-mesa-26.3.2}"
NDK_VER="${NDK_VER:-r28c}"
API="${API:-30}"                 # Android 11
ROOT="$(cd "$(dirname "$0")" && pwd)"
W="$ROOT/work"; OUT="$ROOT/out"
mkdir -p "$W" "$OUT"; cd "$W"

for c in git curl unzip zip meson ninja glslangValidator flex bison pkg-config; do
  command -v "$c" >/dev/null || { echo "Falta: $c"; exit 1; }
done

if [ -z "${NDK:-}" ]; then
  NDK="$W/android-ndk-$NDK_VER"
  if [ ! -d "$NDK" ]; then
    curl -fLO "https://dl.google.com/android/repository/android-ndk-$NDK_VER-linux.zip"
    unzip -q "android-ndk-$NDK_VER-linux.zip"
  fi
fi
BIN="$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin"

[ -d mesa ] || git clone --depth 1 -b "$MESA_TAG" https://gitlab.freedesktop.org/mesa/mesa.git

cat > cross.txt <<CROSS
[binaries]
c = '$BIN/aarch64-linux-android$API-clang'
cpp = ['$BIN/aarch64-linux-android$API-clang++', '-static-libstdc++']
ar = '$BIN/llvm-ar'
strip = '$BIN/llvm-strip'
c_ld = 'lld'
cpp_ld = 'lld'
pkg-config = '/bin/false'

[host_machine]
system = 'android'
cpu_family = 'aarch64'
cpu = 'armv8-a'
endian = 'little'
CROSS

rm -rf build
meson setup build mesa --cross-file cross.txt \
  -Dbuildtype=release -Dstrip=true -Db_lto=true -Db_ndebug=true \
  -Dplatforms=android -Dplatform-sdk-version="$API" \
  -Dandroid-stub=true -Dandroid-strict=false -Dandroid-libbacktrace=disabled \
  -Dvulkan-drivers=freedreno -Dgallium-drivers= -Dfreedreno-kmds=kgsl \
  -Degl=disabled -Dopengl=false -Dgles1=disabled -Dgles2=disabled -Dglx=disabled \
  -Dllvm=disabled -Dzstd=disabled -Dbuild-tests=false \
  -Dshader-cache-max-size=256M
ninja -C build -j"${JOBS:-$(nproc)}"

SO="$(find build/src/freedreno/vulkan -name 'libvulkan_freedreno.so' | head -n1)"
[ -n "$SO" ] || { echo "Driver não gerado"; exit 1; }
rm -rf pkg; mkdir pkg
cp "$SO" pkg/vulkan.freedreno.so
"$BIN/llvm-strip" --strip-unneeded pkg/vulkan.freedreno.so
cp "$ROOT/meta.json" pkg/meta.json
(cd pkg && zip -9 "$OUT/turnip-a618-${MESA_TAG#mesa-}.zip" vulkan.freedreno.so meta.json)
"$BIN/llvm-readelf" -h pkg/vulkan.freedreno.so | grep -E 'Class|Machine'
echo "Pronto: $OUT"
