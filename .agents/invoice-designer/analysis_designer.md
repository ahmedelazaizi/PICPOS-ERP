# Invoice designer / template library: analysis of the tester's complaints

Read-only analysis. No source files were changed. Scope is the on-disk working tree (2026-11-08). None of the designer, printing or template files were dirty; `git status` showed changes only in shift/API/mobile_pos files.
Legend: **[V]** = verified (I read the code at that line or ran the test). **[H]** = hypothesis or inference, not executed.

---

## 0. Key context (the "old vs new design" question)

- **[V]** There are **two designers** writing to the **same** tables (`InvoiceTemplates`, `InvoiceTemplateElements`, `InvoiceTableSettings`):
  - **NEW (what the tester uses):** Settings → template library (`lib/presentation/template_library_picpos/**`) → `TemplateEditorPicposScreen` (`lib/presentation/template_editor_picpos/**`). It saves positioned bands (`bandId`, `xMm..hMm`, `layoutVersion = 2`) through `lib/data/repositories/template_layout_writer.dart`.
  - **OLD:** `InvoiceDesignerScreen` (`lib/presentation/screens/invoice_designer_screen.dart` + `lib/presentation/screens/invoice_designer/*`). It is hidden: `_kLegacyLabelDesignerTileVisible = false` (`settings_picpos_tiles.dart:5`, tile at :193-215, commit `a43cace1` "legacy designer tile hidden"). The code is intact and still edits invoices, not only labels.
- **[V]** There are **two renderers**, selected by `layoutVersion` (`templated_invoice_service.dart:302`):
  - v1 = flow renderer (`templated_invoice_service/template_element_content.dart`, `template_items_table.dart`).
  - v2 = band engine (`template_render_pipeline.dart` → `layout_engine.dart` → `paint_plan.dart` → `pdf_painter.dart`).
  - Opening a v1 template in the new editor migrates it to v2 (`template_migration.dart:65-140`).
  - Commit `a43cace1` (2026-11-03) also moved the seeded `thermal80_quick_sale.json` to v2.
- **Consequence:** "the old design was better" is literally true. The old designer and the v1 renderer can do several things the new editor and v2 cannot (§3). Every template the tester touches in the new editor is moved irreversibly onto the weaker v2 renderer.

---

## 1. Test results [V]

Command: `flutter test --dart-define=APP_BRAND=picpos -r expanded <files>`. Files run:
- `test/structural/{designer_palette_is_renderable,template_files_are_complete,template_document_has_no_ui_deps}_test.dart`
- `test/services/template_bold_face_test.dart`
- every `test/unit/*` whose name contains template / print_follows / go_blockers / thermal / a4_ / seeded / category_header / ready_template / return_template
- `test/widget/{template_editor_screen,template_library_layout,template_resolution_screen,sales_invoice_print_actions}_test.dart`

All of these use in-memory or temp-file SQLite; none needs a DB server.

**Result: +617 / −4.** `template_edits_test` and `sales_invoice_print_actions_test` were also run on their own: **30/30 pass**.

| # | Failing test | Cause | Type |
|---|---|---|---|
| F1 | `test/unit/templated_receipt_qr_reaches_paper_test.dart:113`, "non-fiscal ⇒ the disclaimer reaches the paper" | The seeded thermal receipt is now v2. `TemplateRenderPipeline.render` has **no `receiptQr` parameter** (`template_render_pipeline.dart:49-63`), and `print_values.dart` has no `qr_code` case (falls to `default: ''`, :282). So the non-fiscal disclaimer is never printed, and the QR payload is lost (see D3). | **Real regression** from `a43cace1` |
| F2 | `test/unit/go_blockers_template_tax_rate_not_hardcoded_test.dart:145`, `thermal80_quick_sale.json` | It prints `':7%'` instead of `'7%'`. In v2 the label, rate tag and colon are composed into one string (`paint_plan.dart:127-131` `elementText` = `"$label: $value"`), so the RTL split leaves a stray colon. **[H]** on the exact composition point; the known quirk is documented at `print_values.dart:72-76`. | **Real regression** (v2 move) |
| F3 | `test/unit/category_header_survives_template_test.dart:43` | `lib/services/invoice_generator.dart`, `printWorkOrderReceipt` no longer passes `isCategoryHeader` into the item map. Kitchen category separators print as item rows. | Real regression (outside the designer, kitchen path) |
| F4 | `test/unit/ready_template_deployment_test.dart`, "real boot path: reopening a file DB…" | 30 s `TimeoutException` under a parallel run. Alone, the file passes 11/11 in 32 s, so this test sits right at the default timeout. | **Flaky** (load); add `timeout: Timeout(Duration(minutes: 2))` |

