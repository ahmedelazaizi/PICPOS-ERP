# CON-AR report

## Changes (tree D:\PICPOS-lanes\conAR, nothing committed)
- NEW lib/services/returns/return_refund_payout_service.dart: ReturnRefundPayoutService.pay / payablesForCustomer. One transaction: payment row (category sales_return_payout, voucher SRET-N, global_id 'sret-payout-<origGid>-<SRET-N>'), journal Dr customer AR sub-account (1121 / 1121-CASH) / Cr drawer cash account, party balance +amount. Rules: strict gate userHasUnconditionalPermission(treasuryPaymentsCreate) (existing code; candidate for a dedicated payout code), open shift via resolveOpenShiftForDrawer, drawer safe from the payer's own shift, amount <= due-unpaid AND <= customer credit, explicit ReturnPayoutAlreadyPaidException on the 2nd attempt (note: one payout per SRET-N ever, a partial payout closes it).
- NEW lib/presentation/sales_returns_picpos/widgets/return_payout_dialog.dart (ReturnPayoutDialog, confirm "صرف X من صندوق الدرج؟", errors via AppErrorHandler).
- sales_returns_picpos_drafts.dart: choice dialog: "اعتماد وصرف نقدي الآن" (only with open shift, explicit confirm) / "اعتماد كمستحق للعميل" (refundMode deferred, no shift). Deferred hidden for invoices without customer.
- assets/i18n/en.json (+14 keys). Tests: test/integration/return_refund_payout_test.dart (7), test/widget/return_approval_options_test.dart (3), picpos_returns_form_redesign_c2_test.dart adapted (extra dialog).
- Deviation (accepted): lib/domain/repositories/returns_repository.dart gained refundMode (default immediate). Implementors: only ReturnsRepositoryImpl (already has it) and GuardedReturnsRepository (extends, no override); no fakes in lib/test other than mine; analyze lib + broad suite clean.

## Verification (all actually run)
- Payout SQLite tests 7/7; widget tests 3/3; c2 test passes inside the broad run.
- Mutations (FileHash256, restored hashes equal original 2B4146EE...1389): M1 drop due cap -> killed (hash 91271623...); M2 drop duplicate prevention (non-deterministic global_id) -> killed (73D3E148...); M3 payout in default safe instead of the payer's drawer -> killed (CF0B6CF4...).
- Broad suites (134 files matching return|exchange|cap|admin_command|remote_command|draft|payout, excl. edit_reversal_live_path/pg_test/http_e2e): +985 ~22 all passed.
- dart analyze lib: 0 error lines. Touched test files: no issues. gen_assistant_kb --check: exit 0.
- verify_delivery (no -Fix): FAIL=0 WARN=1 (other lanes' dart processes running).
- test/security + test/structural together: 4 failures in first_user_credentials_delivery_test / pos_device_pairing_test (password-hash timeouts under load); rerun alone: passed (22/22).

## Not done / needs other lanes
- Entry point for ReturnPayoutDialog: the screen library (sales_returns_picpos_screen.dart / records screen, conAQ) must import widgets/return_payout_dialog.dart and add a button (part files cannot import); a provider for ReturnRefundPayoutService is also needed (data/providers, conAQ).
- "Pay now" availability uses the user's own open shift (getCurrentOpenShift), stricter than the service's drawer-level check.
- Figures-masking: confirm text shows the amount only when the user may see figures.
- Not implemented (alternatives): settle against a debt invoice; keep as customer credit.
- Not run: PostgreSQL; client-mode (server) payout path.
- Cash balance sufficiency in the safe is not checked (same as existing refund path).
