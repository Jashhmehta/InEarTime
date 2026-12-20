#!/bin/bash
# Rebuilds docs/InEarTime-Architecture.pdf from docs/architecture/architecture.html.
#
# Chrome, not WebKit. WKWebView's createPDF renders the whole document as one
# enormous single page, and its printOperation ran away to millions of pages
# when driven from a script with no host window. Chrome honours the @page CSS
# and paginates correctly.
set -euo pipefail
cd "$(dirname "$0")/.."

CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
[ -x "$CHROME" ] || { echo "Google Chrome not found at $CHROME"; exit 1; }

PROFILE="$(mktemp -d)"            # its own profile, so a running Chrome is untouched
trap 'rm -rf "$PROFILE"' EXIT

"$CHROME" --headless=new --disable-gpu --no-sandbox \
  --user-data-dir="$PROFILE" --no-pdf-header-footer \
  --print-to-pdf="$PWD/docs/InEarTime-Architecture.pdf" \
  "file://$PWD/docs/architecture/architecture.html" 2>&1 | grep -i written || true
