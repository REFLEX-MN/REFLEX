#!/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p build
cp capture.html manifest.json build/
../../node_modules/.bin/esbuild capture-source.js --bundle --platform=browser --target=chrome120 --outfile=build/capture.js
if command -v zip >/dev/null 2>&1; then
    (cd build && zip -q -FS REFLEX-Catalog-Capture.zip manifest.json capture.html capture.js)
fi
