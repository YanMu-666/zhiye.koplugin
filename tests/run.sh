#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
export ZHIYE_PLUGIN="$ROOT/zhiye.koplugin"
MOON_DIR=${MOON_DIR:-$ROOT/.deps/moon}
if [ ! -f "$MOON_DIR/tests/run.sh" ]; then
    echo "Set MOON_DIR to a Moon checkout (tested: v0.8.10). See docs/DEVELOPMENT.md." >&2
    exit 1
fi
export KO_HOME="${KO_HOME:-$ROOT/.test-data}"
python3 "$ROOT/tools/package.py"
exec bash "$MOON_DIR/tests/run.sh" "$ROOT/tests/preview_spec.lua" "$ROOT/tests/v02_spec.lua" "$ROOT/tests/canvas_spec.lua" "$ROOT/tests/generation_spec.lua" "$ROOT/tests/release_spec.lua" "$ROOT/tests/package_spec.lua" "$ROOT/tests/long_range_spec.lua" "$ROOT/tests/range_spec.lua" "$ROOT/tests/evidence_recovery_spec.lua" "$ROOT/tests/recovery_flow_spec.lua" "$ROOT/tests/partial_graph_spec.lua" "$ROOT/tests/partial_flow_spec.lua" "$ROOT/tests/model_route_spec.lua" "$ROOT/tests/reading_view_spec.lua" "$ROOT/tests/book_ui_spec.lua" "$ROOT/tests/book_spec.lua" "$ROOT/tests/book_payload_spec.lua"
