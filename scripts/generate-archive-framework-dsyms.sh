#!/bin/sh

set -eu

if [ "$#" -ne 1 ]; then
  echo "usage: $0 <path-to.xcarchive>" >&2
  exit 1
fi

ARCHIVE_PATH="$1"
APP_DIR="$(find "$ARCHIVE_PATH/Products/Applications" -maxdepth 1 -name '*.app' | head -n 1)"

if [ -z "${APP_DIR:-}" ] || [ ! -d "$APP_DIR" ]; then
  echo "error: could not find app bundle in archive: $ARCHIVE_PATH" >&2
  exit 1
fi

FRAMEWORKS_DIR="$APP_DIR/Frameworks"
DSYMS_DIR="$ARCHIVE_PATH/dSYMs"

if [ ! -d "$FRAMEWORKS_DIR" ]; then
  echo "No embedded frameworks found in $APP_DIR"
  exit 0
fi

mkdir -p "$DSYMS_DIR"

find "$FRAMEWORKS_DIR" -maxdepth 1 -type d -name '*.framework' | while IFS= read -r framework_dir; do
  framework_name="$(basename "$framework_dir" .framework)"
  binary_path="$framework_dir/$framework_name"

  if [ ! -f "$binary_path" ]; then
    continue
  fi

  output_path="$DSYMS_DIR/$framework_name.framework.dSYM"
  rm -rf "$output_path"

  echo "Generating dSYM for $framework_name"
  dsymutil "$binary_path" -o "$output_path" >/dev/null 2>&1 || {
    echo "warning: dsymutil failed for $framework_name" >&2
    rm -rf "$output_path"
    continue
  }
done
