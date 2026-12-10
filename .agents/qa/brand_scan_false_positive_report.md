# Brand scan false positive (v6) — report

## Evidence
`D:\qa\logs\build_picpos_v6.log`: `FORBIDDEN data/app.so @0x3f8d3: "urAl..9..[.1.g}...."`.
Bytes around the hit: `c2 73 c0 24 30 6b 2a c3 | 75 72 41 6c | c0 0f 39 19 ...`, i.e. binary noise in AOT code.
`0xc3` is not an ASCII letter, so the hit counted as a "word start". The scanner compared with `b[i] | 0x20`
(case-insensitive), so any 4 bytes matching `ural` in any case combination were rejected.
`app.so` differs per build; v3/v4/v5 did not hit by chance.

## Change (`tool/brand_artifact_scan.dart`)
New `_hasConsistentCase`; used in the narrow and wide (UTF-16LE) `ural` branches of `scanBrandBytes`.
Only `ural`, `URAL`, `Ural` match; any other mix (`urAl`, `uRal`, `URal`, `uRAL`...) is ignored.
Rationale (also in the code comment): no plausible brand-name spelling uses such mixed case, while a 4-byte
case-insensitive match can occur by chance in large binaries (3 of 16 case patterns are kept).
Unchanged: word-start rule, `monexia` (7 letters, negligible chance; stays case-insensitive for every mix),
Arabic spellings (UTF-8/UTF-16), SHA-256 deny list, `data/icudtl.dat: Uralsk.meta` exception,
the text regex `forbiddenBrandText` (file names / sources, still case-insensitive).
`tool/ci/apk_scan.dart` reuses `scanBrandBytes`; it gets the same rule and its tests still pass.

## Tests (`test/structural/brand_artifact_guard_test.dart`, new group (c); no existing test changed)
- (a) `urAl` in the real v6 context => no hit (narrow and wide); `uRaL`, `URal`, `uRal`, `uRAL`, `urAL`, `UrAl`, `UrAL` => no hit.
- (b) `ural`, `Ural`, `URAL` after a non-letter byte => forbidden, narrow and wide.
- word-start rule: letter before (`natural`, `Strural`) => no hit.
- (c) `Uralsk.meta` allowed only in `data/icudtl.dat`, forbidden elsewhere.
- (d) `monexia`/`Monexia`/`MONEXIA`/`mOnExIa` forbidden, narrow and wide.
- (e) Arabic UTF-8/UTF-16 still forbidden; deny hash list still has 4 entries.
- (f) the existing real-bundle test (b) is kept.

## Mutations (SHA-256 verified; original restored: E21BA0B5...FAAB)
- M1 case check returns true (= case-insensitive again): 2 failures.
- M2 check removed on narrow branch only: 2 failures.
- M3 check removed on wide branch only: 2 failures.
The new tests were not run against the original code before the fix (fail-first is shown by the mutations, which reproduce the old behavior).

## Real bundles (read only, `dart tool/brand_artifact_scan.dart <dir>`)
- `D:\PICPOS-ERP\build\windows\x64\runner\Release`: CLEAN, exception `data/icudtl.dat :: Uralsk: 1`
- `D:\qa\trial_app_v6`: CLEAN, same exception
- `D:\qa\trial_app_v5`: CLEAN, same exception
No file in those folders was modified.

## Checks
- `flutter test` brand_artifact_guard_test + apk_scan_test + apk_artifact_guard_test: pass (the bundle test is skipped in this tree: no bundle).
- `flutter test test/structural`: 1157 passed, 7 skipped, 0 failed.
- `dart analyze lib`: 0 errors; `test`: 0 errors; `tool`: 28 errors, none in the touched files (pre-existing, not investigated).
- `verify_delivery.ps1`: first run without `-Fix` reported EOL flip LF->CRLF in the 2 edited files (the edit tool wrote CRLF); fixed with `-Fix` => FAIL=0.

## Not verified
- `run_full_gate.ps1` was not found, so the gate was replaced by direct `flutter test` through `flutter_serial.ps1`.
- A full `build_picpos.bat` rebuild was not run.
- The scanner was not run on the exact v6 `app.so` that produced the false hit (the log's build output is not kept); only the byte context was reproduced synthetically.
