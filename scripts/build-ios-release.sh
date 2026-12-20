#!/bin/sh

set -eu

ROOT_DIR="$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)"
IOS_DIR="$ROOT_DIR/clients/ios"
PROJECT_PATH="$IOS_DIR/REFLEX.xcodeproj"
PACKAGE_DIR="$IOS_DIR/REFLEXCore"

SCHEME="${REFLEX_IOS_SCHEME:-REFLEX}"
CONFIGURATION="${REFLEX_IOS_CONFIGURATION:-Release}"
DESTINATION="${REFLEX_IOS_DESTINATION:-generic/platform=iOS}"
ARCHIVE_PATH="${REFLEX_IOS_ARCHIVE_PATH:-$IOS_DIR/build/${SCHEME}.xcarchive}"
DERIVED_DATA_PATH="${REFLEX_IOS_DERIVED_DATA_PATH:-$IOS_DIR/build/DerivedData}"

missing=""

require_var() {
  eval "value=\${$1:-}"
  if [ -z "$value" ]; then
    missing="$missing $1"
  fi
}

case "$SCHEME" in
  REFLEX)
    require_var REFLEX_IOS_RELEASE_BUILD_NUMBER
    require_var REFLEX_IOS_RELEASE_MARKETING_VERSION
    RELEASE_BUILD_NUMBER="${REFLEX_IOS_RELEASE_BUILD_NUMBER:-}"
    RELEASE_MARKETING_VERSION="${REFLEX_IOS_RELEASE_MARKETING_VERSION:-}"
    ;;
  REFLEXAdmin)
    require_var REFLEX_ADMIN_IOS_RELEASE_BUILD_NUMBER
    require_var REFLEX_ADMIN_IOS_RELEASE_MARKETING_VERSION
    RELEASE_BUILD_NUMBER="${REFLEX_ADMIN_IOS_RELEASE_BUILD_NUMBER:-}"
    RELEASE_MARKETING_VERSION="${REFLEX_ADMIN_IOS_RELEASE_MARKETING_VERSION:-}"
    ;;
  *)
    echo "error: Unsupported iOS release scheme: $SCHEME" >&2
    exit 1
    ;;
esac

if [ -n "$missing" ]; then
  echo "error: Missing required iOS release variables:$missing" >&2
  exit 1
fi

if [ ! -d "$PROJECT_PATH" ]; then
  echo "error: Missing Xcode project at $PROJECT_PATH" >&2
  exit 1
fi

echo "Archiving iOS app..."
xcodebuild \
  -project "$PROJECT_PATH" \
  -scheme "$SCHEME" \
  -configuration "$CONFIGURATION" \
  -destination "$DESTINATION" \
  -derivedDataPath "$DERIVED_DATA_PATH" \
  -archivePath "$ARCHIVE_PATH" \
  CURRENT_PROJECT_VERSION="$RELEASE_BUILD_NUMBER" \
  MARKETING_VERSION="$RELEASE_MARKETING_VERSION" \
  clean archive

"$ROOT_DIR/scripts/generate-archive-framework-dsyms.sh" "$ARCHIVE_PATH"

if [ "${REFLEX_IOS_UPLOAD_CRASHLYTICS_SYMBOLS:-0}" = "1" ]; then
  UPLOAD_SYMBOLS="$(find "$DERIVED_DATA_PATH/SourcePackages/checkouts/firebase-ios-sdk" -name upload-symbols -type f 2>/dev/null | head -1 || true)"
  GOOGLE_PLIST="$IOS_DIR/$SCHEME/GoogleService-Info.plist"
  if [ -n "$UPLOAD_SYMBOLS" ] && [ -f "$GOOGLE_PLIST" ]; then
    echo "Uploading dSYMs to Crashlytics..."
    "$UPLOAD_SYMBOLS" -gsp "$GOOGLE_PLIST" -p ios "$ARCHIVE_PATH/dSYMs" || \
      echo "warning: Crashlytics dSYM upload failed; upload manually from the archive" >&2
  else
    echo "warning: Skipping Crashlytics dSYM upload (upload-symbols or GoogleService-Info.plist not found)" >&2
  fi
else
  echo "Skipping Crashlytics dSYM upload; set REFLEX_IOS_UPLOAD_CRASHLYTICS_SYMBOLS=1 only for an authorized upload."
fi

echo
echo "Archive:"
echo "  $ARCHIVE_PATH"
echo
echo "Next:"
echo "  - Open the archive in Xcode Organizer for TestFlight/App Store upload"
echo "  - Or export manually with xcodebuild -exportArchive if you already have export options configured"
