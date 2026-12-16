# CON-F report

Lane: `D:\PICPOS-lanes\conF`, branch `lane/conF`, base `d6dbf7c6`. No commit, no push.

## 1. Behaviour as the cashier and the manager see it

**Defect 361 - "Open shift" never silent.** Empty, non-numeric or negative opening cash now shows under the field
"أدخل الرصيد الافتتاحي (صفراً إن لم يكن في الدرج نقد)" (EN: "Enter the opening cash (0 if the drawer has none)") and no request is sent.
The empty field is deliberately NOT turned into 0 (an existing test pins "starts empty", and a forgotten count should not open a shift
silently); typing `0` opens with exactly 0. The message clears on typing. Arabic-Indic / Persian digits and the Arabic decimal separator
(`٣٢٫٥` -> `32.5`) are accepted, and also in the close-count field (same formatter).

**Defects 365/366 - manager approval dialog.** One message per reason (AR + EN in `mobile_pos/lib/l10n/strings.dart`):
invalid_credentials, self_approval, approver_not_authorised, branch_access_denied, password_change_required, locked_out,
not_ready, session_required. `locked_out` says "حاول بعد N دقيقة" (seconds rounded UP to whole minutes; 840 s -> 14) or
"حاول بعد قليل" when the office did not send the field. A network failure says the office is required; an unknown code keeps the old generic text.
The two fields are named "اسم مستخدم المدير" and "كلمة مرور المدير في المكتب" with the helper line
"هي كلمة مرور المكتب نفسها، لا رمز الجوال ولا رمز القفل".
Root cause found on the way: the office answers `{error:'<English text>', code:'<code>'}` and the client used to put the TEXT in
`M1PosApiError.code`, so no code could ever be matched. `grantApproval` now surfaces the machine code (`ApiError.bodyCode`, additive).

**Defect 362 (display only).** The receipt page shows the number inside an LTR `Directionality` (row value) and an LRI..PDI isolate in
the title when the number holds an RTL letter. The copy button copies the original number (tested: no U+200E/2066/2069).
The returns list/detail use the same widget. Numbering and branch code are untouched.
## 2. Permissions and constraints

- No new permission codes; the approver checks (`ManagerApprovalRules`, branch access, forced password change) are untouched.
- Lock limits unchanged: `ServerLoginThrottle.maxAttempts = 5`, `lockoutDuration = 15 min`, key types `approval:requester:<id>`,
  `approval:user:<name>`, `approval:card:<hash>` unchanged (tested). Added only read-only helpers `lockoutRemainingSeconds(key)` and
  `markLockoutAudited(key)` (in-memory, cleared by `reset()`), no change to counting or persistence.
- Server (`lib/services/api/api_approval_handler.dart`): the 429 body is now `{error, code:'locked_out', retryAfterSeconds}`; status, `code` and `error` unchanged
  (old phones ignore the extra field). `retryAfterSeconds` = max seconds left over the locked keys, at least 1. One `manager_approval_denied` audit line
  (`reason=locked_out`) per lock episode; no password, username or token goes into it (tested).
- Client package: `ApiError` gained `bodyCode` (the top-level `code` next to a string `error`) and reads `retryAfterSeconds` into the existing
  `retryAfter` (the `Retry-After` header still wins). `ApiError.code` keeps its old value for every other caller; only `grantApproval`
  re-exposes `bodyCode` as `M1PosApiError.code`. New getter `M1PosApiError.retryAfterSeconds`.
- No Drift, schema, `*.g.dart`, `build_runner`, pubspec, `mobile_admin/**`, frozen screens or FROZEN_KEEP files. No Postgres of any kind was contacted (all tests are SQLite in memory).
- Line endings: the working copies of the touched files were CRLF while the index is LF; they were written back as LF (as the index) and new files are LF. `numstat` equals my changes only.

## 3. Normal and exceptional cases

- Open shift: empty / `abc` (blocked by the formatter) / `-5` (set past the formatter) -> message, no request; `0` -> sends 0; `32.5` -> 32.5; `٣٢٫٥` -> 32.5; letters refused.
- Approval: each of the 8 codes has its own message; 429 with 840 s -> "14 دقيقة" / "14 minutes"; 61 s -> 2 minutes; 429 without the field -> "بعد قليل"; unknown code -> old generic text;
  legacy `{"error":"self_approval"}` (no `code`) still maps; network failure -> "office required".
- Lock: after 5 wrong passwords even the right password is refused with 429 and `retryAfterSeconds` in 840..900 on the wire; 4 more refused calls add no audit line; a second lock (after `recordSuccess`) adds one.
- Receipt: `الف-T1-POS-1` rendered under an LTR `Directionality` in an RTL page, the title isolates it, the clipboard receives the original string; numbers without RTL letters (`INV-77`) are not touched at all
  (existing receipt tests match the title text exactly).

