#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

# Override ABIS to build multiple ABIs, e.g.: ABIS="arm64-v8a armeabi-v7a x86_64"
ABIS="${ABIS:-arm64-v8a}"
API_LEVEL="${ANDROID_API_LEVEL:-24}"

# Locate Android NDK
NDK_DIR="${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-}}"
if [[ -z "$NDK_DIR" ]]; then
  SDK_DIR="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
  if [[ -n "$SDK_DIR" && -d "$SDK_DIR/ndk" ]]; then
    NDK_DIR="$(find "$SDK_DIR/ndk" -mindepth 1 -maxdepth 1 -type d | sort -V | tail -n 1)"
  fi
fi

if [[ -z "$NDK_DIR" || ! -d "$NDK_DIR" ]]; then
  echo "Error: Android NDK not found. Set ANDROID_NDK_HOME or install an NDK under \$ANDROID_HOME/ndk." >&2
  exit 1
fi

HOST_TAG="$(uname -s | tr '[:upper:]' '[:lower:]')-x86_64"
TOOLCHAIN="$NDK_DIR/toolchains/llvm/prebuilt/$HOST_TAG/bin"
if [[ ! -d "$TOOLCHAIN" ]]; then
  echo "Error: NDK LLVM toolchain not found at $TOOLCHAIN" >&2
  exit 1
fi

echo "Using Android NDK: $NDK_DIR"
rm -rf "$ROOT_DIR/flutter_app/android/app/src/main/jniLibs"
FLUTTER_PLATFORMS=()

for abi in $ABIS; do
  case "$abi" in
    arm64-v8a)
      RUST_TARGET="aarch64-linux-android"
      CLANG_PREFIX="aarch64-linux-android${API_LEVEL}"
      ENV_SUFFIX="aarch64_linux_android"
      CARGO_LINKER_VAR="CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER"
      FLUTTER_PLATFORMS+=("android-arm64")
      ;;
    armeabi-v7a)
      RUST_TARGET="armv7-linux-androideabi"
      CLANG_PREFIX="armv7a-linux-androideabi${API_LEVEL}"
      ENV_SUFFIX="armv7_linux_androideabi"
      CARGO_LINKER_VAR="CARGO_TARGET_ARMV7_LINUX_ANDROIDEABI_LINKER"
      FLUTTER_PLATFORMS+=("android-arm")
      ;;
    x86_64)
      RUST_TARGET="x86_64-linux-android"
      CLANG_PREFIX="x86_64-linux-android${API_LEVEL}"
      ENV_SUFFIX="x86_64_linux_android"
      CARGO_LINKER_VAR="CARGO_TARGET_X86_64_LINUX_ANDROID_LINKER"
      FLUTTER_PLATFORMS+=("android-x64")
      ;;
    *)
      echo "Unsupported ABI: $abi" >&2
      exit 1
      ;;
  esac

  echo "==> Building openscq30-flutter-ffi for $abi ($RUST_TARGET)"
  rustup target add "$RUST_TARGET" >/dev/null

  export "CC_${ENV_SUFFIX}=$TOOLCHAIN/${CLANG_PREFIX}-clang"
  export "AR_${ENV_SUFFIX}=$TOOLCHAIN/llvm-ar"
  export "${CARGO_LINKER_VAR}=$TOOLCHAIN/${CLANG_PREFIX}-clang"

  cargo build --release -p openscq30-flutter-ffi --target "$RUST_TARGET"

  DEST_DIR="$ROOT_DIR/flutter_app/android/app/src/main/jniLibs/$abi"
  mkdir -p "$DEST_DIR"
  cp "$ROOT_DIR/target/$RUST_TARGET/release/libopenscq30_flutter_ffi.so" "$DEST_DIR/"
done

TARGET_PLATFORMS="$(IFS=,; echo "${FLUTTER_PLATFORMS[*]}")"
echo "==> Building Flutter release APK ($TARGET_PLATFORMS)"
(
  cd "$ROOT_DIR/flutter_app"
  flutter pub get
  flutter build apk --release --target-platform "$TARGET_PLATFORMS"
)

APK_PATH="$ROOT_DIR/flutter_app/build/app/outputs/flutter-apk/app-release.apk"
echo "==> Built APK: $APK_PATH"
ls -lh "$APK_PATH"
