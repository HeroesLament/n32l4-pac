# `n32l4` PAC

svd2rust peripheral access crate for the NSING (Nationstech) **N32L40x**
family. Dual-device: `n32l403` (MKS SERVO42D MCU) and `n32l406` (MKS SERVO57D
MCU). Layout mirrors the n32g4 family crate (shared `generic`, per-device
module behind a feature).

Part of the [`servo4257-rs`](../servo4257-rs) project. Consumed by
[`n32l4xx-hal`](../n32l4xx-hal).

## Status: both devices build

```
cargo build --features n32l403 --target thumbv7em-none-eabihf
cargo build --features n32l406 --target thumbv7em-none-eabihf
```

(Pinned to `nightly-2026-06-07` for workspace consistency; the PAC itself also
builds on stable.)

## Build pipeline (three stages)

The crate is regenerated from pristine vendor SVDs through a fixed pipeline.
Stages 1 and 2 never mutate the vendor SVD; corrected copies go to `build/`.

```
svd/N32L40x.svd                          pristine vendor SVD (read-only input)
  -> (1) tools/svd_prepass.py            byte-level XML fixes (malformed
                                         <access> enums); idempotent by
                                         defect-pattern, not markers
  -> (2) svd patch + tools/svd_patch.yaml  svdtools structural normalization:
                                         strip per-peripheral register prefix
                                         (RCC_CFG -> cfg), add field
                                         <enumeratedValues> the HAL relies on
  -> (3) svd2rust 0.37.1                 generate the PAC
  -> (4) form                            split into the module tree
```

### Why stage 2 exists

The n32g4 family PAC (which the n32g4xx-hal lineage targets) was generated
from a cleaned SVD: register names have the peripheral prefix stripped
(`cfg`, not `rcc_cfg`) and fields carry `<enumeratedValues>` (so the HAL can
match on `Sclksw::Pll`, `Ahbpres::Div2`). The raw NSING vendor SVD has neither.
Stage 2 reproduces that dialect so the HAL stays close to upstream rather than
being rewritten against raw register names / bare bit accessors. Enum values
are cross-checked against the vendor SDK headers (`n32l40-sdk/.../inc/`),
never invented. NOTE: the variant *names* come from the n32g4 PAC but the
*values* are SDK-sourced, because the encodings are NOT always identical --
e.g. N32L4 `SCLKSW` is Msi=0/Hsi=1/Hse=2/Pll=3 (it has an MSI source) whereas
the n32g4 enum is Hsi=0/Hse=1/Pll=2; copying n32g4 values blindly would select
the wrong clock source on L4 silicon.

The n32g4 PAC's identifier shape (`Sclksw`, `SclkswR`, `CfgSpec` -- PascalCase
types, `R`/`W` reader/writer suffixes, no `_A`/`_SPEC`) is the svd2rust **0.32+
default theme**. svd2rust <= 0.31 emits the legacy shape (`SCLKSW_A`,
`SCLKSW_R`, `CFG_SPEC`, CONSTANT_CASE peripherals) which the HAL does not
resolve against. The PAC is therefore generated with svd2rust **0.37.1**; this
also yields PascalCase peripheral names (`Rcc`, not `RCC`), so no separate
casing patch is needed.

COMP is intentionally NOT prefix-stripped (mixed `COMP_`/`COMP1_`/`COMP2_`
prefixes would collide); the firmware does not use COMP for the control loop.

## Regenerating a device

```
# stage 1
python3 tools/svd_prepass.py svd/N32L403.svd build/N32L403.svd
# stage 2  (svdtools resolves _svd relative to the YAML's own dir;
#           prepend an `_svd:` line pointing at the absolute build/ path)
printf '_svd: "%s/build/N32L403.svd"\n' "$PWD" | cat - tools/svd_patch.yaml > /tmp/p.yaml
svd patch /tmp/p.yaml                       # writes build/N32L403.svd.patched
# stages 3-4
svd2rust -i build/N32L403.svd.patched --target cortex-m   # emits lib.rs, device.x
form -i lib.rs -o split
# install: cp split/* into src/n32l403/, drop the per-device generic{,/} (use
# the shared crate-root generic), mv lib.rs -> mod.rs, strip the crate-level
# attrs + `pub mod generic` from mod.rs.
```

## Layout

```
svd/        pristine vendor SVDs (N32L403, N32L406)
build/      stage-1 (.svd) and stage-2 (.svd.patched) outputs
tools/      svd_prepass.py (stage 1), svd_patch.yaml (stage 2)
src/        generic.rs + generic/ (shared); n32l403/, n32l406/ (per device)
```

## License

MIT OR Apache-2.0.
