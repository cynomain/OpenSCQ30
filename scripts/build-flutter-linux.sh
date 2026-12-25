#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

UNAME_ARCH="$(uname -m)"
case "$UNAME_ARCH" in
  x86_64)  FLUTTER_ARCH="x64" ;;
  aarch64) FLUTTER_ARCH="arm64" ;;
  *)
    echo "Unsupported Linux architecture: $UNAME_ARCH" >&2
    exit 1
    ;;
esac

echo "==> Building openscq30-flutter-ffi (release)"
cargo build --release -p openscq30-flutter-ffi

echo "==> Building Flutter Linux release bundle ($FLUTTER_ARCH)"
(
  cd "$ROOT_DIR/flutter_app"
  flutter pub get
  flutter build linux --release
)

BUNDLE_DIR="$ROOT_DIR/flutter_app/build/linux/$FLUTTER_ARCH/release/bundle"
mkdir -p "$BUNDLE_DIR/lib"
cp "$ROOT_DIR/target/release/libopenscq30_flutter_ffi.so" "$BUNDLE_DIR/lib/"

OUT_TAR="$ROOT_DIR/flutter_app/build/linux/openscq30-flutter-linux-${FLUTTER_ARCH}.tar.gz"
tar -C "$BUNDLE_DIR" -czf "$OUT_TAR" .

echo "==> Built Linux bundle: $BUNDLE_DIR"
echo "==> Packaged archive:   $OUT_TAR"
ls -lh "$OUT_TAR"
