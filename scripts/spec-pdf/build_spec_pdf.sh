#!/usr/bin/env bash
# Build a PDF from a Markdown spec. The .md file is the master copy;
# the PDF next to it is a generated output and should not be edited by hand.
#
# Usage: scripts/spec-pdf/build_spec_pdf.sh "docs/.../Some Spec.md"
# Needs: pandoc, and Microsoft Edge or Google Chrome (headless printing).
# Mermaid diagrams are rendered by mermaid.js, loaded from jsDelivr (internet needed).
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
md="${1:?usage: build_spec_pdf.sh <file.md>}"
[ -f "$md" ] || { echo "not found: $md" >&2; exit 1; }

md_dir="$(cd "$(dirname "$md")" && pwd)"
pdf="$md_dir/$(basename "${md%.md}").pdf"
title="$(sed -n 's/^# //p' "$md" | head -1)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
html="$tmp/spec.html"

pandoc "$md" --from gfm --to html5 --standalone \
  --embed-resources --resource-path "$md_dir" \
  --metadata title="$title" \
  --lua-filter "$here/mermaid.lua" \
  --include-in-header "$here/header.html" \
  --output "$html"

browser=""
for b in "/c/Program Files (x86)/Microsoft/Edge/Application/msedge.exe" \
         "/c/Program Files/Microsoft/Edge/Application/msedge.exe" \
         "/c/Program Files/Google/Chrome/Application/chrome.exe" \
         "$(command -v chromium || true)" "$(command -v google-chrome || true)"; do
  [ -n "$b" ] && [ -x "$b" ] && { browser="$b"; break; }
done
[ -n "$browser" ] || { echo "Edge or Chrome not found" >&2; exit 1; }

to_native() { if command -v cygpath >/dev/null; then cygpath -w "$1"; else echo "$1"; fi; }
url="file:///$(to_native "$html" | sed 's#\\#/#g; s#^/##')"

out="$tmp/out.pdf"
"$browser" --headless=new --disable-gpu --no-pdf-header-footer --generate-pdf-document-outline \
  --virtual-time-budget=15000 \
  --user-data-dir="$(to_native "$tmp/profile")" \
  --print-to-pdf="$(to_native "$out")" "$url" >"$tmp/browser.log" 2>&1 || true

if [ ! -s "$out" ]; then
  echo "PDF printing failed; browser output:" >&2
  cat "$tmp/browser.log" >&2
  exit 1
fi
mv -f "$out" "$pdf"
echo "Wrote $pdf"
