#!/usr/bin/env bash
# Regenerate one N32L4 device through the full pipeline and install into src/.
# Pipeline: prepass (stage1) -> svd patch (stage2) -> svd2rust 0.37.1 -> form.
# Install: shared generic.rs at crate root; per-device tree under src/<dev>/ with
# crate-level attrs stripped and `pub mod generic` removed (uses crate-root generic).
#
# Usage: tools/regen_device.sh <DEV-UPPER> <dev-lower>
#   e.g. tools/regen_device.sh N32L403 n32l403
set -euo pipefail

DEV_U="$1"   # N32L403
DEV_L="$2"   # n32l403
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "[stage1] prepass $DEV_U"
python3 tools/svd_prepass.py "svd/${DEV_U}.svd" "build/${DEV_U}.svd"

echo "[stage2] svd patch $DEV_U"
# svdtools resolves _svd relative to the YAML's own dir; prepend an absolute _svd.
printf '_svd: "%s/build/%s.svd"\n' "$ROOT" "$DEV_U" | cat - tools/svd_patch.yaml > "$WORK/p.yaml"
svd patch "$WORK/p.yaml"   # writes build/${DEV_U}.svd.patched

echo "[stage3] svd2rust 0.37.1 $DEV_U"
( cd "$WORK" && svd2rust -i "$ROOT/build/${DEV_U}.svd.patched" --target cortex-m )
# emits $WORK/lib.rs, $WORK/device.x, $WORK/build.rs, $WORK/generic.rs (via lib include)

echo "[stage4] form split $DEV_U"
( cd "$WORK" && form -i lib.rs -o split >/dev/null )
# $WORK/split/ contains generic.rs, lib.rs (the device mod.rs), and per-peripheral dirs

echo "[install] device tree -> src/${DEV_L}/"
rm -rf "src/${DEV_L}"
mkdir -p "src/${DEV_L}"
# copy everything from split except generic{,.rs} (we use the shared crate-root generic)
for item in "$WORK"/split/*; do
  base="$(basename "$item")"
  case "$base" in
    generic|generic.rs) continue ;;
    lib.rs) cp "$item" "src/${DEV_L}/mod.rs" ;;
    *) cp -R "$item" "src/${DEV_L}/" ;;
  esac
done

# Strip the crate-level preamble (inner attrs + generic glob import) from the
# per-device mod.rs; none of it is valid inside a `pub mod <dev>;` submodule.
python3 - "$ROOT/src/${DEV_L}/mod.rs" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
# 0.37 `form` prepends crate-level preamble all on line 1: a `# ! [doc = "..."]`
# (whose value contains literal ']' chars, e.g. "[here]", so it can't be matched
# with a naive [^]]* regex), then `# ! [allow ...]`/`# ! [no_std]`/`# ! [cfg_attr
# ...]` inner attrs, then `# [allow (unused_imports)] use generic :: * ;`.
# None of it belongs in a per-device submodule (inner attrs are crate-root only;
# `use generic::*` won't resolve -- leaf files use `crate::` paths that reach the
# crate-root `pub use self::generic::*`). Rather than parse the bracket-laden
# doc attr, slice off everything up to and including the generic glob import.
marker = 'use generic :: * ;'
i = s.find(marker)
if i == -1:
    raise SystemExit('regen install: expected crate preamble + "use generic :: * ;" not found in ' + p)
s = s[i + len(marker):].lstrip()
# Immediately after the glob import, form emits `# [doc = "..."] pub mod generic ;`
# declaring the generic module. The shared generic lives at the crate root, so
# drop this decl (and any optional doc attr right before it).
import re
s = re.sub(r'(#\s*\[\s*doc[^\]]*\]\s*)?pub\s+mod\s+generic\s*;\s*', '', s, count=1)
open(p, 'w').write(s)
print(f"  patched {p} (stripped crate preamble)")
PY

# Install/refresh the shared crate-root generic.rs from this regen (0.37 shape).
# All devices share it; regenerating from either device yields the same generic.
cp "$WORK/split/generic.rs" "src/generic.rs"
rm -rf "src/generic"
if [ -d "$WORK/split/generic" ]; then
  cp -R "$WORK/split/generic" "src/generic"
fi

# Refresh device.x for this device (consumed by build.rs under feature rt).
cp "$WORK/device.x" "src/${DEV_L}/device.x"

echo "[done] $DEV_U installed."
