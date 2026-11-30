#!/bin/sh
# Writes `datastar_script` (in examples/web_live's `web`, std.web once merged) from std/web/datastar.js, after checking
# the file against std/web/datastar.js.sha256. Usage: tools/datastar-update.sh [STRATA]
set -eu
cd "$(dirname "$0")/.."
strata=${1:-target/strata}
(cd std/web && shasum -a 256 -c datastar.js.sha256)
python3 -I - std/web/datastar.js > target/datastar_script.st <<'PY'
import sys
source = open(sys.argv[1], encoding="utf-8").read()
escaped = source.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n").replace("\t", "\\t").replace("\r", "\\r")
print("/// Datastar v1.0.5, the free core (MIT, std/web/LICENSE.md), as")
print("/// `/_strata/datastar.js` serves it: std/web/datastar.js, sha256 in")
print("/// std/web/datastar.js.sha256. Written by tools/datastar-update.sh.")
print("pub fn datastar_script() -> String {")
print('  "' + escaped + '"')
print("}")
PY
STRATA_HOME=$PWD "$strata" --file examples/web_live edit web < target/datastar_script.st
