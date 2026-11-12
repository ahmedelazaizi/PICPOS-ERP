# Why a bound template is not used at print time — read-only investigation

Branch `feat/invoice-designer-phase1-20261108`, HEAD `9e3b8a2e`. I read code only: no source was edited, no tests were run.
Working-tree context: `template_resolution_picpos_screen.dart` and `printer_template_binding_dialog.dart` already have uncommitted changes from someone else, plus untracked `searchable_template_picker.dart` and `resolution_back_navigation.dart`. Proposed UX edits touch those files, so whoever implements them must build on those changes.

---

## 0. TL;DR — most likely cause

**The binding is resolved correctly. The print path then intentionally swaps it out for an A4 template, because the printer is named "Microsoft Print to PDF".**

1. The resolver picks the owner's template. For `sales_invoice` the binding `(branch=*, printer=*, locale=ar)` matches level 3 ([template_resolver.dart:316-320](<../../lib/services/printing/template_resolver.dart#L316-L320>)). The screen and the printer agree up to here.
2. `printWithTemplate` then classifies the output target ([templated_invoice_service.dart:293-304](<../../lib/services/templated_invoice_service.dart#L293-L304>)). `classifyPrintTarget` checks the printer **name** first: the regex `_sheetPrinter` contains `pdf` ([print_target.dart:67-76](<../../lib/services/printing/print_target.dart#L67-L76>)), and the name check runs **before** the registered 80mm width ([print_target.dart:124-130](<../../lib/services/printing/print_target.dart#L124-L130>)). The result is `PrintTarget.sheet(297, known: true)`, even though the printer is registered at 80.0mm. This is deliberate and pinned by a test: `'Microsoft Print To PDF is a sheet even when registered as 80mm'` ([print_target_resolver_test.dart:37-47](<../../test/unit/print_target_resolver_test.dart#L37-L47>)).
3. `preferSheetTemplate` runs next ([templated_invoice_service.dart:305-309](<../../lib/services/templated_invoice_service.dart#L305-L309>), [template_output_route.dart:72-125](<../../lib/services/templated_invoice_service/template_output_route.dart#L72-L125>)). If the target is a known sheet, the template is ≤ `narrowPaperMm`, and the template's **own** `templateCategory` is one of `invoice, purchase, sales_return, purchase_return, party_statement` (:17-23), it **replaces the bound template** with an *active* A4 template (width 190–230) of the same category. The choice order is:
   - the "family" name (`80mm`/`58mm` → `A4`),
   - else the `isDefault` A4 template,
   - else the lowest id (:85-99).
4. The owner's bound templates hit this rule:
   - **"فاتورة بيع — عصري بشريط لوني 80mm"** is `type: thermal`, `templateCategory: invoice`, `paperWidth: 80` ([ready_80mm_sales_modern.json:5-9](<../../assets/invoice_templates/ready/80mm/ready_80mm_sales_modern.json#L5-L9>)). It is swapped for "فاتورة بيع — عصري بشريط لوني A4" if that design is installed (it is `autoInstall: false`, [index.json:19-31](<../../assets/invoice_templates/ready/index.json#L19-L31>)). Otherwise it goes to the **default A4 invoice**, i.e. "the basic one" (`ready_a4_sales_classic`, `autoInstall: true`, or the seeded `a4_commercial`/`a4_professional`).
   - **"إيصال مرتجع مبيعات" (58mm)** has category `sales_return`. Its name has no `80mm`/`58mm`, so there's no family match, and it is swapped for the default or first active A4 `sales_return` template (`a4_sales_return.json` → `"templateCategory": "sales_return"`).
   - **sales_receipt (POS)**: the ready catalog contains **no** `category: receipt` design (`index.json` has no `"category": "receipt"`). So if the owner bound a ready 80mm "فاتورة بيع …" design to «إيصال بيع», its category is `invoice` and it **is swapped too**. Only a template whose category is `receipt` (e.g. the seeded "فاتورة حرارية …") is kept on a PDF printer ([print_target_resolver_test.dart:328-335](<../../test/unit/print_target_resolver_test.dart#L328-L335>)).
5. Nothing tells the user. The swap only writes a `PRINT` line to the diagnostic log (`roll template "…" swapped for A4 "…"`, [template_output_route.dart:112-118](<../../lib/services/templated_invoice_service/template_output_route.dart#L112-L118>)). The routing screen computes «القالب المحسوم» from `TemplateResolver.resolve` alone ([print_resolution_providers.dart:137-150](<../../lib/data/providers/print_resolution_providers.dart#L137-L150>)) and never models the swap. So the screen says «رابطة صريحة → عصري 80mm» while the PDF shows the A4 default.

So the owner's complaint matches the code exactly: on Microsoft Print to PDF, a thermal template bound to sales_invoice, sales_return, or (with an invoice-category design) sales_receipt is replaced by an A4 template. On a real 80mm thermal printer, whose name matches neither regex and is registered at 80mm (→ `roll`), the bound template **would** print.

**How to confirm on the owner's machine:** open the diagnostic log `Documents/<Brand.dbPrefix>_login_log[_mode].txt` ([diagnostic_logger.dart:26-42](<../../lib/core/logging/diagnostic_logger.dart#L26-L42>)) and look for `PRINT` lines:
- `resolve level=3 template=<his id> type=sales_invoice …` confirms the binding matched;
- `output target=sheet(297mm known=true: sheet-class printer name …)` confirms the PDF printer was classed as an A4 sheet;
- `roll template "فاتورة بيع — عصري بشريط لوني 80mm" swapped for A4 "…"` confirms the swap;
- `renderer=TemplatedInvoiceService … template="<A4 name>" paper=210.0mm` confirms what was actually printed.

---

## 1. The resolution machinery (shared by every entry point)

| Piece | Behaviour | Evidence |
|---|---|---|
| Binding table | Unique on `(document_type, branch_id, printer_id, locale)`. `null` means "any". Activating a binding deletes conflicting rows. | [template_binding_dao.dart:59-135](<../../lib/data/database/daos/template_binding_dao.dart#L59-L135>) |
| Width guard at bind time | `activateBinding` rejects a template wider than the printer. 80 on 80 passes. | :70-85 |
| Chain (7 levels) | L1 doc+branch+printer+lang · L2 doc+branch+lang · L3 doc+lang · L4 doc · L5 quick-sale slider (`pos_receipt_template`, **sales_receipt only**) · L6 `isDefault` by (type, category) · L7 built-in. Ties within a level go to the highest `priority`. | [template_resolver.dart:234-325](<../../lib/services/printing/template_resolver.dart#L234-L325>), [template_binding_dao.dart:236-237](<../../lib/data/database/daos/template_binding_dao.dart#L236-L237>) |
| Exact document type | `mine = bindings.where(documentType == requested)`. There is **no** fallback from `sales_receipt` to `sales_invoice` or the other way. | template_resolver.dart:244 |
| Branch | L1 compares `b.branchId == branchId`. **No caller passes `branchId`** (all pass null), so any binding with a specific branch can never match L1/L2. Bindings scoped to a branch are effectively dead. | printing_service.dart:252-266 (comment says so); every `printWithTemplate` caller |
| Printer | L1 needs `b.printerId == printerId`, the exact DB id. POS uses `getActivePrinterByPurpose('pos_receipt')`, which takes the first active row with `limit(1)` and **no order** ([printer_dao.dart:26-31](<../../lib/data/database/daos/printer_dao.dart#L26-L31>)). A binding on a different pos_receipt printer then loses L1 at random. | printing_service.dart:399 |
| Language | Locale comes from the `invoice_language` setting (`ar` unless `en`). An `ar`-only binding (L3) misses when the setting is `en`. | printing_service.dart:349-354, 377-382 |
| isActive / draft | **Not checked during resolution.** `getTemplateWithData` reads by id with no `isActive` filter ([invoice_template_dao.dart:276-288](<../../lib/data/database/daos/invoice_template_dao.dart#L276-L288>)). An inactive or draft bound template is still printed. Only the **swap candidates** come from `getActiveTemplates()` (template_output_route.dart:86). So drafts are *not* the cause. | — |
| Type check | `resolveBound` **throws** `TemplatePrintException('نوع القالب المحدد لا يطابق نوع الطباعة')` when the bound template's `type` ≠ the type the caller requested. This is a visible error, not a silent fallback. | [template_resolution.dart:46-50](<../../lib/services/templated_invoice_service/template_resolution.dart#L46-L50>) |
| Category | Only L6 and the swap use category. L1–L4 ignore it, so a template of any category bound to doc X wins L1–L4. | template_resolver.dart:249-270 |
| Binding `copies` / `directPrint` | **Shown, never used.** They reach `TemplateResolution` and the routing screen ([resolution_chain_panel.dart:67-75](<../../lib/presentation/template_resolution_picpos/widgets/resolution_chain_panel.dart#L67-L75>)), but no print path reads `resolution.copies` or `resolution.directPrint` (grep in `lib/services` finds none). `printReceipt` and `printSalesInvoiceDocument` hard-code `directPrint: true`; the A4 paths use the default `false` (dialog). The screen's «الطباعة المباشرة: معطّلة» therefore has no effect. | printing_service.dart:278, 438; invoice_generator.dart:215-240 |
| Printer matching | With `directPrint`, the DB printer is matched to a Windows queue by exact name, then partial name, then `port` ([printer_resolver.dart:112-155](<../../lib/services/printer_resolver.dart#L112-L155>)). If nothing matches → `printer == null` → print dialog. The **profile name** still goes to `classifyPrintTarget` (template_output_route.dart:49-56), so a profile named "…PDF…" is still a known sheet. | — |
| Output target + swap | See §0. This is the step that discards the binding. | print_target.dart:116-165; template_output_route.dart:72-125 |

---

## 2. Every print entry point

Legend: **Doc/cat/type** = values passed to resolution. "PDF" = what happens on «Microsoft Print to PDF» with the owner's bindings.

| # | Entry point (UI → service) | Doc / cat / type | Printer id | What happens with owner's setup |
|---|---|---|---|---|
| 1 | Classic POS save+print — [pos_main_operations.dart:969-971](<../../lib/presentation/pos/screens/pos_main_operations.dart#L969-L971>) → `posController.printInvoice` ([pos_controller.dart:236-237](<../../lib/presentation/pos/providers/pos_controller.dart#L236-L237>)) → `printReceipt` | `sales_receipt` / `receipt` / `thermal` ([printing_service.dart:399-441](<../../lib/services/printing_service.dart#L399-L441>)) | first active `pos_receipt` | Uses the **sales_receipt** binding, never sales_invoice. With a ready 80mm "فاتورة بيع" (category invoice) it is swapped on PDF. With a receipt-category template it is kept. If the bound template's type ≠ `thermal` → TemplatePrintException. |
| 2 | PicPOS checkout — [picpos_pos_checkout.dart:390-415](<../../lib/presentation/pos_picpos/screens/picpos_pos_checkout.dart#L390-L415>) → [picpos_pos_checkout_support.dart:87-89](<../../lib/presentation/pos_picpos/screens/picpos_pos_checkout_support.dart#L87-L89>) → `printReceipt` × `quickSaleReceiptCopies` | same as 1 | same | Same as 1. Copies come from the quick-sale policy, not the binding. |
| 3 | PicPOS return without invoice — [picpos_pos_no_invoice_return.dart:291-301](<../../lib/presentation/pos_picpos/screens/picpos_pos_no_invoice_return.dart#L291-L301>) → `printReceipt` | **`sales_receipt`** (not `sales_return`) | same | The «مرتجع مبيعات» binding is **ignored**. The return prints with the sales_receipt template. |
| 4 | Classic POS previous invoices / reprint — [pos_previous_invoices_dialog.dart:421](<../../lib/presentation/pos/widgets/pos_previous_invoices_dialog.dart#L421>), :548 → [pos_main_print_ops.dart:58-60](<../../lib/presentation/pos/screens/pos_main_print_ops.dart#L58-L60>) → `printReceipt` | `sales_receipt` | same | Same as 1. A reprinted return also uses sales_receipt. |
| 5 | PicPOS last-invoice reprint — [picpos_last_invoice_dialog.dart:149](<../../lib/presentation/pos_picpos/widgets/picpos_last_invoice_dialog.dart#L149>), :180-189 → `printReceipt` | `sales_receipt` | same | Same as 1. |
| 6 | PicPOS invoices dialog reprint — [picpos_pos_invoice_actions.dart:240-253](<../../lib/presentation/pos_picpos/screens/picpos_pos_invoice_actions.dart#L240-L253>) → `printReceipt` | `sales_receipt` | same | Same as 1. |
| 7 | Sales invoice details/list «طباعة الفاتورة» — [sales_invoice_actions.dart:82-88](<../../lib/presentation/sales_invoices_picpos/screens/sales_invoice_actions.dart#L82-L88>) (via [sales_invoice_dialogs.dart:225](<../../lib/presentation/sales_invoices_picpos/screens/sales_invoice_dialogs.dart#L225>)); legacy [widgets/sales_invoices/sales_invoice_dialogs.dart:166-171](<../../lib/presentation/screens/widgets/sales_invoices/sales_invoice_dialogs.dart#L166-L171>) → `printSalesInvoiceDocument` | `sales_invoice` / `invoice` for the bound lookup ([printing_service.dart:255-266](<../../lib/services/printing_service.dart#L255-L266>)), then `printWithTemplate(type: bound.type, category: bound.templateCategory)` (:271-278) | `resolveDocumentPrinterId` → bound printer, else the pos_receipt printer ([document_print_route.dart:29-61](<../../lib/services/printing/document_print_route.dart#L29-L61>)) | **This is the path that honours the sales_invoice binding**, and the owner's template is resolved. Fit check 80 vs 80 passes (document_print_route.dart:89-94). **On PDF it is swapped to A4 by `preferSheetTemplate` → the reported symptom.** A return invoice is diverted to `printReceipt` (sales_receipt) at :249, **not** sales_return. With no binding at all → `printReceipt` (:268). |
| 8 | Sales invoice save-and-print — [sales_invoice_save_edit.dart:315-318](<../../lib/presentation/sales_invoices_picpos/screens/sales_invoice_save_edit.dart#L315-L318>); legacy [sales_invoice_save_edit.dart:282-285](<../../lib/presentation/screens/widgets/sales_invoices/sales_invoice_save_edit.dart#L282-L285>) → `printSalesInvoiceA4` → `InvoiceGenerator.printSalesInvoice` | `sales_invoice` / `invoice` / **`a4` hard-coded** ([invoice_generator.dart:203-240](<../../lib/services/invoice_generator.dart#L203-L240>)) | `pos_receipt` printer (not `resolveDocumentPrinterId`) | Binding resolved at L3 → template type `thermal` ≠ `a4` → **TemplatePrintException «نوع القالب المحدد لا يطابق نوع الطباعة»**, raised from the `hasDefaultTemplate` gate (not in a try). The user sees an error, or a fallback if a caller swallows it. A thermal template bound to sales_invoice is unusable here. |
| 9 | Party statement → invoice print — [party_statement_dialogs.dart:289-290](<../../lib/presentation/screens/party_statement/party_statement_dialogs.dart#L289-L290>) → `printSalesInvoiceA4` | as 8 | as 8 | as 8 |
| 10 | Sales report per-invoice — [sales_report_screen.dart:1113](<../../lib/presentation/screens/reports/sales_report_screen.dart#L1113>), :1133-1157 → `InvoiceGenerator.printSalesInvoice(db:)` directly | as 8 | as 8 | as 8, and no audit log. |
| 11 | Quotation — [quotations_tab.dart:184-205](<../../lib/presentation/screens/quotations/quotations_tab.dart#L184-L205>) → `InvoiceGenerator.printSalesInvoice(title:'عرض سعر')` | **`sales_invoice`** / `invoice` / `a4` | pos_receipt | The `quotation` row on the screen is never consulted. It inherits the sales_invoice binding (→ type error as in 8). `title` only reaches the fixed fallback. |
| 12 | Table proforma — [table_operations.dart:632](<../../lib/presentation/screens/tables/table_operations.dart#L632>) → `InvoiceGenerator.printThermalReceipt` | none (fixed generator) | — | Bypasses templates entirely. |
| 13 | Sales returns — [sales_returns_picpos_logic.dart:300](<../../lib/presentation/sales_returns_picpos/screens/sales_returns_picpos_logic.dart#L300>), [return_logic.dart:271](<../../lib/presentation/screens/sales_returns/return_logic.dart#L271>), posted reprint [posted_sales_return_print.dart:104](<../../lib/services/printing/posted_sales_return_print.dart#L104>) → `printSalesReturnReceipt` | `sales_return` / `sales_return` / `thermal` ([invoice_generator.dart:301-345](<../../lib/services/invoice_generator.dart#L301-L345>)) | `resolveDocumentPrinterId('sales_return')` | Binding honoured. **On PDF, swapped for the A4 sales_return template** (category `sales_return` is in the swap set). The `_printReturnReceipt` branch with no original invoice was not read. |
| 14 | Purchases / purchase returns — [purchases_picpos_crud.dart:552](<../../lib/presentation/purchases_picpos/screens/purchases_picpos_crud.dart#L552>), [purchase_invoice_crud.dart:227](<../../lib/presentation/screens/purchase_invoices/purchase_invoice_crud.dart#L227>), [purchases_picpos_details.dart:152](<../../lib/presentation/purchases_picpos/screens/purchases_picpos_details.dart#L152>), [purchase_returns_picpos_logic.dart:227](<../../lib/presentation/purchase_returns_picpos/screens/purchase_returns_picpos_logic.dart#L227>)/:305 → `InvoiceGenerator.printPurchaseInvoice` | `purchase_invoice`/`purchase` or `purchase_return`/`purchase_return`, type `a4` ([invoice_generator.dart:401-437](<../../lib/services/invoice_generator.dart#L401-L437>)) | pos_receipt (no `resolveDocumentPrinterId`) | Owner has no binding here → L6 default A4 → as designed. A thermal binding would give a type error as in 8. `printPurchaseInvoiceA4` never passes `isReturn` (printing_service.dart:198-217). |
| 15 | Kitchen — [kitchen_service.dart:99](<../../lib/services/kitchen_service.dart#L99>), [held_orders_dialog.dart:157](<../../lib/presentation/pos/widgets/held_orders_dialog.dart#L157>), [cart_controller.dart:1372](<../../lib/presentation/pos/providers/cart_controller.dart#L1372>), [table_order_dialogs.dart:486](<../../lib/presentation/screens/tables/table_order_dialogs.dart#L486>) → `printWorkOrderReceipt` | `kitchen_order` / `kitchen` / `kitchen`; the **gate passes no category** ([invoice_generator.dart:479-515](<../../lib/services/invoice_generator.dart#L479-L515>)) | caller's id; gate infers none, print infers the `kitchen` printer | The gate and the print can resolve with different printer ids, so a binding to one printer can pass one check and fail the other. |
| 16 | Shift closing — [pos_closing_controller.dart:761](<../../lib/presentation/pos/providers/pos_closing_controller.dart#L761>), [picpos_past_shifts_panel.dart:229](<../../lib/presentation/shift_close_picpos/widgets/picpos_past_shifts_panel.dart#L229>) → [shift_closing_print.dart:34-52](<../../lib/services/printing/shift_closing_print.dart#L34-L52>) | `shift_closing` / `shift_closing` | pos_receipt | `catch (e)` at :76 also swallows TemplatePrintException → **silent fallback to the fixed generator** (unlike the other paths). |
| 17 | Party statements — [party_statement_export_picpos.dart:80](<../../lib/presentation/party_statement_picpos/screens/party_statement_export_picpos.dart#L80>), [party_statement_dialogs.dart:367](<../../lib/presentation/screens/party_statement/party_statement_dialogs.dart#L367>) → `printPartyStatement` | `party_statement` / `party_statement` / `statement`, no gate ([invoice_generator.dart:588-613](<../../lib/services/invoice_generator.dart#L588-L613>)) | pos_receipt | No binding and no default → `printWithTemplate` throws «لا يوجد قالب صالح…» (templated_invoice_service.dart:283-288). The fixed generator only runs for other errors, which contradicts the doc comment at template_resolver.dart:174-176. |
| 18 | Report | none — `ReportPdfGenerator` only | — | Not wired, as the screen says («يسقط على التصميم المدمج»). |
| 19 | Phone / mobile cashier | — | — | **No phone printing path exists** (no `esc_pos`/`blue_thermal`/`sunmi`/`bluetooth` printing in `lib`). Searches for "mobile"/"phone" were not exhaustive. |

### sales_receipt ↔ sales_invoice fallback?
**There is none, in either direction** (template_resolver.dart:244). Every POS button (#1–#6) asks for `sales_receipt`; only the invoice-screen button (#7) asks for `sales_invoice`. **It should not be added** as an implicit chain level. A POS receipt and a sales (tax) invoice are different documents, and an implicit fallback would silently change the printout for everyone who bound only `sales_invoice` to an A4 printer. That is exactly the regression [document_print_route.dart:3-15](<../../lib/services/printing/document_print_route.dart#L3-L15>) documents. Instead, make the routing screen say which buttons use each document type (fix U1). Optionally add an explicit «استخدم قالب فاتورة المبيعات لإيصال البيع» action that writes a real `sales_receipt` binding.

### Ruled out / secondary
- **Width mismatch 80 vs printer**: the owner's printer is registered at 80 → `checkPaperFit` OK (document_print_route.dart:89-94). Not the cause. On PDF the width is overridden by the name anyway.
- **Draft / is_active**: not checked during resolution (see §1), so not the cause.
- **Language**: owner's bindings are `ar` (level 3 shown as MATCHED). The cause only if `invoice_language = en`.
- **`directPrint` binding flag**: ignored by every print path (§1). Cosmetic, but misleading on the screen.
- **Quick-sale slider (L5)**: only used when sales_receipt has no L1–L4 binding. The owner has an explicit binding, so it doesn't apply.

---

## 3. Proposed fixes (smallest correct changes)

### F1 — Respect an explicit binding over the roll→sheet swap (core fix)
`preferSheetTemplate` should swap only templates that came from **non-explicit** levels (L5–L7). An explicit binding (L1–L4) means "print this design", and on a sheet printer the roll is already paginated safely (print_target.dart:9-10).
- [template_resolution.dart:19-71](<../../lib/services/templated_invoice_service/template_resolution.dart#L19-L71>): have `resolveBound` return the resolution level with the data (e.g. a record `(data, level)`). Thread it through `_resolveTemplate` (:73-121) into `printWithTemplate`.
- [templated_invoice_service.dart:305-309](<../../lib/services/templated_invoice_service.dart#L305-L309>): skip `preferSheetTemplate` when `level <= 4`, and log `kept bound template on sheet target (explicit binding level N)`.
- Alternative, if the owner prefers the swap to stay: keep it for explicit bindings only when an A4 sibling of the **same design family** exists (drop the `isDefault`/first-id fallbacks at template_output_route.dart:98-99). The fallback to "the default A4" is what makes it look like "the system keeps the basic one".
- Tests: add a case next to [print_target_resolver_test.dart:253-266](<../../test/unit/print_target_resolver_test.dart#L253-L266>) ("explicit binding on a confirmed sheet keeps the bound 80mm template"). Update the existing family-swap test so it applies to non-bound levels.

### F2 — Report the swap to the user
At minimum, when a swap happens, surface it once (snackbar/toast on the calling screen, or in the print-route detail panel): «الطابعة Microsoft Print to PDF ورقُها A4؛ طُبع "<A4 name>" بدل "<bound name>"». The swap is currently visible only in the `PRINT` diagnostic log (template_output_route.dart:112-118).

### F3 — A4 callers with a thermal binding (`sales_invoice` type error)
[invoice_generator.dart:203-240](<../../lib/services/invoice_generator.dart#L203-L240>) hard-codes `type: 'a4'`, so a thermal binding throws «نوع القالب المحدد لا يطابق نوع الطباعة».
- Smallest fix: route `printSalesInvoiceA4` (printing_service.dart:121-161) through the same `boundDocumentTemplate` + `printWithTemplate(type: bound.template.type, category: bound.template.templateCategory)` pattern as `printSalesInvoiceDocument` (:255-278). Also use `resolveDocumentPrinterId` instead of `getActivePrinterByPurpose('pos_receipt')`.
- Same for quotations: give [quotations_tab.dart:184](<../../lib/presentation/screens/quotations/quotations_tab.dart#L184>) its own `documentType: 'quotation'` (and add it to `wiredDocumentTypes`, template_resolver.dart:177-186). Otherwise it silently follows the sales_invoice binding.

### F4 — Returns printed via `printReceipt` should use `sales_return`
- [printing_service.dart:249](<../../lib/services/printing_service.dart#L249>) and `printReceipt` when `saleType == 'return'` (:373): resolve `sales_return`/`sales_return` (as `printSalesReturnReceipt` does, invoice_generator.dart:301-345), not `sales_receipt`. This covers #3, #4 and #7 for returns.

### F5 — Use or hide the binding's `copies` / `directPrint`
Either have `printReceipt`/`printSalesInvoiceDocument` read `TemplateResolution.copies`/`directPrint` (expose them from `boundDocumentTemplate`, document_print_route.dart:71-95), or remove the «النسخ / الطباعة المباشرة» box from [resolution_chain_panel.dart:67-75](<../../lib/presentation/template_resolution_picpos/widgets/resolution_chain_panel.dart#L67-L75>). Showing a setting that has no effect is how the owner was misled.

### F6 — Deterministic printer and branch
- [printer_dao.dart:26-31](<../../lib/data/database/daos/printer_dao.dart#L26-L31>) `getActivePrinterByPurpose`: add an `orderBy` (e.g. `isDefault desc, id asc`) so L1 printer bindings don't flip.
- Pass the invoice's `branchId` (already in print data as `branchName`; add the id) into `printWithTemplate`/`resolveDocumentPrinterId`. Otherwise branch-scoped bindings never match.

### F7 — Minor consistency
- Kitchen gate: pass `category: 'kitchen'` and the same inferred printer as the print side (invoice_generator.dart:479-515).
- Party statement: catch `TemplatePrintException` "no template" and fall back as documented (invoice_generator.dart:588-624).
- [print_resolution_providers.dart:244-255](<../../lib/data/providers/print_resolution_providers.dart#L244-L255>): `explain()` is called **without `printerId`**, while `resolve()` at :140-149 gets `selectedPrinterId`. With a printer selected, the chain panel can show a different winner than the row. Pass `printerId: selectedPrinterId`.

### U1 — Routing screen: «يستخدمه» per document type
Add a static map next to `TemplateResolver.wiredDocumentTypes` (template_resolver.dart:177), e.g. `documentTypeCallers`, and show it as a line in the row/detail panel (`print_resolution_row.dart` + `resolution_chain_panel.dart`; the screen file has the user's uncommitted edits, so build on them):
- `sales_invoice`: «طباعة الفاتورة من تفاصيل/قائمة فواتير المبيعات» (#7). After F3, also «حفظ وطباعة» (#8), «كشف الحساب → طباعة فاتورة» (#9), «تقرير المبيعات» (#10).
- `sales_receipt`: «الدفع وطباعة الإيصال في نقطة البيع (الكلاسيكية وPicPos)؛ آخر فاتورة؛ إعادة طباعة الفواتير السابقة؛ (حالياً أيضاً مرتجع بلا فاتورة)».
- `sales_return`: «شاشة مرتجع المبيعات؛ إعادة طباعة مرتجع مرحَّل».
- `purchase_invoice` / `purchase_return`: purchases screens. `kitchen_order`: kitchen/held/table orders. `shift_closing`: shift close. `party_statement`: statement export.
- `quotation`: «حالياً يتبع قالب فاتورة المبيعات» (until F3). `report`: «غير موصول».

Guard it with the existing `print_callers_pass_document_type_test.dart` so the map can't drift from the code.

### U2 — «اختبار الحسم» (what would print for doc + printer)
A button in the detail panel that asks for a document type and a printer (and locale/branch) and runs the **real** pipeline without printing:
- `resolveTemplateFor` (chain + level) → for the selected printer, `PrinterResolver.resolveByPrinter` + `classifyPrintTarget` → `preferSheetTemplate` → type check against the caller's type.
- Shows: bound template, level, output target (`roll`/`sheet known`), **final template after swap**, and any warning («سيُستبدل بـ… لأنّ الطابعة PDF/A4»، «نوع القالب thermal لا يطابق a4 في زر حفظ وطباعة»).
- Optional: render with `printWithTemplate(debugBuildOnly: true, printTarget: target)` (templated_invoice_service.dart:236-241, 396) to preview the actual PDF.

`TemplatedInvoiceService.debugPreferSheetTemplate` (templated_invoice_service.dart:577-581) already exposes the swap. Promote it to a non-debug `previewResolution(...)` API.

---

## 4. Reproduction recipe (unit test, in-memory DB)

Modelled on [print_target_resolver_test.dart:232-266](<../../test/unit/print_target_resolver_test.dart#L232-L266>) and [invoice_list_print_template_resolution_test.dart:56-88](<../../test/unit/invoice_list_print_template_resolution_test.dart#L56-L88>). Not run.

```dart
// test/unit/bound_template_survives_pdf_printer_test.dart  (pseudocode)
test('explicit sales_invoice binding is printed on Microsoft Print to PDF', () async {
  final db = AppDatabase.forTesting();
  // library: the owner's 80mm design + the "basic" A4 default of the same category
  final bound80 = await db.importTemplateFromJson(
      await File('$kSeedDir/ready/80mm/ready_80mm_sales_modern.json').readAsString());
  final a4Default = await db.importTemplateFromJson(
      await File('$kSeedDir/ready/a4/ready_a4_sales_classic.json').readAsString());
  await db.setDefaultTemplate(a4Default);           // as autoInstall does

  final pdf = await db.insertPrinter(
      name: 'Microsoft Print to PDF', paperWidthMm: 80); // purpose pos_receipt
  await db.activateBinding(
      documentType: 'sales_invoice', templateId: bound80, locale: 'ar');

  // 1) resolver: the binding wins (level 3) — passes today
  final r = await db.resolveTemplateFor(
      documentType: 'sales_invoice', category: 'invoice',
      printerId: pdf, locale: 'ar');
  expect((r.templateId, r.level), (bound80, 3));

  // 2) boundDocumentTemplate (invoice-details button path) — passes today
  final bound = await boundDocumentTemplate(db,
      documentType: 'sales_invoice', category: 'invoice',
      printerId: pdf, locale: 'ar');
  expect(bound!.template.id, bound80);

  // 3) output target: PDF name ⇒ known A4 sheet despite 80mm profile — passes today
  final target = classifyPrintTarget(
      systemName: 'Microsoft Print to PDF', profileName: 'Microsoft Print to PDF',
      profileWidthMm: 80, templateWidthMm: 80);
  expect(target.isSheet && target.known, isTrue);

  // 4) THE BUG: the swap discards the explicit binding
  final printed = await TemplatedInvoiceService.debugPreferSheetTemplate(db, bound, target);
  expect(printed.template.id, bound80);   // FAILS today: returns a4Default (210mm)
});

test('POS receipt never consults sales_invoice binding', () async {
  // same DB, bind only sales_invoice → bound80
  final r = await db.resolveTemplateFor(
      documentType: 'sales_receipt', category: 'receipt',
      printerId: pdf, locale: 'ar', paperType: 'thermal');
  expect(r.level, isNot(lessThanOrEqualTo(4)));  // L5/L6/L7 — by design
});

test('save-and-print A4 path rejects a thermal sales_invoice binding', () async {
  expect(() => TemplatedInvoiceService.hasDefaultTemplate(db, 'a4',
          category: 'invoice', documentType: 'sales_invoice',
          printerId: pdf, locale: 'ar'),
      throwsA(isA<TemplatePrintException>()));   // «نوع القالب المحدد لا يطابق نوع الطباعة»
});
```

End-to-end variant: use `ScenarioWorld` + `PrintingServiceImpl(db, salesRepository).printSalesInvoiceDocument(id)`. Capture bytes with `PdfComputeHelper.nativeLayoutOverride` and assert the page width is 80mm, not 210mm (`probePdf`), as in invoice_list_print_template_resolution_test.dart:14-15. Note: in a test, `Printing.listPrinters()` returns no system printer, so `printer == null`. Because the **profile name** "Microsoft Print to PDF" still matches `_sheetPrinter`, the target is still a known sheet and the swap still happens.

---

## 5. Limits
- Static reading only. No tests were run and I had no access to the owner's DB. The exact template bound to `sales_receipt`, and its `templateCategory`, are not visible in the facts given, so the swap verdict for POS (#1–#6) depends on that category (invoice → swapped, receipt → kept).
- Not read: `_printReturnReceipt` (posted_sales_return_print.dart, the no-original-invoice branch), `previewSalesInvoiceA4`, and the routing screen's widget files (they have uncommitted user changes).
- `Brand.dbPrefix` value not checked, so the log file name is given in pattern form.
