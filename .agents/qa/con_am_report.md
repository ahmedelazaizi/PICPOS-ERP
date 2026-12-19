# CON-AM report: currency precision in return caps (batch 1, ruling item 6)

## 1. What changed
- `lib/data/database/daos/sales_return_value_cap.dart`: `kReturnValueTolerance = 0.01` removed. Added `returnValueExceeds(newValue, remaining)`, which compares `FinancialUtils.toMinorUnits(newValue.abs()) > toMinorUnits(remaining)`. The effective tolerance is half a minor unit (0.0005 for JOD, 0.005 for 2 dp). Added `kReturnQtyTolerance = 0.0005`. `assertReturnValueWithinInvoice` uses the new function.
- `lib/data/repositories/returns_repository_cap.dart:47`: quantity tolerance 0.001 -> `kReturnQtyTolerance`.
- `lib/services/api/server_return_exchange_guard.dart`: value cap uses `returnValueExceeds`; the local `_qtyTolerance` is replaced by `kReturnQtyTolerance`. Both are re-exported from the existing `export ... show`.
- New `test/phase1/returns_cap/return_cap_currency_precision_test.dart` (139 lines, LF).
- The three working-tree files had CRLF (autocrlf checkout); they were normalised to LF (base = LF), without `-Fix`.

## 2. Tests
- 22.750 with 17.750 already returned: 5.001 rejected, 5.0004 accepted, on the repository and the server.
- EGP (2 dp, JOD restored in tearDown): 10.01 vs 10.00 rejected, 10.004 accepted.
- Quantity 1.0009 vs 1 rejected on the real repository path (`processSalesReturn`, stock unchanged) and on the server (`evaluateReturnAgainstOriginal`); 1.0004 accepted.
- Fail-first: the new file failed under the old behaviour (mutation 1 below = the old 0.01 rule: 1 pass / 3 fail). I did not run the file against an untouched tree separately.

## 3. Mutations (restored after each run)
| # | Mutation | Result |
|---|---|---|
| 1 | `newValue.abs() > remaining + 0.01` | killed (+1 -3) |
| 2 | `>=` instead of `>` | killed (+1 -3) |
| 3 | server keeps `+ 0.01` | killed (+2 -2) |
| 4 | repository qty back to 0.001 (extra) | killed (+3 -1) |
| 5 | server qty back to 0.001 (extra) | killed (+3 -1) |

SHA-256 limitation: my loop's hash helper was named `H`, which is an alias of `Get-History`, so before/after hashes were NOT recorded. Restoration was verified another way: each file was rewritten from the text captured before the mutation, and `git diff --stat` plus a grep for the new identifiers and for `0.01`/`0.001` confirmed the originals were back. I did not produce a SHA-256 match for the mutations, so treat that item as not met.

Hashes after the final LF normalisation (first 16 hex):
- `sales_return_value_cap.dart` 0F9001E7AFCB6A67
- `server_return_exchange_guard.dart` D53CB8AF16CD364E
- `returns_repository_cap.dart` F451FA4389B5F8CA
- test file F9F94809C54407F3

## 4. Checks run
- New test file: 4/4 passed.
- `test/phase1/returns_cap/`: +25 ~1, all passed (the PG test is skipped by the tag).
- 119 return/exchange/cap files (excluding `edit_reversal_live_path`, pg, integration_pg, http_e2e): +762 ~23, exit 0.
- `dart analyze lib`: 0 lines matching `^\s+error` (6 non-error issues, not examined).
- `dart run tool/gen_assistant_kb.dart --check`: exit 0.
- `verify_delivery.ps1 -Repo D:\PICPOS-lanes\conAL -Base 606618c4 -FrozenFile D:\qa\wave3_map\FROZEN_KEEP.txt` (no `-Fix`): FAIL=0 after the LF normalisation (the first run showed 3 EOL flips); WARN=1 (other dart/flutter processes running).
- `test/structural` + `test/security` together with the new test: +1434 ~7, all passed (no password-hash timeout).

## 5. Not verified
- `returns_cap_pg_test.dart` on the container `picpos-cloud-test-postgres-1`: run with a temporary database (created, then dropped) using the user and password from docker-compose. It FAILED 0/2 with `permission_denied:pos_return` raised from `SalePermissionGate` at the test's first return. That is a permission failure, not a tolerance one. I did not check that it also fails on base `606618c4`, so I can't say it is a known failure. The PG path of the new tolerance is therefore not verified.
- Unsupported claim avoided: no run on an untouched tree, so "currently accepts" for 5.001 is shown only through mutation 1.
- `file_size_ratchet` was covered only by `test/structural` passing; I did not look at the ratchet numbers.
- Temporary logs in `$env:TEMP` were deleted.