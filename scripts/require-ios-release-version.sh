#!/bin/sh

set -eu

# Local rebuilds should not fail when release CI variables are absent.
if [ "${CONFIGURATION:-}" != "Release" ]; then
  exit 0
fi

case "${TARGET_NAME:-}" in
  REFLEX)
    required_vars="
      REFLEX_IOS_RELEASE_BUILD_NUMBER
      REFLEX_IOS_RELEASE_MARKETING_VERSION
    "
    ;;
  REFLEXAdmin)
    required_vars="
      REFLEX_ADMIN_IOS_RELEASE_BUILD_NUMBER
      REFLEX_ADMIN_IOS_RELEASE_MARKETING_VERSION
    "
    ;;
  *)
    exit 0
    ;;
esac

missing_vars=""

for name in $required_vars
do
  eval "value=\${$name:-}"
  if [ -z "$value" ]; then
    missing_vars="$missing_vars $name"
  fi
done

if [ -n "$missing_vars" ]; then
  echo "warning: Missing release version variables:$missing_vars"
  echo "warning: Falling back to target defaults for local builds."
fi

if [ -n "${SCRIPT_OUTPUT_FILE_0:-}" ]; then
  mkdir -p "$(dirname "$SCRIPT_OUTPUT_FILE_0")"
  : > "$SCRIPT_OUTPUT_FILE_0"
fi
