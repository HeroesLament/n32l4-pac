#!/usr/bin/env python3
"""Idempotent byte-level pre-pass for NSING N32L4xx vendor SVDs.

Stage 1 of the PAC pipeline: fix malformed XML that blocks svd-parser /
svd2rust BEFORE svdtools sees it. Structural fixes belong in the svdtools
YAML patch (stage 2), not here.

Design contract:
  * Reads a PRISTINE vendor SVD (never mutated) and writes a corrected copy.
  * Idempotent by DEFECT PATTERN, not by inserted markers: a rule applies
    only where its defect signature still matches; once corrected, the
    signature no longer matches, so re-runs are no-ops. Running twice
    produces byte-identical output.
  * Every rule reports how many sites it touched, so the run is auditable
    and unexpected counts surface immediately.
"""
import argparse
import sys
from dataclasses import dataclass
from typing import Callable


@dataclass
class Rule:
    name: str
    # detect: returns number of defect sites currently present (pre-fix).
    detect: Callable[[bytes], int]
    # apply: returns (new_bytes, sites_fixed).
    apply: Callable[[bytes], tuple]
    # Expected number of sites in the pristine vendor file. None = don't assert.
    expected: int | None = None


def _count(data: bytes, needle: bytes) -> int:
    return data.count(needle)


def _replace_exact(data: bytes, old: bytes, new: bytes) -> tuple:
    n = data.count(old)
    return (data.replace(old, new), n) if n else (data, 0)


# --- Rule set -------------------------------------------------------------
# R1: SVD spec allows access = read-only | write-only | read-write |
#     writeOnce | read-writeOnce. The vendor used bare 'read' and 'write',
#     which svd-parser rejects ("unknown access variant"). Map to the
#     spec-legal -only forms. Scoped to the <access>...</access> element so
#     we never touch identifier text elsewhere.
RULES = [
    Rule(
        name="access:write->write-only",
        detect=lambda d: _count(d, b"<access>write</access>"),
        apply=lambda d: _replace_exact(d, b"<access>write</access>",
                                       b"<access>write-only</access>"),
        expected=3,
    ),
    Rule(
        name="access:read->read-only",
        detect=lambda d: _count(d, b"<access>read</access>"),
        apply=lambda d: _replace_exact(d, b"<access>read</access>",
                                       b"<access>read-only</access>"),
        expected=3,
    ),
]


def run(src: str, dst: str, strict: bool) -> int:
    with open(src, "rb") as f:
        data = f.read()
    original_len = len(data)

    print(f"[prepass] input : {src} ({original_len} bytes)")
    total_fixed = 0
    for rule in RULES:
        present = rule.detect(data)
        if rule.expected is not None and present not in (0, rule.expected):
            msg = (f"[prepass] WARNING rule '{rule.name}': found {present} "
                   f"sites, expected {rule.expected} or 0 (already fixed)")
            print(msg)
            if strict:
                print("[prepass] strict mode: aborting on unexpected count")
                return 2
        data, fixed = rule.apply(data)
        total_fixed += fixed
        state = "fixed" if fixed else ("clean/idempotent" if present == 0
                                       else "no-op")
        print(f"[prepass]   {rule.name}: detected={present} applied={fixed} "
              f"({state})")

    # Verify no rule's defect signature survives (true idempotent endpoint).
    residual = sum(r.detect(data) for r in RULES)
    if residual:
        print(f"[prepass] ERROR: {residual} defect sites remain after apply")
        return 1

    with open(dst, "wb") as f:
        f.write(data)
    print(f"[prepass] output: {dst} ({len(data)} bytes, "
          f"{total_fixed} total sites fixed)")
    return 0


def main() -> int:
    ap = argparse.ArgumentParser(description="Idempotent SVD pre-pass.")
    ap.add_argument("src", help="pristine vendor SVD (read-only input)")
    ap.add_argument("dst", help="corrected SVD output path")
    ap.add_argument("--strict", action="store_true",
                    help="abort if a rule's site count is unexpected")
    args = ap.parse_args()
    return run(args.src, args.dst, args.strict)


if __name__ == "__main__":
    sys.exit(main())
