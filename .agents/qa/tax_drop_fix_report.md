# Tax drop by a direct LAN request — fix report

Tree: `D:\PICPOS-lanes\fix-tax` (branch `lane/fix-tax`, base `742f08c3`). Nothing committed.
Status: implemented and verified as listed under Verification.

## What changed and where
- New `lib/services/api/server_sale_tax_guard.dart` (`enforceSaleTaxPolicy`, takes the parsed `SalesInvoiceItemsCompanion` lines so it sees exactly the stored `taxRate`).
- `lib/services/api/api_sales_handler.dart` (+1 import, 3 lines): `postSale` (`POST /api/sales`) chains it after `enforceSalePriceDiscountPolicy` (`?? await enforceSaleTaxPolicy(...)`), before `_verifySaleTotals`, so a zeroed rate is a 403, not a consistent recomputation. Handler LF size 77258 B <= ratchet baseline 77276 (the first version grew it and failed `file_size_ratchet_test`; moved out).
- `lib/services/api/server_return_exchange_guard.dart`: `enforceExchangePolicy` now also runs it on the replacement SALE leg (return legs excluded).
- `/api/m1/pos/sales` has no separate call: it delegates to `_sales.postSale` with the session user, so it goes through the same guard (tested via the M1 contract tests staying green; no new HTTP-level rejection test for M1 — see "Not verified"). Its `dryRun` preview is not guarded (writes nothing).
- Tests: `test/integration/api_sale_tax_toggle_guard_test.dart` (rewritten, decisive case no longer `skip`, 12 cases), new `test/integration/api_exchange_tax_toggle_guard_test.dart` (5 cases).
## Rule per sale line
1. Sent rate = `taxRate` of the line (absent / non-numeric = 0, exactly what `computeServerInvoiceMath` reads).
2. Expected rates (source: `effectiveItemTaxRate`, `lib/core/tax/effective_item_tax_rate.dart`, the one rule the desktop POS, sales-invoice form, quotations and purchases share): exempt flag (`products.tax_exempt`) → 0; else `Products.taxRate` if > 0; else the company default `pos_default_tax_rate` (via `serverDefaultTaxPercent`, fallback 16). There was no single explicit "expected rate" function, so this is the function the UI calls.
   - Additionally accepted: the product's own rate (exempt → 0) even when it is 0 and a company default exists. Reason: the phone cashier (`mobile_pos`, `sale_page.dart:1611`, `pos_invoice_calculator.dart:131`) sends the product rate or 0 and has no company default; rejecting that would break it and several existing tests (j13–j16, j23, sp23…).
