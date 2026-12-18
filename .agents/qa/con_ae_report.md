# CON-AE: JoFotara batches d2 and d6 (decimal totals, credentials store)

Tree `D:\PICPOS-lanes\conAE`, branch `lane/conAE`, base `3f85bcbe`. Nothing committed. No network, no PostgreSQL, no schema change.

## 1. What changed (new files unless noted)

| File | Purpose |
|---|---|
| `lib/services/e_invoicing/jofotara/jo_amount.dart` | `JoAmount`: immutable, BigInt x 10^9, no `double` in any accumulating step. Rounding half away from zero at two places only: after multiply/percent/exclusive-of, and at `toXml(places: 3)`. |
| `lib/services/e_invoicing/jofotara/jo_totals.dart` | `JoTotalsLine`, `JoLineTotals`, `JoTotals`, `computeJoTotals(lines, {taxable})`. |
| `lib/services/e_invoicing/jofotara/jo_credentials_store.dart` | `JoCredentials`, `JoCredentialsStore`, `SecureJoCredentialsStore`, `JoStorageProbe`, error codes. |
| `lib/data/repositories/drift_e_invoice_repository.dart` (edited, +74/-1) | Jordan save/read goes through the store; DB gets `'********'` in `client_id` and `client_secret`. Egypt path untouched. |
| `test/unit/jofotara/jo_totals_test.dart`, `jo_totals_mutants.dart` | 23 tests. |
| `test/unit/jofotara/jo_credentials_store_test.dart` | 15 tests (store + repository over in-memory DB and in-memory storage). |
| `test/structural/jo_credentials_never_in_db_test.dart` | 4 tests (guard + 3 mutation checks). |
| `test/fixtures/jofotara/guide_totals_examples.json` | F3/F5/F7/F8 numbers copied as text with guide line numbers, plus the derived 1.000/16%/3.333 case. |

## 2. Guide vs plan: differences (the guide text was followed)

1. Guide line numbers in plan 2.2 (`س:343-352` etc.) do not match the guide text file. Re-read: F3 totals at 609-613, F5 at 1073-1082, F7 at 1619-1630, F8 at 2077-2088. Recorded in the fixture.
2. Income invoice (F3): the guide text says `TaxInclusive = Sum(RoundingAmount)`, but income lines carry no `RoundingAmount` and the example gives 109 = 116 - 7. Implemented as `Sum(LineExtensionAmount)` when `taxable: false`.
3. F7 line 2 is a zero-rate line with no line discount (allowance 2.00 = line 1 only); F3 line 2 has discount 5. Lines in the fixture were rebuilt from the guide's own line items.
4. Plan 2.1 declares `computeJoTotals(JoInvoiceDraft)`; the model is batch d3 (not mine). `computeJoTotals(List<JoTotalsLine>, {taxable})` is used so d3 maps its `JoLine` into it. `JoAmount.pct` / `toXml(scale:)` in the plan are named `pct` and `toXml(places:)` here (`scale` is the class constant).
5. The task text says "integers in fils (3 digits)". The plan (2.1) and the guide allow up to 9 digits, and a price like 1.000/1.16 cannot live in 3 digits, so the internal scale is 9 and the written scale is 3. Rounding method is not stated in the guide ("لم يرد"); half away from zero, isolated in `_roundDiv`.
6. Income source sequence: kept in the secure store (third key `e_invoice_income_seq_jofotara`, not a secret but tied to the pair). The repository interface has no field for it, so on save it takes the existing `activityCode` argument (also still written to the DB column as before) or the previously stored value. UI wiring is d13.

## 3. Decisions on d6 (please review)

- Plaintext detection: `FlutterSecureStoragePlatform.instance is FileSecureStoragePlatform`. Lab build = `DataDir.isOverridden` (`PICPOS_DATA_DIR` set), the existing mechanism. Reject when plaintext and not lab. Note: the plaintext platform is only ever installed when `PICPOS_DATA_DIR` is set, so in the shipped code the reject condition is currently unreachable; it is a guard against future change, and is tested through an injectable `JoStorageProbe`. Error code `jo_credentials_plaintext_storage` (`JoCredentialsException`); other code `jo_credentials_incomplete`.
- Placeholder passed in (`'********'`) means "unchanged" for both id and secret, so the existing UI (which prefills from the repository) keeps working.
- Reading via the repository returns the real id/secret from the store (the worker, providers, and auto-submitter read through it).
- Legacy rows (real id in DB, secret in DB or in the old secure key) are migrated on first read; if the guard rejects, nothing is moved and the row is returned as it was.
- Egypt: behavior unchanged (id stays in DB, secret in secure storage). Tested.
- `clear()` exists on the store only; no repository/UI caller was added.
- Not touched: `lib/presentation/**`, `secure_storage_service.dart`, DAO, tables, `database.dart`, `*.g.dart`, `pubspec*`.
- Frozen list: none of the files touched (`drift_e_invoice_repository.dart`, new files) appears in `FROZEN_KEEP.txt` (searched e_invoice/e_invoicing/jofotara/secure_storage/jo_: no match).

