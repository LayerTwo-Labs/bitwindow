#!/usr/bin/env bash
# Build the wallet core into ../webui/src/gen/wallet-core.
set -euo pipefail
cd "$(dirname "$0")"

# secp256k1-sys needs a clang with the wasm32 target; Apple clang has none.
if [ "$(uname)" = Darwin ] && [ -z "${CC_wasm32_unknown_unknown:-}" ]; then
    llvm="$(brew --prefix llvm)/bin"
    export CC_wasm32_unknown_unknown="$llvm/clang" AR_wasm32_unknown_unknown="$llvm/llvm-ar"
fi

wasm-pack build --release --target web --no-pack \
    --out-dir ../webui/src/gen/wallet-core --out-name wallet_core -- --locked
