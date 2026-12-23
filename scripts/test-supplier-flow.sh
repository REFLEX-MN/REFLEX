#!/usr/bin/env bash
# Requires Java 21 and npm ci. Keep Firestore traffic on a disposable demo project.
set -euo pipefail
cd "$(dirname "$0")/.."
jar=cloud-firestore-emulator-v1.20.2.jar
directory="${HOME}/.cache/firebase/emulators"
mkdir -p "$directory"
if [[ ! -f "$directory/$jar" ]]; then
    curl --fail --silent --show-error --retry 3 "https://storage.googleapis.com/firebase-preview-drop/emulator/$jar" -o "$directory/$jar"
fi
echo "4a117fc297b1441eac1b7756e80442e86ef88865b9e3caf6f59eabf83da574f8  $directory/$jar" | shasum -a 256 -c -
log=$(mktemp)
export GCLOUD_PROJECT=demo-reflex-pdd
export FIRESTORE_EMULATOR_HOST=127.0.0.1:18791
java -Xmx256m -XX:ActiveProcessorCount=2 -jar "$directory/$jar" \
    --host 127.0.0.1 --port 18791 --project_id "$GCLOUD_PROJECT" --rules "$PWD/infra/firestore.rules" >"$log" 2>&1 &
emulator=$!
trap 'kill "$emulator" 2>/dev/null || true; rm -f "$log"' EXIT
for attempt in {1..60}; do
    if grep -q 'API endpoint:' "$log"; then break; fi
    kill -0 "$emulator" 2>/dev/null || break
    sleep 1
done
if ! grep -q 'API endpoint:' "$log"; then cat "$log"; exit 1; fi
npm run test --workspace @reflex/backend-functions -- tests/pinduoduo-emulator.test.ts