Note: the sqlite3 asset download needed no retry. My retry loop matched the text "504" too loosely, so the suite ran 5 times. The table shows the last run, and the 3 deterministic failures appeared in every run I observed.

---

## 2. Capability map: new editor vs. renderer [V]

### 2.1 Palette (new editor)
The only source is `editorFieldGroups` (`editor_outline_panel.dart:17-76`):
- **Company:** `company_name`, `company_name_en`, `company_cr_number`, `company_address`, `company_phone`, `company_tax_number`, `branch_name`, `logo`
- **Document:** `invoice_number`, `order_number`, `date`, `time`, `cashier_name`, `payment_method`
- **Party:** `customer_name`, `customer_phone`, `customer_address`
- **Totals:** `subtotal`, `discount`, `tax_amount`, `total`, `paid`, `remaining`
- **Free:** `line`, `qr_code`, `barcode`, `notes`, `page_number`

Kind is derived at :82-88: only logo, QR, barcode and line are non-text.

What the palette lacks:
- **No static or free-text element.** `notes` is bound to the invoice's notes.
- No rectangle/border element, although `ElementKind.rect` exists (`template_document.dart:51-58`) and the painter draws rects (`pdf_painter.dart:124-132`).
- No `cash_amount`, `bank_amount`, `click_amount`, `change`, `quotation_number` or salesman fields.
- The renderer *does* support free text: `_labelOf` treats `text`/`footer`/`note`/`label` content as literal (`template_render_pipeline.dart:241-248`). Only the UI is missing.

### 2.2 Properties (new editor, `editor_properties_panel.dart`)

