#!/bin/zsh
set -euo pipefail

APP_MACOS_DIR="${TARGET_BUILD_DIR:?}/${CONTENTS_FOLDER_PATH:?}/MacOS"
RUNTIME_ROOT="$APP_MACOS_DIR/LlamaRuntime"
BIN_DIR="$RUNTIME_ROOT/bin"
LIB_DIR="$RUNTIME_ROOT/lib"

if ! command -v brew >/dev/null 2>&1; then
  echo "warning: Homebrew not found; skipping bundled llama.cpp runtime"
  exit 0
fi

LLAMA_PREFIX="$(brew --prefix llama.cpp 2>/dev/null || true)"
GGML_PREFIX="$(brew --prefix ggml 2>/dev/null || true)"
OPENSSL_PREFIX="$(brew --prefix openssl@3 2>/dev/null || true)"

if [[ -z "$LLAMA_PREFIX" || -z "$GGML_PREFIX" || -z "$OPENSSL_PREFIX" ]]; then
  echo "warning: llama.cpp, ggml, or openssl@3 is missing; skipping bundled llama.cpp runtime"
  exit 0
fi

LLAMA_REAL_PREFIX="${LLAMA_PREFIX:A}"
GGML_REAL_PREFIX="${GGML_PREFIX:A}"
OPENSSL_REAL_PREFIX="${OPENSSL_PREFIX:A}"

mkdir -p "$BIN_DIR" "$LIB_DIR"

copy_binary() {
  local name="$1"
  local source="$LLAMA_PREFIX/bin/$name"
  if [[ -x "$source" ]]; then
    cp -fL "$source" "$BIN_DIR/$name"
    chmod 755 "$BIN_DIR/$name"
  else
    echo "warning: missing llama.cpp binary: $source"
  fi
}

copy_library() {
  local source="$1"
  local name="$2"
  if [[ -f "$source" ]]; then
    cp -fL "$source" "$LIB_DIR/$name"
    chmod 644 "$LIB_DIR/$name"
  else
    echo "warning: missing llama.cpp library: $source"
  fi
}

copy_binary "llama-cli"
copy_binary "llama-embedding"
copy_binary "llama-server"

copy_library "$LLAMA_PREFIX/lib/libllama-common.0.dylib" "libllama-common.0.dylib"
copy_library "$LLAMA_PREFIX/lib/libllama.0.dylib" "libllama.0.dylib"
copy_library "$LLAMA_PREFIX/lib/libmtmd.0.dylib" "libmtmd.0.dylib"
copy_library "$GGML_PREFIX/lib/libggml.0.dylib" "libggml.0.dylib"
copy_library "$GGML_PREFIX/lib/libggml-base.0.dylib" "libggml-base.0.dylib"
copy_library "$OPENSSL_PREFIX/lib/libssl.3.dylib" "libssl.3.dylib"
copy_library "$OPENSSL_PREFIX/lib/libcrypto.3.dylib" "libcrypto.3.dylib"

rewrite_loads() {
  local target="$1"
  [[ -f "$target" ]] || return 0
  chmod u+w "$target" || true

  install_name_tool -change "$LLAMA_PREFIX/lib/libllama-common.0.dylib" "@rpath/libllama-common.0.dylib" "$target" 2>/dev/null || true
  install_name_tool -change "$LLAMA_PREFIX/lib/libllama.0.dylib" "@rpath/libllama.0.dylib" "$target" 2>/dev/null || true
  install_name_tool -change "$LLAMA_PREFIX/lib/libmtmd.0.dylib" "@rpath/libmtmd.0.dylib" "$target" 2>/dev/null || true
  install_name_tool -change "$GGML_PREFIX/lib/libggml.0.dylib" "@rpath/libggml.0.dylib" "$target" 2>/dev/null || true
  install_name_tool -change "$GGML_PREFIX/lib/libggml-base.0.dylib" "@rpath/libggml-base.0.dylib" "$target" 2>/dev/null || true
  install_name_tool -change "$OPENSSL_PREFIX/lib/libssl.3.dylib" "@rpath/libssl.3.dylib" "$target" 2>/dev/null || true
  install_name_tool -change "$OPENSSL_PREFIX/lib/libcrypto.3.dylib" "@rpath/libcrypto.3.dylib" "$target" 2>/dev/null || true
  install_name_tool -change "$LLAMA_REAL_PREFIX/lib/libllama-common.0.dylib" "@rpath/libllama-common.0.dylib" "$target" 2>/dev/null || true
  install_name_tool -change "$LLAMA_REAL_PREFIX/lib/libllama.0.dylib" "@rpath/libllama.0.dylib" "$target" 2>/dev/null || true
  install_name_tool -change "$LLAMA_REAL_PREFIX/lib/libmtmd.0.dylib" "@rpath/libmtmd.0.dylib" "$target" 2>/dev/null || true
  install_name_tool -change "$GGML_REAL_PREFIX/lib/libggml.0.dylib" "@rpath/libggml.0.dylib" "$target" 2>/dev/null || true
  install_name_tool -change "$GGML_REAL_PREFIX/lib/libggml-base.0.dylib" "@rpath/libggml-base.0.dylib" "$target" 2>/dev/null || true
  install_name_tool -change "$OPENSSL_REAL_PREFIX/lib/libssl.3.dylib" "@rpath/libssl.3.dylib" "$target" 2>/dev/null || true
  install_name_tool -change "$OPENSSL_REAL_PREFIX/lib/libcrypto.3.dylib" "@rpath/libcrypto.3.dylib" "$target" 2>/dev/null || true
}

for binary in "$BIN_DIR"/llama-*; do
  [[ -f "$binary" ]] || continue
  rewrite_loads "$binary"
done

for library in "$LIB_DIR"/*.dylib; do
  [[ -f "$library" ]] || continue
  install_name_tool -id "@rpath/$(basename "$library")" "$library" 2>/dev/null || true
  rewrite_loads "$library"
done

codesign --force --sign - --timestamp=none "$BIN_DIR"/llama-* "$LIB_DIR"/*.dylib >/dev/null 2>&1 || true

echo "Bundled llama.cpp runtime at $RUNTIME_ROOT"