3. Sent matches an expected rate (tolerance 0.0001, as the host's quotation/purchase rate checks) → accepted as is (an exempt item stays at 0, no permission needed).
4. Differs → needs `pos_tax_toggle` granted unconditionally (`userGrantMode == allow`, with the request branch, same as the price guard). Signed `X-Approval-Proof` for exactly `pos_tax_toggle` also stands in (as `requirePermission`).
   - Conditional grant → 403 `approval_required`. No grant → 403 `tax_override_not_allowed`. Arabic message, body `{success,error,code,message,lines}`; critical audit `sale_tax_override_rejected`.
5. (c) Ladder: a differing rate that is not in `TaxRatePolicy` (`lib/core/tax/tax_rate_policy.dart`, default 0·1·2·4·5·10·14·15·16, boot-configured from `allowed_product_tax_rates`, the same ladder `api_product_handler` enforces) → 422 `tax_rate_not_allowed`, even for the holder (negative rates included); audit `sale_tax_rate_not_allowed`. A rate equal to the product's own is not ladder-checked (it is the stored product rate).

## Returns
`saleType == 'return'` is skipped in `postSale`; `POST /api/sales/return` (line ~603) and the exchange RETURN legs (`_parseExchangeItems`, ~988) are not guarded: they carry the original invoice's rate, which can differ from today's. The exchange SALE leg is a new sale and is guarded (it also had no totals check at all). Mixed baskets (return lines inside a sale) are not distinguished by the host and are covered by the sale rule.

## Who is affected
Any client that sends a line rate different from the product's (or exempt/company-default) rate without an unconditional `pos_tax_toggle` is now refused with 403: a sales-only user using the invoice-form per-line tax override through the host (mirror/branch devices that forward it), scripts, and clients that omit `taxRate` for a taxed product (absent = 0). Admin (system role) is unaffected on non-critical codes. Phone cashier, admin app, web and mirror devices that send the product rate are unaffected.

## Not done / limits
- Quotations, sales orders, held orders (`api_data_documents.dart` ~398/505, `server_document_totals`) take `taxRate` too but are not sale invoices; untouched (quotation rule "0 = no VAT" remains).
- Product with rate 0, non-exempt and a company default > 0: a client sending 0 is accepted (phone compatibility), whereas the desktop would apply the default. The hole stays open for that product class only.
- The desktop sales-invoice form owner exception and the local sales repository were not touched.
- No `dart format` on old files; no new permission codes, grants, schema, dependencies.

## Verification (what was actually run)
- Tax tests via `run_full_gate.ps1 -Target`: `api_sale_tax_toggle_guard_test.dart` 12/12 pass, `api_exchange_tax_toggle_guard_test.dart` 5/5 pass.
- Fail-first / mutation (each restored byte-for-byte; SHA-256 matched after restore; handler `0AE91D2F…B6B4`, guard `BF254A28…E960` before the refactor / exchange guard `3C0DD177…5551`):
  - guard call removed from `postSale` (old behaviour): 6 of 12 fail, including the decisive 403 case;
  - match condition forced false: 3 fail; permission forced true: 5 fail; conditional counted as granted: 1 fails (`approval_required`);
  - (after moving the call sites) postSale call removed: 6 fail; exchange call removed: 1 fails.
  The very first fail-first attempt did not actually swap the file (encoding error) and was discarded.
- Existing sales-handler tests, each via gate `-Target`, all exit 0: sp23_api_sales, api_sale_price_discount_guard, api_return_exchange_price_guard, api_return_concurrency, api_sales_client_timestamp, sales_void_blocked_by_return_api, m1_pos_line_discount_contract, m1_pos_sale_contract, server_sale_cost, sc_n_api_sale, older_client_200_compat, api_sale_integrity, api_sales_concurrent_resend, api_sales_handler_perm_gates, j10/j13/j14/j15/j16/j23 http_e2e, and e2e_fleet/f02. After the refactor, re-run green: sp23, price_discount guard, return_exchange_price_guard, both m1 contract tests, older_client_200, api_sale_integrity, j13, server_sale_cost, perm_gates.
- `test/structural` whole: first run had 1 failure (`file_size_ratchet`, handler grew); after the refactor exit 0.
- `dart analyze lib`: 0 errors (4 pre-existing infos in files I did not touch). `dart analyze test`: 0 errors (336 infos, pre-existing style).
- `verify_delivery.ps1` without `-Fix`: first run FAIL=2 (CRLF flips on my 2 modified lib files); converted my 6 files to LF by hand; second run FAIL=0, WARN=1 (other dart processes running, not mine).

## Not verified / limits
- Not run: other sales tests from the broad grep list beyond those above (e.g. qa_e2e/p0c_*, defects_batch2, return loyalty, e2e_fleet f07/f09, `integration/*` idempotency/scope tests); PG suites; full `test/` (not allowed). The loop was cut when time ran short.
- No HTTP-level test that a non-admin phone user is refused on `/api/m1/pos/sales` (the path is a pure delegate).
- Ladder is `TaxRatePolicy.activeRates` (boot-configured static); a host started without the setting uses the default ladder.
- Accepted-override events are not audited (only refusals).