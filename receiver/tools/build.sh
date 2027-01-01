#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
if [ "${1-}" != "--copy-only" ]; then
  flutter --no-version-check build web --no-pub --release --no-tree-shake-icons --no-web-resources-cdn --no-wasm-dry-run --csp --pwa-strategy=none
fi
out=../src/main/resources/static/receiver
mkdir -p "$out/canvaskit"
cp build/web/main.dart.js build/web/flutter_bootstrap.js "$out/"
cp -R build/web/assets "$out/"
cp build/web/canvaskit/canvaskit.js build/web/canvaskit/canvaskit.wasm "$out/canvaskit/"
cp LICENSE Roboto_LICENSE.txt DEJAVU-LICENSE.txt THIRD_PARTY_NOTICES.md MPL-2.0.txt "$out/"