| Target | Controls in UI | Stored but no UI | Renderer (v2) ignores |
|---|---|---|---|
| Element (:208-374) | label Ar/En, x/y/w/h, font size, bold, align start/center/end, visible, condition | `colorHex`, `kind`/content key (can't re-bind), italic, font family, bg/border color/width | border/background/padding (`pdf_painter.dart` draws text only; line/rect are fixed at 0.5 pt, :118-132) |
| Band (:403-454) | height, repeat, visible, auto-height | — | — |
| Items table (:503-576, :654-715) | **body font ("خط البدن")**, header font, bilingual headers, repeat header, keep row together; per column: reorder, visible, labels, flex width, decimals | `TableColumn.align`/`wrap`/`formula`, `rowHeightMm`, header bg/text color, alt-row color | **body font ignored**: `fontSize: headerSize` (`template_render_pipeline.dart:339-346`), even though the editor writes `fontSize` (`template_layout_writer.dart:114`). `rowHeightMm` is hard-coded to 6 (:347). **No grid or borders at all**: table ops are text only (`pdf_painter.dart:134-136`). Header and alt-row colors are ignored. |
| Paper | width/height chips | margins | — |

By comparison, v1 draws a fixed grid (`TableBorder.all(0.5, grey400)`, `template_items_table.dart:182`) and honors `columnWidths`, body and header font, and `headerBold`/`bodyBold`.
**Net effect:** migrating to v2 removed the table lines the tester had before, and the editor offers no way to bring them back (complaint 1).

### 2.3 Tokens (`print_values.dart:169-285`, `resolveContentValue`)

| Need | Token | Status |
|---|---|---|
| Cashier | `cashier_name` → `p.cashierName ?? ''` (:231) | **Always blank on sales invoices** (D1) |
| Paid | `paid`/`paid_amount` → `invoice.paid` | OK |
| Remaining | `remaining` = `total − paid` (`template_resolution.dart:265`) | OK when underpaid, **negative** when overpaid |
| Change | `change` → **same as `remaining`** (:254-256) | Wrong (D4) |
| Cash / bank split | `cash_amount`, `bank_amount` | Exist, but only **sales returns** pass them (`invoice_generator.dart:347-348`). Sales print never does (D2). |
| Click / card | `click_amount` → always `''` (:280-281); no card token | Missing |
| Sale type | `sale_type`, `invoice_type_label` → **returns `p.paymentMethod`** (:228-230) | **Wrong binding** (D5) |
| QR | no `qr_code` value case. v1 uses `receiptQr?.payload ?? invoiceNumber` (`template_element_content.dart:337-366`); v2 gets no QR (F1/D3) | Broken on v2 |
| Branch / warehouse / courier / waiter | deliberately `''` (:263-274), although `courierName` is in the print data | Silent blank |
| Quotation | `quotation` document type exists (`template_resolver.dart:150`) but is **not wired** (:170-186); no `quotation_number` token | Missing |

An unknown token returns `''` silently (:282-283). If the element has a label, only the label prints (`paint_plan.dart:129`), e.g. "الكاشير:" with nothing after it. This is exactly complaint 5.

---

## 3. Old designer vs. new editor [V]

| Capability | Old (`invoice_designer*`) | New (`template_editor_picpos`) |
|---|---|---|
| Free static text | yes: `text` element (`invoice_designer_ui.dart:105`), and `footer_text` with sample "البضاعة المباعة لا ترد ولا تستبدل" (`invoice_section_editor.dart:429-436`, :1658) | **no** |
| Rectangle / box | yes (`invoice_designer_ui.dart:107`) | no (kind exists, no palette entry) |
| Payment rows | `paid`, `remaining`, `cash_amount`, `bank_amount`, `click_amount` (`invoice_section_editor.dart:398-410`) | `paid`, `remaining` only |
| Formula field (e.g. `[subtotal] - [discount]`) | yes (`invoice_designer_properties.dart:334-354`) | no. `formula` isn't carried by migration (`template_render_pipeline.dart:250-264` `_legacyOf`) |
| Italic | yes | no |
| Table: per-column font, wrap, row height, header/body bold | yes (`invoice_designer_properties.dart:466-535`, :937-1050), and v1 honors them | UI partly offers them; v2 ignores body font and row height |
| Table grid lines | fixed grid drawn by v1 | none in v2 |
| Color | rendered (`fontColor`) | stored, no UI |
| JSON import/export of invoices | yes (`invoice_designer_templates.dart:467-527`) | **no** (only the label editor has it, `label_editor_view.dart:192`, :224) |
| Column reorder, conditions | no | yes |

**[H]** "References between fields" in complaint 4 most likely means the old **formula** fields (`[subtotal] - [discount]`) and/or the old token aliases (`paid_amount`, `grand_total`, `change`). Formulas are dropped on v2: `formula` is not in `LegacyElement`, and the export→import round trip keeps `formula` but loses v2 positions.

---

## 4. Prioritized defects

### P0: blocks producing a correct invoice

| ID | Symptom (complaint) | Root cause [V] | Fix proposal | Test to add |
|---|---|---|---|---|
| D1 | Cashier name prints blank (5) | `SalesRepositoryImpl.getSalesPrintData` builds `SalesPrintData` without `cashierName` (`sales_repository_impl.dart:686-721`). The invoice has `userId` (`sales_purchase_tables.dart:295`), and the same function already resolves the courier with `db.getUserByIdRaw(...).displayName` (:627-631). The thermal and A4 callers pass `printData.cashierName` (`printing_service.dart:294`, :419, :471), which is always null. | Resolve `getUserByIdRaw(invoice.userId)?.displayName` and set `cashierName:`. Do the same audit for the purchase and return print-data builders. | Unit: sale created by user "Ali" → print data `cashierName == 'Ali'`, and PDF probe of the seeded thermal80 + A4 contains "Ali". |
| D2 | Paid/remaining/payment split not shown, e.g. 20 JOD paid of which 15 bank (6) | `sales_invoices` stores `cashPaid`/`bankPaid`/`clickPaid` (`sales_purchase_tables.dart:370-378`), but `getSalesPrintData` never reads them, `SalesPrintData` has no such fields, and `printing_service.dart:268-311`/:395-429 pass no `cashAmount`/`bankAmount`. `click_amount` is hard-wired to `''` (`print_values.dart:280`). The new palette doesn't offer the split tokens at all. | Carry `cashPaid`/`bankPaid`/`clickPaid` through `SalesPrintData` → `printWithTemplate(cashAmount:, bankAmount:, clickAmount:)` → `_payloadOf` → `PrintPayload`. Implement `click_amount`. Add palette entries ("نقداً", "بنك/بطاقة", "كليك", "الباقي للعميل"). Add a `payment_breakdown` multi-line element, or conditions (`cash_amount > 0`) on single rows. | Unit: invoice total 20, cash 5, bank 15 → PDF contains 5.000 / 15.000 / paid 20 / remaining 0, for every seeded sales template (thermal58/80, A4, A5). |
| D3 | QR wrong or missing; non-fiscal disclaimer missing (7, "كوت" = most likely "كود"/QR **[H]**) | v2 render has no `receiptQr` (`template_render_pipeline.dart:49-63`; call site `templated_invoice_service.dart:308-346` doesn't pass it). `qr_code` resolves to `''`, so the painter draws nothing (`pdf_painter.dart:187-188`), or encodes the *label text* if one is set. **Failing test F1.** | Add `ReceiptQr? receiptQr` to `render` and `buildValues`. Resolve `qr_code` to `payload` (fiscal) or skip it for `none`. Emit the disclaimer text op for `nonFiscal`, at parity with `template_element_content.dart:337-366`. | F1 goes green. Add v2 cases: fiscal payload equals the gateway string; `none` draws no QR. |
| D4 | Paid/remaining "not consistent" (6) | `change` is aliased to `remaining` (`print_values.dart:254-256`), and remaining = `total − paid` can go negative. | `remaining = max(total − paid, 0)` and `change = max(paid − total, 0)`; keep the legacy alias only for templates migrated from the old palette's `change`. | Unit: paid > total → remaining 0, change > 0. Paid < total → change 0. |
| D5 | Wrong value printed for "sale type" | `sale_type`/`invoice_type_label` return `p.paymentMethod` (`print_values.dart:228-230`). | Map to `salesTypeText`, which the print data already has (`sales_repository_impl.dart:704-714`) but `PrintPayload` doesn't carry. | Unit on `resolveContentValue`. |
| D6 | No free-text or disclaimer block (2) | No static-text palette entry (`editor_outline_panel.dart:65-75`), and the properties panel can't edit content (§2.2). The renderer already supports it (`template_render_pipeline.dart:241-248`). | Add a "نص حر" palette item that creates `elementType: 'text'`, `content: <user text>`, with a multi-line content field in the properties panel. The same element in any band covers "above the goods" (header/party band). | Widget: add free text "البضاعة المباعة لا ترد ولا تستبدل" above the table, save, then the PDF probe contains it above the first item row's y. |
| D7 | No table borders/lines; font size changes do nothing (1) | v2 table draws no lines (`pdf_painter.dart:134-136`). Body font is forced to the header size (`template_render_pipeline.dart:345`). Row height is hard-coded to 6 (:347). | Add `TableSpec.border` {none, horizontal, grid; width; color} and draw it in `planPage`/`PdfPainter`. Honor `s.fontSize` and `s.rowHeight`. Expose these in the table panel. Default migrated v1 tables to `grid`, which is what v1 printed. | Unit: body font 7 vs 12 changes the measured glyph height. `grid` produces line ops per row/column. |

### P1

| ID | Symptom | Root cause [V] | Fix | Test |
|---|---|---|---|---|
| D8 | Duplicate/export/import silently loses the design (3: "I can't make a nice invoice"; the copy differs) | `exportTemplateToJson` (`invoice_template_dao.dart:485-556`) omits `layoutVersion`, `bandHeights`, margins, per-element `bandId/xMm/yMm/wMm/hMm`, `condition` and `extraStyles`, plus `columnsJson`/`tableKind`. Import defaults `layoutVersion` to 1 (:331). **`duplicateTemplate` uses export→import** (`invoice_templates_repository_impl.dart:204-220`, library button `template_detail_panel.dart:177`). So "نسخ" of a v2 design yields a v1 copy that the editor re-migrates from scratch, losing positions, column labels/widths and conditions. The comment there claims export "knows every field", which is false. | Add a `schemaVersion` to the JSON and export **all** columns (v2 fields + `columnsJson` + `bandHeights` + `condition`). Make import tolerant (`as num?`, unknown keys ignored, versions newer than supported rejected) and run it in a transaction. | Round-trip test: seeded v2 template → export → import → `TemplateDocument` deep-equals the original (ignoring ids). Duplicate yields an identical PDF probe. |
| D9 | Activation unclear (8) | Activation exists only inside the editor, as "حفظ وتفعيل كافتراضي" (`template_editor_picpos_screen.dart:146-150`). The dialog doesn't show the current binding (:318-331); locale is fixed to `'ar'` (`template_editor_providers.dart:403-404`); there is no branch/printer scope. The library can *release* bindings (`template_detail_panel.dart:81-99`, :230) but cannot activate invoice templates ("تعيين كافتراضي" is labels-only, :130-136). The real resolution rules live in a third screen (`TemplateResolutionPicposScreen`). | Add an "Activate for…" action in the library detail panel that shows the current winner per document type (reuse `TemplateResolver.explain`). Mark active templates on gallery cards. Allow a locale of "all" (null) by default. | Widget: library → activate for `sales_receipt` → card shows the badge; resolver returns that id. |
| D10 | Resolver silently prints a different template | (a) A binding with branch-only or printer-only scope and `locale == null` matches **no level** (`template_resolver.dart:304-322`), yet `document_print_route.dart:37-55` still uses its printer. (b) Two `isDefault` rows for the same (type, category) make `getSingleOrNull` throw; the resolver skips level 6 (`template_binding_dao.dart:201-206`) while the resolution screen shows the first match (`print_resolution_providers.dart:112-118`). (c) A bound template that was deleted falls back without a log (`template_resolution.dart:37-48`). (d) `isActive` is never checked. (e) Seeders insert `isDefault: true` without clearing others (`invoice_template_seeder_dao.dart:32…145`), and `setDefaultTemplate(1)`/`(2)` use hard-coded ids (`database_seeder_accounts.dart:313`, :325). | Treat `locale == null` as a wildcard at levels 1-2. Pick the default deterministically (highest id / most recent) instead of throwing, and add a partial unique index. Log every fallback to `DiagnosticLogger`, plus an optional toast "printed with fallback template X". Filter on `isActive`. Make `deleteTemplate` cascade or block bindings (the legacy designer uses the unguarded delete, `invoice_designer_templates.dart:394`). | Unit per case in `template_resolution_chain_test.dart`: branch-only binding wins; duplicate defaults resolve deterministically; deleted binding logs. |
| D11 | Editor unusable on smaller screens (7) | Below `_threePaneMinWidth = 1360` (`template_editor_picpos_screen.dart:41`, :159-161) only the canvas renders: no field library and no properties. A typical 1366×768 laptop minus the side nav is below that. | Collapse the side panels into tabs or drawers instead of hiding them. | Widget at 1280×800: palette and properties reachable. |
| D12 | Shift-closing designs overwritten on upgrade | `resetShiftClosingTemplateToSeed` wipes the elements of every `shift_closing` template when the seed revision changes (`invoice_template_seeder_dao.dart:605-640`, called at `database_startup.dart:1063`). | Only reset unmodified (fingerprint-matching) templates, like `deployReadyTemplates` does. | Unit: user-edited shift template survives a revision bump. |
| D13 | Kitchen category headers print as items | F3: `printWorkOrderReceipt` drops `isCategoryHeader` (`invoice_generator.dart`). | Pass the flag through the map. | F3 goes green. |
| D14 | Stray colon on the tax rate (`:7%`) | F2: v2 label + tag composition. | Compose the rate tag inside the label before `elementText`, or isolate it with LRM. | F2 goes green. |

### P2

| ID | Issue | Evidence [V] | Fix |
|---|---|---|---|
| D15 | No undo/redo | No history in the editor notifier (`template_editor_providers.dart:250-411`) | Snapshot stack of `TemplateDocument` (it's immutable) with Ctrl+Z/Y |
| D16 | No unsaved-changes guard | Dirty badge exists, but there's no `PopScope` in `template_editor_picpos_screen.dart` | `PopScope` + confirm dialog |
| D17 | Snap-to-grid drag jitters or sticks | Each pan frame snaps `x + delta` (`template_edits.dart:34-35`; canvas :358-359) | Accumulate from pan start, snap at the end |
| D18 | Alignment icons are hard-wired to RTL | start→`textAlignRight` (`editor_properties_panel.dart:303-305`), `EdgeInsets.only(left: 6)` (:309) | Choose the icon by `Directionality`; use `EdgeInsetsDirectional` |
| D19 | Can't change an element's binding, color, italic or column alignment | §2.2 | Field picker + color/italic/column-align controls |
| D20 | Remove-column is missing (hide only) | `editor_properties_panel.dart:654-715` | Add a remove action and an "add column" picker (unit, barcode, notes) |
| D21 | Money decimals default to 2, not the 3 JOD uses | `kReceiptDecimalPlaces` (`templated_invoice_service.dart:53-64`); only `_decimalPlaces` in `columnWidths` overrides it | Derive from currency/`AppConstants.decimalPlaces` |
| D22 | Flaky deployment test | F4 | Longer timeout |
| D23 | Import is not transactional and finds its new element by "last id" | `invoice_template_dao.dart:305-482`, :408-413 | `transaction()` + use the returned id |
| D24 | Selection may keep temporary `new:<key>:<micros>` ids after save **[H]** | `template_editor_providers.dart:335`, :408 | Remap ids from the save result |

---

## 5. Phased fix plan

| Phase | Scope | Main files | Effort |
|---|---|---|---|
| **1. Correctness** | D1 cashier; D2 payment split (data → payload → tokens + palette); D4 remaining/change; D5 sale_type; D3 QR on v2 + disclaimer; D13; D14; D10 resolver fallbacks + logging + deterministic default; D12 | `sales_repository_impl.dart`, `printing_service.dart`, `templated_invoice_service.dart` + `template_resolution.dart`, `print_values.dart`, `template_render_pipeline.dart`, `template_resolver.dart`, `template_binding_dao.dart`, `invoice_template_dao.dart`, seeder | **M** (D2 + D3 ≈ M, the rest S) |
| **2. Designer capabilities** | D6 free text; D7 table border/grid + body font + row height honored; rectangle; color/italic; column align/wrap; formula fields (parity with old); D19, D20 | `editor_outline_panel.dart`, `editor_properties_panel.dart`, `template_edits.dart`, `template_document.dart` (`TableSpec.border`), `template_layout_writer.dart`, `layout_engine.dart`, `paint_plan.dart`, `pdf_painter.dart`, `template_mapper.dart`/`template_migration.dart` (carry `formula`, borders) | **L** |
| **3. UX** | D9 activation in the library + current-winner badges; D11 responsive panels; D8 full-fidelity export/import with `schemaVersion` (+ duplicate fix) and import/export buttons in the new editor; D15 undo; D16 guard; D17 snap; D18 RTL icons; preview showing real last-invoice data | library widgets, editor screen/providers, `invoice_template_dao.dart`, `invoice_templates_repository_impl.dart` | **M–L** |
| **4. Tests** | Each item's test above. A PDF-probe "golden" per paper size (thermal58, thermal80, A5, A4) for a fixed invoice (multi-payment 5 cash + 15 bank, cashier, free text, QR non-fiscal), stored in `test/goldens/printing/` like the existing `asset_thermal*.txt`. Round-trip export/import/duplicate. Widget tests: library→editor→add free text→save→activate; 1280 px layout. Bump F4 timeout. | `test/unit`, `test/widget`, `test/goldens/printing` | **M** |

### Risks
- **Data migration of saved templates:** adding `border`/free-text/formula to v2 changes the paper for already-migrated templates. Set new fields to "as before" defaults (`border = none` for existing v2, `grid` only on fresh v1→v2 migrations), or record a `layoutVersion = 3` and migrate explicitly. Existing goldens (`test/goldens/printing/*.txt`, "27 golden fingerprints" in `printing_characterization_test.dart`) will need intentional updates.
- **Backward compatibility of JSON:** files exported today have no version. Treat a missing `schemaVersion` as legacy v1, keep reading the old keys, and reject unknown future versions with a clear message.
- **v1→v2 migration is lossy today** (formula, borders, italic, `columnWidths` → flex). Until Phase 2 parity lands, consider *not* auto-migrating on open, or warn before converting. **[H]** recommendation.
- **Deterministic-default change** may switch which template prints on sites that currently have duplicate defaults. Log it, and show it in the resolution screen.
- Multi-payment data quality: `accounting_validator.dart:228-252` enforces cash + bank + click == paid only for split methods. Single-method invoices may have zero split columns, so derive the split from `paymentMethod` when all three are 0. **[H]**

---

## 6. Hypotheses / not verified
- "كوت" = QR "كود" (most likely, and D3 is real either way) or quotation. Quotation templates can be activated in the dialog (`template_editor_picpos_screen.dart:350`), but `quotation` is not wired to any print path (`template_resolver.dart:170-186`). If the tester meant quotes, printing a quote with their designed template cannot work today. Either way it's a confirmed gap.
- D24 (temporary ids after save) and the exact source of the F2 colon were not traced to the last line.
- I did not run the app, devices or the integration/e2e/pg suites. I found no e2e test covering the editor; the widget tests cover only layout/rendering of the editor and library.
