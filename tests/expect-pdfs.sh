#!/usr/bin/env bash
#
# expect-pdfs.sh PAGES EXPECTED...
#
# Check a run of the action: its `pdfs` output, passed in $PDFS, must list
# exactly the EXPECTED paths (relative to the current directory, in any
# order), and every one of them must be a PDF with PAGES pages.
#
# Needs pdfinfo (poppler-utils).

set -euo pipefail

pages="$1"
shift

got="$(printf '%s\n' "${PDFS:-}" | sed '/^$/d' |
  while IFS= read -r p; do realpath --relative-to=. "$p"; done | sort)"
want="$(printf '%s\n' "$@" | sort)"

if [[ "$got" != "$want" ]]; then
  echo "::error::the pdfs output does not list the expected PDFs"
  diff <(echo "$want") <(echo "$got") | sed 's/^</expected:/; s/^>/got:     /' || true
  exit 1
fi

status=0
while IFS= read -r f; do
  if [[ ! -s "$f" ]]; then
    echo "::error::$f is missing or empty"
    status=1
    continue
  fi
  n="$(pdfinfo "$f" | awk '/^Pages:/ { print $2 }')"
  if [[ "$n" != "$pages" ]]; then
    echo "::error::$f has $n pages, expected $pages"
    status=1
  else
    echo "ok: $f ($n pages)"
  fi
done <<<"$want"
exit "$status"
