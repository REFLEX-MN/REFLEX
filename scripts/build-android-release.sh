#!/bin/sh

set -eu

ROOT_DIR="$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)"
ANDROID_DIR="$ROOT_DIR/clients/android"

missing=""

require_var() {
  eval "value=\${$1:-}"
  if [ -z "$value" ]; then
    missing="$missing $1"
  fi
}

require_var REFLEX_UPLOAD_STORE_FILE
require_var REFLEX_UPLOAD_STORE_PASSWORD
require_var REFLEX_UPLOAD_KEY_ALIAS
require_var REFLEX_UPLOAD_KEY_PASSWORD
require_var REFLEX_RELEASE_VERSION_CODE
require_var REFLEX_RELEASE_VERSION_NAME
require_var REFLEX_BACKEND_BASE_URL
require_var REFLEX_ANDROID_APP_LINK_SHA256

if [ -n "$missing" ]; then
  echo "error: Missing required Android release variables:$missing" >&2
  exit 1
fi

if [ ! -f "$REFLEX_UPLOAD_STORE_FILE" ]; then
  echo "error: REFLEX_UPLOAD_STORE_FILE does not exist: $REFLEX_UPLOAD_STORE_FILE" >&2
  exit 1
fi

cd "$ANDROID_DIR"

if [ ! -f "$ANDROID_DIR/app/google-services.json" ]; then
  echo "error: Android Firebase config is missing: $ANDROID_DIR/app/google-services.json" >&2
  exit 1
fi

ASSETLINKS_URL="${REFLEX_ASSETLINKS_URL:-https://shop.example.invalid/.well-known/assetlinks.json}"
APP_LINKS_REQUIRED="${REFLEX_REQUIRE_APP_LINKS:-1}"
APP_LINKS_STATUS="skipped"

app_links_problem() {
  message="$1"
  APP_LINKS_STATUS="warning: $message"
  if [ "$APP_LINKS_REQUIRED" = "1" ]; then
    echo "error: $message" >&2
    exit 1
  fi
  echo "warning: $message" >&2
}

check_app_links() {
  if [ -z "${REFLEX_ANDROID_APP_LINK_SHA256:-}" ]; then
    APP_LINKS_STATUS="skipped; set REFLEX_ANDROID_APP_LINK_SHA256 to check"
    if [ "$APP_LINKS_REQUIRED" = "1" ]; then
      echo "error: REFLEX_ANDROID_APP_LINK_SHA256 is required when REFLEX_REQUIRE_APP_LINKS=1" >&2
      exit 1
    fi
    return
  fi

  assetlinks_body="$(mktemp)"
  assetlinks_headers="$(mktemp)"
  trap 'rm -f "$assetlinks_body" "$assetlinks_headers"' EXIT

  if ! assetlinks_status="$(curl -q -sS --connect-timeout 10 --max-time 30 -D "$assetlinks_headers" -o "$assetlinks_body" -w "%{http_code}" "$ASSETLINKS_URL")"; then
    app_links_problem "Android App Links file could not be fetched: $ASSETLINKS_URL"
    return
  fi
  if [ "$assetlinks_status" != "200" ]; then
    app_links_problem "Android App Links file is not reachable: $ASSETLINKS_URL returned $assetlinks_status"
    return
  fi

  if ! grep -qi '^content-type:.*application/json' "$assetlinks_headers"; then
    app_links_problem "Android App Links file must be served as application/json: $ASSETLINKS_URL"
    return
  fi

  if ! node - "$assetlinks_body" "$REFLEX_ANDROID_APP_LINK_SHA256" <<'NODE'
const fs = require("fs");
const [file, fingerprint] = process.argv.slice(2);
let payload;
try {
  payload = JSON.parse(fs.readFileSync(file, "utf8"));
} catch (error) {
  console.error(`error: Android App Links file is not valid JSON: ${error.message}`);
  process.exit(1);
}

const entries = Array.isArray(payload) ? payload : [];
const normalizedFingerprint = fingerprint.trim().toUpperCase();
const match = entries.some((entry) => {
  const target = entry && entry.target;
  const relations = Array.isArray(entry && entry.relation) ? entry.relation : [];
  const fingerprints = Array.isArray(target && target.sha256_cert_fingerprints)
    ? target.sha256_cert_fingerprints
    : [];
  return relations.includes("delegate_permission/common.handle_all_urls") &&
    target &&
    target.namespace === "android_app" &&
    target.package_name === "mn.reflex" &&
    fingerprints.some((value) => String(value).trim().toUpperCase() === normalizedFingerprint);
});

if (!match) {
  console.error("error: Android App Links file does not contain mn.reflex with REFLEX_ANDROID_APP_LINK_SHA256");
  process.exit(1);
}
NODE
  then
    app_links_problem "Android App Links file does not match mn.reflex and REFLEX_ANDROID_APP_LINK_SHA256"
    return
  fi

  APP_LINKS_STATUS="ok $ASSETLINKS_URL"
}

check_app_links

./gradlew \
  checkReleaseLocal

./gradlew \
  :app:assembleRelease \
  :app:bundleRelease \
  :app:printReleaseArtifactSummary

AAB_PATH="$ANDROID_DIR/app/build/outputs/bundle/release/app-release.aab"
APK_PATH="$ANDROID_DIR/app/build/outputs/apk/release/app-release.apk"

verify_signed_aab() {
  artifact_path="$1"
  if [ ! -f "$artifact_path" ]; then
    echo "error: Release AAB is missing: $artifact_path" >&2
    exit 1
  fi

  signer_output="$(jarsigner -verify -verbose -certs "$artifact_path" 2>&1 || true)"
  case "$signer_output" in
    *"jar verified."*) ;;
    *)
      echo "error: Release AAB is not signed correctly: $artifact_path" >&2
      printf '%s\n' "$signer_output" >&2
      exit 1
      ;;
  esac
}

find_apksigner() {
  if [ -n "${APKSIGNER:-}" ]; then
    printf '%s\n' "$APKSIGNER"
    return
  fi

  find "${ANDROID_HOME:-}" "${ANDROID_SDK_ROOT:-}" "$HOME/Library/Android/sdk" \
    -path '*/apksigner' -type f 2>/dev/null | sort | tail -1
}

verify_signed_apk() {
  if [ ! -f "$APK_PATH" ]; then
    echo "error: Release APK is missing: $APK_PATH" >&2
    exit 1
  fi

  apksigner_path="$(find_apksigner)"
  if [ -z "$apksigner_path" ] || [ ! -x "$apksigner_path" ]; then
    echo "error: apksigner was not found. Set APKSIGNER or ANDROID_HOME." >&2
    exit 1
  fi

  if ! "$apksigner_path" verify --verbose "$APK_PATH"; then
    echo "error: Release APK is not signed correctly: $APK_PATH" >&2
    exit 1
  fi
}

verify_signed_aab "$AAB_PATH"
verify_signed_apk

echo
echo "Artifacts:"
echo "  APK:     $APK_PATH"
echo "  AAB:     $AAB_PATH"
echo "  Mapping: $ANDROID_DIR/app/build/outputs/mapping/release/mapping.txt"
echo "  Symbols: $ANDROID_DIR/app/build/intermediates/native_symbol_tables/release/extractReleaseNativeSymbolTables/out"
echo "  App Links: $APP_LINKS_STATUS"
