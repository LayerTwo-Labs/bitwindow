#!/usr/bin/env bash
# Build the Thunder signer into src/gen/thunder-wasm.
set -euo pipefail
cd "$(dirname "$0")"

# secp256k1-sys needs a clang with the wasm32 target; Apple clang has none.
if [ "$(uname)" = Darwin ] && [ -z "${CC_wasm32_unknown_unknown:-}" ]; then
    llvm="$(brew --prefix llvm)/bin"
    export CC_wasm32_unknown_unknown="$llvm/clang" AR_wasm32_unknown_unknown="$llvm/llvm-ar"
fi

cargo build --release --locked --target wasm32-unknown-unknown
wasm-bindgen --target web --out-dir ../src/gen/thunder-wasm \
    target/wasm32-unknown-unknown/release/thunder_wasm.wasm