## 4. Evidence (commands run in this tree via `flutter_serial.ps1`)

| Check | Result |
|---|---|
| `flutter test test/unit/jofotara` | 38 passed (23 totals, 15 store/repository) |
| `flutter test test/structural/jo_credentials_never_in_db_test.dart` | 4 passed |
| Existing billing files (35 files: the 37 name matches minus `test/integration_pg/pg_einvoice_sweeper_pg_test.dart` (needs PostgreSQL, not run) and the non-test helper `test/helpers/fake_eta_signer.dart`) | 325 passed, 0 failed |
| `flutter test test/security test/structural` (once) | 1428 passed, 7 skipped, 1 failed: `test/security/pos_device_pairing_test.dart` role-aware login. Re-run alone: 7 passed. Not related to these files; looks load-sensitive, but only one run under load failed. |
| `dart analyze lib` | 0 lines matching `^\s+error`; 6 info-level issues, none in my files |
| `dart run tool/gen_assistant_kb.dart --check` | exit 0 |
| `git ls-files --eol` | new files LF, no CR, no control chars, no BOM; edited file keeps its working-tree CRLF over an `i/lf` index |

New files are all under 250 lines (largest: test 229, store 146).

Note: `flutter test` printed "Got dependencies!" (implicit pub resolution). `git status` shows no change to `pubspec.lock` or any tracked dependency file.

## 5. Mutations (real source edits, restored byte-for-byte afterwards)

- `TaxExclusive` after discount: `exclusive + ext`. Failed: F3/F5/F7/F8 oracle, "قبل الخصم" test, written-balance test, SHA pin.
- Round each line to 3 places before summing: failed the oracle (THREE case: 0.301/0.349 vs 0.300/0.348) and the SHA pin.
- Via double: replacing the `gross` multiplication with a double product was caught only by the SHA pin and the no-`double` source check (not by the oracle: the rest of the pipeline stayed `JoAmount`). The behavioral oracle does catch a full-double calculator (`mutDouble`, HALF case 1.0005 -> 1.001 vs 1.000), as an in-test replica.
- `toString` unmasked: failed leak test and SHA pin.
- Real `clientId` passed to the DB write in the repository: caught by the structural guard (the edit also broke compilation of the store test, so the behavioral store test did not run in that mutation).
- Order "fail first": the code was written before the tests ran; red was demonstrated by the mutation runs above, not by a pre-implementation run.

## 6. Open points / not verified

- Rounding rule of the gateway is unconfirmed (guide silent). `JoTotals.writtenValuesBalance()` plus a fixed-seed sweep exists; a fixed-seed sweep of 2000 random invoices (1-4 lines, rates 0/1/4/7/16, 6-digit prices) found 0 cases where the 3-digit written values fall outside 0.001, and the test now asserts 0. Random coverage only; d4 should still decide its policy for worst-case rounding.
- `test/integration_pg/pg_einvoice_sweeper_pg_test.dart` not run (PostgreSQL forbidden).
- No call from `lib/` to the new modules yet (by design). `JofotaraConfig`/`JofotaraService` unchanged: they still receive id and secret from the repository read.
- The picpos screen still prefills the secret/id field from the repository read (d13 removes it).
- Lab/plaintext rule never fires in production code today (see section 3).

## 7. verify_delivery

`verify_delivery.ps1 -Repo D:\PICPOS-lanes\conAE -Base 3f85bcbe -FrozenFile D:\qa\wave3_map\FROZEN_KEEP.txt` (no `-Fix`): FAIL=0, WARN=1 (4 dart/flutter processes running that are not mine), exit 0. `git -c core.autocrlf=false diff --ignore-cr-at-eol --numstat HEAD` = `74 1 lib/data/repositories/drift_e_invoice_repository.dart` (the only tracked change); the rest is untracked new files (listed in section 1).

Final re-run after the EOL change: `test/unit/jofotara` + the new structural guard + `einvoice_transmit_gate_test` + `einvoice_secret_redaction_test`: 53 passed. The full billing set, security/structural and analyze were run before that EOL-only change and were not repeated.
