#!/usr/bin/env bash
# Capture the real output of the headless snippets for the docs pages.
# Usage: tools/capture-output.sh LOON_CHECKOUT   (needs Goose on PATH)
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
cd "$1"
for name in trap hello layout arrange widgets charts plots styling pixels events editor code-editor keys interrupts viewports process capabilities compare; do
  goose run "$here/snippets/$name.goose" > "$here/snippets/$name.out" 2> /dev/null
done
# Programs that print nothing on success are verified without capture.
goose run --debug "$here/snippets/headless.goose" > /dev/null