## 4. Test results (commands and numbers)

Fail-first (mutations, SHA-256 verified on restore):
- generic single message restored in `approvalErrorMessage` -> `pos_manager_approval_messages_test.dart`: +2 -13 FAIL; restored (sha `DD07C393...D64`).
- `retryAfterSeconds` removed from the server -> `approval_lockout_both_ends_test.dart`: +7 -1 FAIL; restored (sha `99E2BA75...134`).
- silent `return` in `_open` -> `shift_open_validation_test.dart`: +5 -3 FAIL; plain `Text` for the number -> `invoice_number_display_test.dart`: +2 -1 FAIL; both restored (hash equal).

Runs (all via `D:\qa\tools\flutter_serial.ps1`):
- `mobile_pos`: `flutter test --no-pub` -> **+466 ~3 All passed** (was 440 + 3 skipped; +26 new: approval messages 15, shift open 8, invoice display 3).
- `packages/picpos_api_client`: `dart test` on every file except `test/e2e/manage_client_e2e_test.dart` -> **+313 ~1 passed**; new file `m1_pos_approval_error_test.dart` +4 passed (317 total). The e2e file
  (real cloud server subprocess + Postgres via `dart run` in `server/`) died at start with "e2e server exited 254" in this lane (no resolved `server/` packages); it was NOT run, so the 321 baseline (which includes its 8 tests) is not reproduced in full.
- Root server tests (`flutter test --no-pub` on `api_auth_throttle`, `four_eyes_approval_host`, `approval_lockout_both_ends` (new, 8), `m1_pos_shift_*` (3), `m1_pos_sale_contract`, `m1_pos_holds_contract`,
  `go_blockers_manager_approval_lifetime`, `m1_pos_shift_routes`, `manager_approval_scope`, `server_login_throttle_persistence`, `approval_proof_carrier`, `manager_approval_flow`, `go_blockers_password_kdf`, `auth_change_password_handler`) -> **+117 passed**.
  Not run: `test/integration_pg/m1_pos_shift_operations_pg_test.dart` (Postgres).
- `test/security` + `test/unit/permission_audit_invariants_test.dart` + `test/unit/presentation_db_import_guard_test.dart` -> **+202 passed**.
- `test/structural` (once, last) -> **+1222 ~7 passed** (includes `file_size_ratchet`; no ceiling raised).
- `dart analyze`: `mobile_pos` 0 issues; `packages/picpos_api_client` 0 issues; root `lib/services/api` + the new root test 0 issues (I did not analyze the whole root tree).
- `dart run tool/gen_assistant_kb.dart --check` -> exit 0.
- `verify_delivery.ps1 -Repo D:\PICPOS-lanes\conF -Base d6dbf7c6 -FrozenFile ...` -> **FAIL=0 WARN=1** (the warning: two dart/flutter processes belong to other lanes; I did not touch them).
- `git -c core.autocrlf=false diff --ignore-cr-at-eol --numstat HEAD`: 9 modified files, 218 insertions, 31 deletions, nothing outside the task.

## 5. Impact on the rest of the system and old phones

- New phone + old office: a locked 429 without the field shows "بعد قليل"; codes arrive as before (`code` is still sent by the old server, so the specific messages work too).
- Old phone + new office: the extra JSON field is ignored; status and `code` are the same; the old phone still shows its generic text.
- `ApiError.code` for non-approval calls is byte-for-byte as before (tested), so no other screen changes.
- The variance-approval dialog (`shift_variance_approval_dialog.dart`) still shows the generic text and the old labels ("كلمة مرور المدير / PIN"): it was out of the named file; it can reuse `approvalErrorMessage` later.
- Print paths (thermal/PDF receipt) still print the raw number; only the on-screen receipt and returns list are isolated.
- Assistant KB cards that may need updating (not touched; `signoffs.json` untouched): `concept.manager_approval`, `msg.no_open_shift`, `msg.shift_variance`, `msg.shift_other_device`, `concept.approval_workflow`.

### Suggestion only (security decision stays with the owner)
The requester key `approval:requester:<id>` locks the WHOLE cashier (every approver, even a correct manager) after 5 wrong approver passwords, and the manager-name key lets anyone who knows a manager's username lock that manager's approvals.
Consider (a) not counting bad approver credentials against the requester key (or keying it on requester+approver), keeping the per-approver key, and (b) a shorter lock for the requester key. Nothing was changed.

## What was NOT verified
No real phone, no visual/screenshot check of RTL rendering (only widget-tree assertions on `Directionality` and strings), no Postgres or cloud e2e, no whole-root `dart analyze`.