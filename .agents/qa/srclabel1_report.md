# SRCLABEL-1 QA report

## 1. Scope and implementation
- Added optional `ReturnRecordRow.originalSource` (defaults to `null`) and populated it from the original sales invoice's `source` field.
- Displayed the source as secondary text under the original invoice number and in the sales-return details dialog: `m1_pos` → cashier phone, `desktop` → office cashier, `cloud_rep` → sales rep, unknown → unspecified, `null` → omitted.
- Added English catalog entries; no schema, generated database code, database contract, or frozen `lib/presentation/screens/` files changed.

## 2. Focused tests
- PASS: `flutter test --no-pub test/unit/sales_return_records_multi_return_test.dart`.
- PASS: `flutter test --no-pub test/widget/picpos_return_records_j2_test.dart --plain-name 'original invoice source labels render and null stays silent'`.
- PASS: one SHA-256-checked in-memory mutation dropping repository field population made the targeted unit test fail (`originalSource` was `null`); the original file was restored byte-for-byte. PowerShell hash function: `FileHash256`.
- Note: the first widget assertion expected the exact full secondary string and failed; it was corrected to assert partial text, and the focused widget test then passed.

## 3. Required broader checks
- Pending: matching `test/` return-record files, `dart analyze lib`, `dart run tool/gen_assistant_kb.dart --check`, delivery verification, and `test/structural`.

## 4. Line endings and repository state
- Dart files modified by this task use LF as indexed; `assets/i18n/en.json` remains CRLF.
- No unrelated changed files were observed at initial inspection. No commit or push performed.

## 5. Not run / limitations
- PostgreSQL and excluded live/PG tests were not run as instructed.
- The focused database unit test emitted non-fatal `MissingPluginException` diagnostics for `path_provider`; test result was PASS.
