#!/bin/sh
# Prints the CHANGELOG.md section for a version, without its heading, for
# release notes. Fails if the version has no section or it is empty.
#   tool/changelog_notes.sh 0.2.0 [CHANGELOG.md]
set -eu
version="$1"
file="${2:-CHANGELOG.md}"
notes="$(awk -v v="$version" '
  /^## \[/ { if (on) exit; on = (index($0, "## [" v "]") == 1); next }
  on { print }
' "$file" | sed -e '/./,$!d')"
if [ -z "$(printf '%s' "$notes" | tr -d '[:space:]')" ]; then
  echo "CHANGELOG.md has no notes for $version" >&2
  exit 1
fi
printf '%s\n' "$notes"
