# Professional ready-template library: analysis and design spec

Read-only analysis plus design. **No repo source or asset file was changed.** This report is the only file written.

- Branch: `feat/invoice-designer-phase1-20261108`. HEAD is `5258cc89` (column add/remove), on top of `4d079226` (Phase 2 table styles and footer note).
- Legend: **[V]** means verified by reading the cited line or golden. **[H]** means inference, not executed. No tests were run for this report.
- Companion report: [analysis_designer.md](<analysis_designer.md>), an earlier tester-complaint analysis. Several of its P0 items (payment split, cashier, QR on v2, free text) have since been fixed by `8193df04`/`4d079226`.
- Untracked or user-owned material seen and left alone:
  - `Cairo,Noto_Naskh_Arabic/` (font downloads)
  - `design-mockups/` and `تصميم شاشات فواتير PicPos-handoff/` (screen UI mock-ups, not print layouts)
  - `.agents/`
- **Context warning:** a tracked root-level `invoice_templates/` tree (91 files, including `invoice_templates/design/...`) duplicates the assets. Workers must edit only `assets/invoice_templates/`, which is what `rootBundle` loads (`ready_template_deployment.dart:308`).

---

## 0. Executive summary

1. **The old generation looked good because of hard-coded `pw.Table`/`Column` generators.** Templates had little to do with it. Those generators use full grids, `grey200` header fills, padding 6, a rounded filled total box, large titles and red "remaining" amounts (§1.3).
2. **The new v2 band engine now has the table primitives** from Phase 2: outer border, row lines, column lines, line width/colour, header background, body/header font, row height. But **no shipped asset uses them**:
   - No asset has a `style` block, `bandId`, `xMm`, `margins` or `bandHeights` (grep over `assets/invoice_templates` = 0 hits).
   - So every seed is laid out by the automatic flow mapper (`TemplateMapper.fromLegacy`, via `template_render_pipeline.dart:107-122`).
   - Hence "tables without borders" and cramped layouts.
3. **The flagship A4 tax invoice is visibly broken today [V].** Its golden ([asset_a4_sales_tax_invoice.txt:152-189](<../../test/goldens/printing/asset_a4_sales_tax_invoice.txt#L152-L189>)) shows:
   - The whole items table squeezed into x = 11–202 pt (~67 mm) of a 595 pt page.
   - Numbers wrapping mid-value («251.0» / «0», «P-00» / «1»).
   - The header «الضريبة» split into «ﺮﻳﺒﺔ / ﺍﻟﻀ».
4. **The renderer still cannot express** these professional staples (§2.3):
   - filled or rounded boxes, element borders, zebra rows, header text colour
   - dashed or thick lines
   - auto row height for wrapped names on non-narrow paper
   - collapsing conditional total rows
   - an accent/theme, a font choice, a watermark
   - English element labels, page numbers, amount-in-words
   Most fit **without a DB migration**, because the element table already stores `backgroundColor`, `borderColor`, `borderWidth`, `extraStyles`, `isItalic` and `fontFamily` (`invoice_template_tables.dart:77-91`). Today they are dropped at `template_render_pipeline.dart:197-213`.
5. **Plan:**
   - Close 6 renderer gaps, all opt-in so the 25 existing goldens stay byte-identical.
   - Build a **template kit generator** (style × paper × document → JSON with explicit v2 mm geometry).
   - Ship a **ready-template gallery** (a catalog in the library, installed as *new copies*; never overwrites).
   - 17 sales-invoice designs (A4 ×4, A5 ×4, 80 mm ×5, 58 mm ×4) plus return/purchase variants in 2 styles per paper.

---

## 1. What the OLD designer and generators offered

### 1.1 The legacy designer (`InvoiceDesignerScreen`)

| Item | Evidence | Notes |
|---|---|---|
| Hidden tile | `settings_picpos_tiles.dart:5` `_kLegacyLabelDesignerTileVisible = false`, tile at :200-215 | Code intact; still edits invoice templates |
| Element types | `invoice_designer_ui.dart:105` (text), :107 (rectangle) | Free text, rectangle/box, formula fields (`invoice_designer_properties.dart:334-354`), italic, per-element colour |
| Table props | `invoice_designer_properties.dart:466-535`, :937-1050 | Per-column font, wrap, row height, header/body bold |
| "استيراد نموذج جاهز" (import a ready template) | `invoice_designer_templates.dart:410-449` | Lists `kReadyTemplateFiles` (`invoice_template_dao.dart:668-770`) |
| Theme/accent picker | none | Only `app_colors` for the app UI |

### 1.2 Built-in presets (code seeder `seedDefaultTemplates`)

The seeder is `invoice_template_seeder_dao.dart:12-153`. It creates a template only if none of that type/category exists.

| Preset (AR) | Type/category | Paper | Layout highlights | Ref |
|---|---|---|---|---|
| إيصال حراري | thermal | 80 | Centred flow, as listed below | :26-35, :1922-1959 |
| فاتورة A4 | a4/invoice | A4 | v2 mm coordinates, band heights 34/24/26/96/42/36, as listed below | :44-55, :1893-1900, :1979-2033 |
| طلب المطبخ، إيصال مرتجع مبيعات، فاتورة مشتريات، إيصال مرتجع مشتريات، تقرير إغلاق الوردية | kitchen, returns, purchase, shift | 80/A4 | Variants of the same two skeletons | :63-148 |

- **إيصال حراري (thermal receipt):**
  - Logo; company name at 16 bold, then EN name 11, address/phone 10, CR 9.
  - A line, then the info rows.
  - Table; totals with `total_amount` 14 bold.
  - QR and «شكراً لتعاملكم معنا».
- **فاتورة A4 (A4 invoice):**
  - Company block at the start; a 22×22 logo at x=167.
  - Centred title «فاتورة ضريبية · TAX INVOICE» 14 bold.
  - Table 200×96 at font 9.
  - Totals column at x=107/w=82 with rows 6.5 mm apart; `remaining` 10 bold `#B42318`.
  - QR 18×18 and a bilingual thank-you line.

### 1.3 Hard-coded generators: the "old look" the owner remembers [V]

| Generator | Visual recipe (what made it good) | Ref |
|---|---|---|
| A4 sales invoice | See the breakdown below this table | `lib/services/generators/pdf_invoice_generator.dart:13-114`, :330-494 |
| A4 purchase | Same design, no QR | :117-215 |
| Party statement | Balance box filled `red50`/`green50` with a matching border, **radius 8** | :279-299 |
| Thermal receipt | See the breakdown below this table | `thermal_receipt_generator.dart:198-404`, :479 |
| Reports / vouchers | Grid tables with `grey200` headers. Summary cards in `blue50`/`green50`/`orange50`, radius 8. Voucher title box with a 2 pt border, radius 4, `grey100` fill | `report_generator.dart:304,434,539`; `vouchers_pdf_generator.dart:76,113` |
| v1 flow table (template path) | `TableBorder.all(0.5, grey400)`, padding h1/v2, header bold, repeat header. **Header fill removed on purpose**: white-on-black vanished on thermal printers. No zebra | `templated_invoice_service/template_items_table.dart:157-191`, :158-169 |
| "Renderer 2" (`template_pdf_renderer.dart`) | Honours `headerBgColor`/`headerTextColor` and **zebra `altRowBgColor`**; per-column font/wrap | `template_pdf_renderer.dart:714-831`, :777-778 |

- **A4 sales invoice recipe:**
  - Header row: date and invoice number at 12; company name 18 bold; address/phone/tax number at 10; QR 60×60.
  - A divider, then the title «فاتورة مبيعات» at 20 bold.
  - `pw.Table` with `TableBorder.all(grey400)` and a **`grey200` header fill**. Columns م/الصنف/الكمية/السعر/الإجمالي at flex 1/4/1/2/2.
  - **Cell padding 6**; header 11 bold, body 10.
  - **Totals box** 200 pt wide: a divider above a bold total; remaining in `PdfColors.red`; amounts suffixed "JOD".
- **Thermal receipt recipe:**
  - `TableBorder.symmetric(inside: 0.5 grey400)` with a `grey200` header.
  - Columns at flex 3.5/2/2/2.5; header 8, body 7.5.
  - **Total in a `grey200` rounded box** (radius 4, padding v4/h8) at 14 bold.
  - **Bilingual** totals rows.

**Why the old output looked better:**
- Flow layout: nothing collides.
- Real grids with generous padding.
- One strong emphasis object: the filled, rounded total box.
- Big hierarchy: title 20, company 18.
- Semantic colour: red for amounts owed.
- One coherent grey palette.

The new assets' default of a white header with `#0B1220` text and `#FAFBFD` zebra is invisible once printed.

### 1.4 Fonts available [V]

- **Loaded today:** `assets/fonts/NotoNaskhArabic-{Regular,Bold}.ttf`, falling back to `Cairo-Regular.ttf`, then Google Fonts, then Helvetica (`base_generator.dart:58-161`). A single family per document; no `fontFallback`.
- **Also shipped:** Cairo Black, Bold, ExtraBold, Medium and SemiBold are in `assets/fonts/` but unused.
- **[H]** `Cairo-Bold.ttf` is 94 KB against 599 KB for Regular, so it may be a subset. Check its glyph coverage before using it.

---

## 2. What the NEW system seeds and can express

### 2.1 Seeds per paper and document [V]

Explorer summary, checked against `thermal80_quick_sale.json` and the goldens. In the table, "flow" means no `columnsJson`, so columns are derived from the `show*` flags.

| Paper | Sales invoice / receipt | Sales return | Purchase | Purchase return | Other |
|---|---|---|---|---|---|
| A4 | `a4_commercial` (v1, no category), `a4_professional` (v1, header `#2C3E50`), `a4_sales_tax_invoice` (v1) | `a4_sales_return` | `a4_purchase` (header `#1B4F72`), `a4_purchase_invoice` | `a4_purchase_return` (filed as **purchase**) | `a4_receipt_voucher` (static text only, no amount tokens); customer/supplier statements; generic report |
| A5 | `a5_sales_tax_invoice` (**v1**, type `a4`) | `a5_sales_return` (v2) | `a5_purchase_invoice` (v2) | — | — |
| 80 mm | `thermal80_quick_sale` (v2, cols 1.5/1.2/1.2/1.3), `thermal_classic`, `thermal_modern`, `thermal_comprehensive` (header `#333333`) | `thermal80_sales_return` | — | — | `kitchen_professional` |
| 58 mm | `thermal58_quick_sale` (**v1**) | `thermal58_sales_return` | `thermal58_purchase_invoice` | — | kitchen, shift closing |
| Quotation | **none.** The doc type exists, but it is not wired (`template_resolver.dart:150`, :170-186) | | | | |

**Weaknesses seen on paper (goldens) [V]:**

| # | Defect | Evidence |
|---|---|---|
| W1 | A4 tax invoice table squeezed into ~67 mm; numbers and headers wrap mid-word | `asset_a4_sales_tax_invoice.txt:58-124`, rules at :152-189 |
| W2 | A4 totals labels hug the right edge and amounts sit at x≈12 pt, a 190 mm gap with no box | same file :125-144 |
| W3 | 80 mm: the thank-you footer and VAT line print **between** remaining and paid, because `sortOrder` 0/23 are duplicated (`thermal80_quick_sale.json:423`, :439). VAT appears after TOTAL | `asset_thermal80_quick_sale.txt:43-62` |
| W4 | 58 mm: the footer prints under the company name (`sortOrder: 0`). The invoice number wraps over 3 lines (flex 55) | `asset_thermal58_quick_sale.txt:9-20` |
| W5 | No asset uses the Phase 2 table style. Thermal tables have no grid; A4 header fills are white | grep: 0 `style`/`outerBorder` keys in assets |
| W6 | Change (`change`) is absent from every asset. Cash/bank split exists in only 4 files | explorer table |
| W7 | Category mistakes: 4 files have no `templateCategory`; purchase return is filed as `purchase`; A5 files use type `a4` | `kReadyTemplateFiles` |
| W8 | Thermal 58 body at 7 pt is too small for a 203-dpi head. 80 mm uses 7.5 pt header lines | assets |

### 2.2 Schema and renderer: what is honoured [V]

**Authoring format for a positioned (v2) asset.** Import is `invoice_template_dao.dart:315-543`; export is :557-645. Top-level fields:

| Field | Type / notes |
|---|---|
| `schemaVersion` | 2 |
| `layoutVersion` | 2 |
| `name`, `type`, `templateCategory` | strings |
| `paperSize`, `paperWidth`, `paperHeight` | size label and mm |
| `margins` | **JSON string**, e.g. `"{\"top\":10,...}"` |
| `bandHeights` | **JSON string**, e.g. `"{\"header\":38,...}"` |
| `elements[]` | see the element fields below |
| `tableSettings` | `{ columns:[…], style:{…} }` (wrapped at :519-527), or `columnsJson` |

Each `elements[]` entry carries:
- placement: `type`, `content`, `bandId`, `xMm`, `yMm`, `wMm`, `hMm`
- text: `fontSize`, `isBold`, `textAlign`, `fontColor`, `labelAr`, `labelEn`, `condition`, `isVisible`
- stored but unrendered: `backgroundColor`, `borderColor`, `borderWidth`, `extraStyles`

**Rules that matter when writing JSON:**
- An element is placed by mm only if **all** of `bandId`, `xMm`, `yMm`, `wMm`, `hMm` are set (`template_render_pipeline.dart:107-130`). Otherwise the whole template is flow-derived.
- `xMm` is measured **from the start edge** of the content box, which is the right edge in RTL (`paint_plan.dart:151-153`). `yMm` is measured from the band top.
- ⚠️ **`textAlign` trap:** `_alignOf` maps `"left"`/`"start"` → start and `"right"`/`"end"` → end (`template_render_pipeline.dart:230-241`). On RTL paper, `start` = right. **Use only `start`/`center`/`end` in new assets.**
- The printed text is `"labelAr: value"` (`paint_plan.dart:132-141`). For a professional two-column totals row, use **two elements**: a static `text` label (start) and a value element with no label (end), both carrying the same `condition`.
- Static text uses types `text`/`footer`/`note`/`label` with `content` (`template_render_pipeline.dart:247-254`); it always shows.
- A field with an empty value is dropped (`layout_engine.dart:387-407`).
- Conditions support `>=, <=, ==, !=, >, <` (`condition_evaluator.dart:20`).
- **A hidden element leaves a hole.** There is no vertical collapse (`_placeBand`, `layout_engine.dart:359-384`).
- **Paper:**
  - Thermal (`paperWidth <= 80`) gets **page width = paperWidth − 8**, so 80 → 72 mm and 58 → 50 mm (`template_render_pipeline.dart:279-295`).
  - Margins default to 2 mm on thermal and 4 mm otherwise.
  - Import default margins are 5 mm (dao :345-347).
  - Thermal is continuous paper with a flowing footer (`layout_engine.dart:265-281`).
- **Table:**
  - Always spans the full content width, at `startX = margin.left` (`layout_engine.dart:532-536`).
  - Columns share the width **proportionally by `flex`** (:576-586). **Convention for this spec: flex = mm**, so the flex values sum to the content width.
  - Narrow "stacked" item layout (name line plus a qty×price/total line) switches on automatically when content ≤ 52 mm and the columns are a subset of name/qty/price/total, including all four (:426-454).
  - Bilingual headers are forced off below 100 mm (:459).

**TableSpec style keys** (in the `style` map; parse at `template_render_pipeline.dart:345-384`, write at `template_layout_writer.dart:255-270`):

| Key | Default | Rendered? |
|---|---|---|
| `fontSize` (body), `headerFontSize` (table setting) | header 9 | ✅ `paint_plan.dart:197,214-226` |
| `rowHeightMm` (0–15), `headerRowHeightMm` (3–20) | 6 / auto | ✅ `layout_engine.dart:452-468` |
| `bilingualHeaders`, `repeatHeader` | auto / true | ✅ |
| `outerBorder`, `horizontalLines`, `verticalLines` | false | ✅ `paint_plan.dart:234-296` |
| `lineWidth` (pt), `lineColorHex` | 0.5 / `grey700` | ✅ |
| `headerBackgroundHex` | null | ⚠️ Painted at `pdf_painter.dart:196-197`, but **lost when headers are bilingual**: the `subText` branch at :181-193 has no colour |
| `cellPaddingMm` | 1.5 | ❌ stored and shown in the editor, never read by `paint_plan`/`pdf_painter` |
| `keepRowTogether`, column `wrap`, column `formula`, `decimalPlaces` | — | ❌ not read |
| column `align`, `decimals`, `visible`, `flex` | — | ✅ |

**Element:**

| Field | Rendered? |
|---|---|
| `fontSize`, `bold`, `align`, `colorHex` (text, line and rect stroke), `condition`, `visible` | ✅ |
| `labelEn` | ❌ never painted |
| `line` | Fixed 0.5 pt solid (`pdf_painter.dart:146-152`) |
| `rect` | Fixed 0.5 pt outline, no fill, no radius (:153-161) |
| `logo` | Drawn from bytes; nothing printed if there is no logo (:219-224) |
| `qr_code` | Payload plus a 6 pt disclaimer for non-fiscal (:79-94) |
| `barcode` | Code128 of the invoice number |

**Tokens** (`print_values.dart:175-305`):
- Document, party, company and totals tokens.
- `paid`/`paid_total`, `remaining` (floored at 0), `change` (floored at 0).
- `cash_paid`/`bank_paid`/`click_paid`, `payment_breakdown`.
- **Always blank:** `branch_name`, `warehouse_name`, `courier_name`, `waiter_name`, `delivery_*` (:274-285).
- **Bug:** the palette offers `page_number` (`editor_outline_panel.dart:202`), but no resolver produces it. It is silently dropped, even though `PositionedPage.pageNumber`/`pageCount` exist (`layout_engine.dart:171`).

### 2.3 What is still missing for a professional design

| Gap | Today | Needed for | Where to change |
|---|---|---|---|
| **G1 Box styling** | rect is a 0.5 pt outline only; text has no background | Totals box, shaded title box, customer card, accent header band, chips | Map existing DB columns `backgroundColor`/`borderColor`/`borderWidth`/`extraStyles` into `TemplateElement` (`template_document.dart:140-196`, pipeline :197-213). Draw fill/border/radius for `rect` and `text` in `pdf_painter.dart:153-206`. Carry them through `paint_plan.dart:158-176`, the layout writer, export, fingerprint |
| **G2 Table look** | No header text colour, no zebra, header bg lost when bilingual, padding ignored, no thicker header rule | Accent header (white text), zebra rows, minimal "underline-only" header | `TableSpec` (`template_document.dart:287-337`) gains `headerTextHex`, `zebraHex` (or reuse the `altRowBgColor` column), `headerRuleWidth`, `outerBorderWidth`. Fix the `pdf_painter.dart:181-193` bilingual branch. Honour `cellPaddingMm` |
| **G3 Line style** | Fixed 0.5 pt solid | Dashed thermal separators, double rule above the total, 1 pt frames | `extraStyles {"strokePt":1,"dash":"dashed\|dotted\|double"}` → painter |
| **G4 Row auto-height / wrap** | Fixed `rowHeightMm` on non-narrow paper; long names clip or overlap **[H]** (pw.Text wraps inside a fixed SizedBox) | Arabic long names on A4/A5/80 mm | `layout_engine._layoutDetails` measures the name column like the narrow path does (`_narrowNameRuneLimit` :633). Opt-in `style.autoRowHeight`, plus `style.itemLayout: "stacked"` to reuse the narrow 2-line layout on 80 mm |
| **G5 Collapsible stack** | Hidden conditional rows leave holes | Totals (discount/delivery only if > 0) and payment rows | Element `extraStyles.stack:"totals"`. Elements of one stack inside a band shift up when a member is hidden; band height shrinks (continuous) or stays as a minimum (paged) |
| **G6 Theme / accent** | None | One-click colour change | Template-level `theme {accent, accentSoft, accentInk, ink, muted, rule, font}`. Colours accept role refs `"@accent"`, resolved in `buildDocument`. Storage options are below this table |
| **G7 Font family** | One global theme (`base_generator.dart:152-161`) | "Modern" in Cairo, "Classic" in Noto Naskh | `BaseGenerator.newDocument(family:)` driven by `theme.font` |
| **G8 Tokens** | Missing: `page_number`/`page_count`, `amount_in_words` (التفقيط), `original_invoice_number` (returns), `customer_tax_number`, `items_count`, `total_quantity`, `taxable_amount`, `tax_breakdown`, `due_date`, `valid_until` (quote), `salesman_name`, `company_email`/`company_website`, `print_datetime`, `has_logo` | Tax invoice compliance, return reference, footer page x/y | `print_values.dart` plus payload/print-data plumbing. `page_*` needs per-page values in `_placeBand` |
| **G9 Bilingual element labels** | `labelEn` ignored | "الإجمالي / Total" rows | `extraStyles.labelMode: ar\|en\|both`; `elementText` composes |
| **G10 Watermark / copy stamp** | None | «مرتجع», «نسخة», «مسودة», «ملغاة» | Element `kind: watermark` (big, light, rotated text in a page layer, not counted for layout) |
| **G11 Logo fallback** | Logo absent means blank space | Header without a hole | `has_logo` token, plus conditions on logo and company-name variants |
| **G12 Upgrade path loses v2 data** | `replaceTemplateContentFromJson` forces `bandHeights=null` and keeps old margins (`invoice_template_dao.dart:401-406`). `readyTemplatePositionsAreDerived` assumes flow-derived positions (`ready_template_deployment.dart:238`) | Upgrading authored v2 seeds in place | Copy `bandHeights` and `margins` from the asset; untouched = "positions equal the asset's" |

**G6 storage options:**
- **(a) Preferred.** Add a nullable column `style_json` on `invoice_templates`. This is a Drift migration; follow the project's schema-number convention.
- **(b) No-migration fallback.** Put the `theme` key inside the table `columnsJson.style`. It travels with the existing writer and export, but it is semantically odd.

---

## 3. Design spec: the professional ready-template set

### 3.0 Global conventions (all files)

- **Format:** `schemaVersion: 2`, `layoutVersion: 2`. Every element is fully positioned (`bandId`, `xMm`, `yMm`, `wMm`, `hMm`). Margins and `bandHeights` are explicit.
- **Coordinates:** `x` from the **start edge** of the content box (right side in RTL); `y` from the band top; all values in mm.
- **Columns** are listed start→end (right→left on paper). **`flex` = mm**, and every column set below sums exactly to the content width.
- **Text alignment:** `start` for labels and Arabic text, `end` for amounts, `center` for titles.
- **Totals and payment rows** are two elements: a static label at start plus a value at end, both with the same `condition`.
- **Money:** 3 decimals (JOD). Columns use `decimals: 3`; see analysis D21 for `kReceiptDecimalPlaces`.
- **Colour roles** (`@accent` and friends) require G6. Until G6 lands, the generator writes the literal hex.
- **Thermal ink rules:**
  - No solid fills on table headers. White-on-black failed on paper before (`template_items_table.dart:158-169`).
  - Emphasis comes from bold text, 0.8–1.2 pt frames and double rules.
  - The single exception is the optional solid "total bar" in T80-B, which is flagged for printer validation.
  - Minimum font: 7.5 pt on 58 mm, 8 pt on 80 mm.
- **Accent palette** for the theme picker (G6):

| Name | accent | accentSoft (≈10 % tint) | accentInk |
|---|---|---|---|
| كحلي Navy (default) | `#1F4E79` | `#E8EEF5` | `#FFFFFF` |
| زمردي Teal | `#0F766E` | `#E6F2F1` | `#FFFFFF` |
| عنابي Burgundy | `#9F1239` | `#F6E7EB` | `#FFFFFF` |
| برتقالي محروق Orange | `#C2410C` | `#F9ECE6` | `#FFFFFF` |
| فحمي Charcoal | `#374151` | `#EBECEE` | `#FFFFFF` |
| ذهبي Gold | `#A16207` | `#F5EFE6` | `#FFFFFF` |
| بنفسجي Violet | `#6D28D9` | `#F0EAFB` | `#FFFFFF` |
| أسود Mono (thermal/forced) | `#111111` | `#F2F2F2` | `#FFFFFF` |

- **Neutrals:** ink `#111827`, muted `#6B7280`, rule `#9CA3AF`, hairline `#E5E7EB`, classic header fill `#E5E7EB`, owed/red `#B42318`.

**Printable geometry:**

| Paper | Page (engine) | Margins T/R/B/L | Content W × H |
|---|---|---|---|
| A4 | 210 × 297 | 10/10/10/10 (Minimal uses 12/14/12/14) | 190 × 277 (Minimal 182 × 273) |
| A5 | 148 × 210 | 7/7/7/7 | 134 × 196 |
| 80 mm | 72 × ∞ (paperWidth − 8) | 2/2/6/2 | **68** × ∞ |
| 58 mm | 50 × ∞ | 2/2/6/2 | **46** × ∞ |

> ⚠️ **58 mm risk, human check:** a 58 mm head prints about **48 mm** (384 dots at 203 dpi), but the engine page is 50 mm. A driver that does not scale will clip about 1 mm per side. Keep nothing critical within 1 mm of the content edge, and verify on paper.

### 3.1 Style families (sales invoice / فاتورة مبيعات)

| Code | Name (UI) | Character | Papers |
|---|---|---|---|
| **CL** | كلاسيكي بإطار (Classic bordered) | Full grid, grey header, framed totals box, boxed party | A4, A5, 80, 58 |
| **MD** | عصري بشريط لوني (Modern accent band) | Accent band header, accent table header with white text, zebra, total "pill" | A4, A5, 80 (bold-mono variant) |
| **MN** | بسيط أنيق (Minimal clean) | Generous whitespace, hairlines, no verticals, big total under a double rule | A4, A5, 80, 58 |
| **TX** | ضريبي مفصّل (Detailed tax) | Seller/buyer tax numbers, tax column, tax summary, prominent fiscal QR, bilingual | A4, 80 |
| **CP** | مضغوط / تجزئة (Compact retail / express) | Dense, paper-saving, stacked item rows on thermal | A5, 80, 58 (two 58 variants) |

That makes 17 sales designs: A4 = CL, MD, MN, TX; A5 = CL, MD, MN, CP; 80 = CL, MD, MN, TX, CP; 58 = CL, MN, CP-stacked, CP-flat.

---

### 3.2 A4 designs (content 190 × 277)

#### A4-CL — كلاسيكي بإطار

Margins are 10 on all sides. Bands: header 38 (repeat), party 26, details ≥120, totals 52, footer 34 (pinned). Sum 270 ≤ 277.

**Header (38):**

| Element | content / text | x | y | w | h | font | style |
|---|---|---|---|---|---|---|---|
| logo | `logo` | 0 | 0 | 28 | 28 | — | contain |
| company name | `company_name` | 32 | 1 | 88 | 8 | 16 B, start | ink |
| EN name | `company_name_en` | 32 | 9 | 88 | 5 | 9, start | muted |
| address | `company_address` | 32 | 14.5 | 88 | 4.5 | 8 | — |
| phone | `company_phone` label «هاتف» | 32 | 19 | 44 | 4.5 | 8 | — |
| tax no. | `company_tax_number` label «الرقم الضريبي» | 76 | 19 | 44 | 4.5 | 8 | — |
| CR | `company_cr_number` label «س.ت» | 32 | 23.5 | 88 | 4.5 | 8 | — |
| title box | rect | 124 | 0 | 66 | 16 | — | G1: border 0.8 pt ink, fill `#E5E7EB`, radius 1.5 |
| title AR | text «فاتورة مبيعات» | 124 | 1 | 66 | 8.5 | 15 B, center | — |
| title EN | text «SALES INVOICE» | 124 | 9.5 | 66 | 5.5 | 9 B, center | muted |
| meta frame | rect | 124 | 18 | 66 | 18 | — | border 0.5 rule |
| inv no. | label «رقم الفاتورة» / `invoice_number` | 126 / 156 | 18.5 | 30 / 32 | 5.5 | 8.5 / 9 B | start / end |
| date | «التاريخ» / `date` | 126 / 156 | 24.5 | 30 / 32 | 5.5 | 8.5 | — |
| time | «الوقت» / `time` | 126 / 156 | 30 | 30 / 32 | 5.5 | 8.5 | — |
| rule | line | 0 | 37.3 | 190 | 0.7 | — | 0.8 pt ink |

**Party (26):**
- Card 1 (customer): rect at x=0, y=2, w=116, h=22, border 0.5, radius 1.5.
  - Chip «العميل · Bill to»: x=0, y=2, w=116, h=6, fs 8.5 B, fill `#F3F4F6`.
  - `customer_name`: x=2, y=9, w=112, h=5.5, fs 10 B.
  - `customer_phone` «هاتف»: x=2, y=14.5, w=55, h=4.5, fs 8.5.
  - `customer_tax_number` «الرقم الضريبي» (G8): x=59, y=14.5, w=55, h=4.5.
  - `customer_address` «العنوان»: x=2, y=19, w=112, h=4.5.
- Card 2 (sale details): rect at x=120, y=2, w=70, h=22.
  - Chip «تفاصيل البيع»: h=6.
  - `payment_method` «الدفع»: y=9.
  - `sale_type` «نوع البيع»: y=13.5.
  - `cashier_name` «الكاشير»: y=18.
  - All at x=122, w=66, h=4.5, fs 8.5.

**Details (≥120): items table**

| م | الكود | الصنف | الوحدة | الكمية | السعر | الخصم | الإجمالي | Σ |
|---|---|---|---|---|---|---|---|---|
| 8 | 20 | 62 | 14 | 16 | 22 | 18 | 30 | **190** |

- Style: `outerBorder:true, horizontalLines:true, verticalLines:true, lineWidth:0.6, lineColorHex:#6B7280, headerBackgroundHex:#E5E7EB, headerTextHex:#111827 (G2), headerFontSize:9, fontSize:9, rowHeightMm:7, headerRowHeightMm:10, bilingualHeaders:true, cellPaddingMm:1.5, autoRowHeight:true (G4)`.
- Alignment: name `start`; numbers `end`; م/unit `center`.

**Totals (52):**
- End side, totals box: rect at x=112, y=3, w=78, h=40, border 0.6.
  - Rows h=6.5: `subtotal` «المجموع الفرعي» y=4; `discount` «الخصم» y=10.5 (cond `discount > 0`); `tax_amount` «ضريبة المبيعات» y=17; `delivery_fee` «التوصيل» y=23.5 (cond `> 0`); all in stack G5.
  - Labels at x=114, w=40, fs 9, start. Values at x=154, w=34, fs 9.5, end.
  - Total bar: rect x=112, y=31, w=78, h=12, fill `#E5E7EB`, top border 1 pt. Label «الإجمالي المستحق» fs 10.5 B at x=114; `total` fs 13 B, end, x=150, w=38.
- Start side:
  - Amount in words: rect x=0, y=3, w=106, h=9, fill `#F9FAFB`. «فقط:» plus `amount_in_words` (G8), fs 8.5, x=2, w=102.
  - Payment card: rect x=0, y=14, w=106, h=29. Chip «تفاصيل الدفع» h=6.
  - Payment rows in 2 columns (col A x=2, col B x=55, each w=49, label 27 + value 22, h=5, fs 8.5). Each row has the condition `> 0`:

| Row y | Col A | Col B |
|---|---|---|
| 21 | `cash_paid` «نقداً» | `bank_paid` «بنك/بطاقة» |
| 26 | `click_paid` «كليك» | `paid_total` «المدفوع» (bold) |
| 31 | `remaining` «المتبقي» (bold `#B42318`, cond `remaining > 0`) | `change` «الباقي للعميل» (cond `change > 0`) |

  - `notes` «ملاحظات»: x=0, y=44, w=190, h=7, fs 8.

**Footer (34, pinned):**
- Rule y=0, 0.5 pt.
- `sales_invoice_footer_note` (owner free text, e.g. «البضاعة المباعة لا ترد ولا تستبدل بعد 3 أيام»): x=0, y=3, w=128, h=10, fs 8.5.
- Signature lines: y=19, w=55, at x=0 and x=66. Labels «توقيع المستلم» and «الختم والتوقيع» at y=20, h=4.5, fs 8, center.
- `qr_code`: x=164, y=2, w=26, h=26.
- Thank-you «شكراً لتعاملكم معنا · Thank you for your business»: x=0, y=26, w=160, h=4.5, fs 8.5, center.
- `page_number` (G8) «صفحة 1 من 1»: x=0, y=30, w=40, h=4, fs 7, start, muted.

#### A4-MD — عصري بشريط لوني

Margins 10. Bands: header 42, party 24, details ≥125, totals 48, footer 30. Sum 269.

**Header (42):**

| Element | x | y | w | h | font | style |
|---|---|---|---|---|---|---|
| band rect | 0 | 0 | 190 | 30 | — | fill `@accent`, radius 3 |
| logo plate rect | 3 | 3 | 24 | 24 | — | fill `#FFFFFF`, radius 3 |
| `logo` | 4 | 4 | 22 | 22 | — | — |
| `company_name` | 31 | 4 | 96 | 9 | 18 B, start | colour `@accentInk` |
| `company_name_en` | 31 | 13 | 96 | 5 | 9 | `@accentInk` (80 %) |
| `company_address` | 31 | 18.5 | 96 | 4.5 | 8 | `@accentInk` |
| `company_phone` «هاتف» / `company_tax_number` «ض.» | 31 / 79 | 23 | 48 / 48 | 4.5 | 8 | `@accentInk` |
| title «فاتورة» | 130 | 4 | 57 | 12 | 22 B, end | `@accentInk` |
| «INVOICE» | 130 | 16 | 57 | 6 | 10 B, end | `@accentInk` |
| chip 1 rect + «رقم الفاتورة» + `invoice_number` | 0 | 32 | 62 | 9 | 7 muted / 9.5 B | fill `@accentSoft`, radius 2; label h=3.5 at y=32.5, value h=4.5 at y=36.5 |
| chip 2 «التاريخ» + `date` | 64 | 32 | 62 | 9 | same | same |
| chip 3 «طريقة الدفع» + `payment_method` | 128 | 32 | 62 | 9 | same | same |

**Party (24):**
- Start side: «فاتورة إلى · Bill to» at x=0, y=2, w=110, h=4.5, fs 8 B, colour `@accent`. Then `customer_name` at y=7, h=6, fs 12 B; `customer_phone` at y=13.5, w=55, fs 8.5; `customer_address` at y=18, w=110, fs 8.5.
- End side: «أُعدّت بواسطة» at x=120, y=2, w=70, fs 8 muted; `cashier_name` at y=7, fs 10 B; `sale_type` at y=13.5, fs 8.5.

**Details:**

| م | الصنف | الكمية | السعر | الخصم | الإجمالي | Σ |
|---|---|---|---|---|---|---|
| 8 | 78 | 18 | 26 | 24 | 36 | **190** |

- Style: `outerBorder:false, horizontalLines:true, verticalLines:false, lineWidth:0.4, lineColorHex:#E5E7EB, headerBackgroundHex:@accent, headerTextHex:@accentInk, zebraHex:@accentSoft, headerFontSize:9, fontSize:9.5, rowHeightMm:7.5, headerRowHeightMm:10, bilingualHeaders:true, autoRowHeight:true`.

**Totals (48):**
- End side: stack x=118, w=72. Rows h=6 at y=2/8/14/20: subtotal; discount (cond); tax; delivery (cond). Labels fs 9 muted; values fs 9.5 end.
- Total pill: rect x=118, y=27, w=72, h=12, fill `@accent`, radius 2. «الإجمالي» fs 10 B `@accentInk` at x=121; `total` fs 15 B end in `@accentInk`.
- Start side: payment card rect x=0, y=2, w=110, h=37, fill `#F8FAFC`, radius 2. Title «الدفع» fs 8.5 B `@accent`, then the same 3×2 payment grid as A4-CL (y=9/15/21, col A x=3, col B x=56, w=50).
- Amount in words: x=0, y=41, w=190, h=5, fs 8, muted.

**Footer (30):**
- `qr_code`: x=0, y=2, w=24, h=24.
- Footer note: x=28, y=3, w=130, h=10, fs 8.5.
- Thank-you: x=28, y=15, w=130, h=5, fs 9 B, `@accent`.
- `page_number`: x=160, y=15, w=30, fs 7, end.
- Accent bar: rect x=0, y=27, w=190, h=1.5, fill `@accent`.

#### A4-MN — بسيط أنيق

Margins 12/14/12/14, so content is 182. Bands: header 32, party 22, details ≥130, totals 42, footer 24. Sum 250.

**Header (32):**
- `company_name`: x=0, y=0, w=110, h=7, fs 15 B.
- `company_address`: y=8, fs 8, muted.
- `company_phone` and `company_tax_number`: y=12.5, w=55/55, fs 8, muted.
- `logo`: x=154, y=0, w=28, h=18.
- Title «فاتورة»: x=0, y=20, w=90, h=10, fs 22 B.
- On the end side at x=100, w=82, align end: `invoice_number` «رقم» at y=20.5, fs 9 B; `date` at y=25.5, fs 9.
- Hairline at y=31.5, w=182, 0.3 pt `#D1D5DB`.

**Party (22):**
- «إلى»: y=2, fs 7.5, muted.
- `customer_name`: y=6, h=6, fs 11 B.
- `customer_phone` / `customer_address`: y=12.5, w=90/90, fs 8.5.
- End side: `payment_method`, `cashier_name` at fs 8.5, muted.

**Details:**

| الصنف | الكمية | السعر | الإجمالي | Σ |
|---|---|---|---|---|
| 92 | 20 | 30 | 40 | **182** |

- Style: `outer:false, horizontal:true, vertical:false, lineWidth:0.3, lineColorHex:#E5E7EB, headerRuleWidth:0.9 (G2) #111827, headerBackgroundHex:null, headerTextHex:#6B7280, headerFontSize:8, fontSize:9.5, rowHeightMm:8, bilingualHeaders:false`.

**Totals (42):**
- End stack: x=102, w=80, rows h=6.5 at y=2/8.5/15/21.5 (subtotal, discount cond, tax, delivery cond).
- Double rule (G3) at y=28.5, w=80, 0.8 pt.
- «الإجمالي» fs 11 B and `total` fs 16 B, end, at y=30, h=9.
- Start side: plain text rows fs 8.5, muted: `cash_paid`, `bank_paid`, `paid_total`, `change` / `remaining`, each conditional, h=5, at y=2/7/12/17, w=90.

**Footer (24):** footer note centred, fs 8, muted, y=4; `qr_code` x=160, y=0, w=22, h=22; `page_number` y=19, fs 7.

#### A4-TX — فاتورة ضريبية مفصّلة (Detailed tax, JoFotara-ready)

Margins 10. Bands: header 36, party 30, info 10, details ≥110, totals 58, footer 30. Sum 274 ≤ 277.

- **Header:** same as A4-CL, but the title is «فاتورة ضريبية» / «TAX INVOICE».
- **Party:**
  - Two cards, w=93 each, at x=0 and x=97, h=28.
  - Seller card «البائع · Seller»: `company_name`, `company_tax_number`, `company_cr_number`, `company_address`.
  - Buyer card «المشتري · Buyer»: `customer_name`, `customer_tax_number` (G8), `customer_phone`, `customer_address`.
  - Rows h=5, fs 8.5; chip h=6 with fill `#F3F4F6`.
- **Info (10):** five meta cells, each w=38 (sum 190), each with a rect border 0.5. Cells: `invoice_number` «رقم الفاتورة», `date`, `time`, `payment_method`, `sale_type`. Label fs 7 muted at y=0.5; value fs 8.5 B at y=4.5.

**Details:**

| م | الكود | الصنف | الوحدة | الكمية | السعر | الخصم | الضريبة | الإجمالي | Σ |
|---|---|---|---|---|---|---|---|---|---|
| 7 | 18 | 50 | 12 | 14 | 20 | 16 | 21 | 32 | **190** |

- Style: as A4-CL, but `fontSize:8.5`, `headerFontSize:8.5`, `bilingualHeaders:true`.

**Totals (58):**
- End side: box x=112, w=78. Rows h=6: «الإجمالي قبل الخصم» `subtotal`; «الخصم» `discount`; «المبلغ الخاضع للضريبة» `taxable_amount` (G8); «ضريبة المبيعات 16%» `tax_amount`.
- Total bar at y=27, h=12, fill `#E5E7EB`: «الإجمالي شامل الضريبة · Total incl. VAT» and `total` fs 13 B.
- Start side:
  - «ملخص الضريبة · Tax summary» box x=0, y=2, w=106, h=22, containing `tax_breakdown` (G8, multi-line «16%: خاضع 527.38 · ضريبة 84.38»), fs 8.
  - `amount_in_words`: y=26, h=9.
  - `payment_breakdown`: y=37, h=6.
  - `change` / `remaining`: y=44, h=5, conditional.

**Footer (30):**
- `qr_code`: x=0, y=1, w=28, h=28. The fiscal payload; the non-fiscal disclaimer is automatic.
- Footer note: x=32, w=100.
- Signatures: x=136, w=54.
- `page_number`.

---

### 3.3 A5 designs (148 × 210, margins 7, content 134 × 196)

#### A5-CL — كلاسيكي بإطار

Bands: header 30, party 16, details ≥80, totals 40, footer 24. Sum 190.

**Header (30):**

| Element | x | y | w | h | font |
|---|---|---|---|---|---|
| `logo` | 0 | 0 | 20 | 20 | — |
| `company_name` | 23 | 0 | 62 | 7 | 13 B |
| `company_address` | 23 | 7.5 | 62 | 4 | 7.5 |
| `company_phone` «هاتف» | 23 | 11.5 | 62 | 4 | 7.5 |
| `company_tax_number` «ض.» | 23 | 15.5 | 62 | 4 | 7.5 |
| title rect (border 0.8, fill `#E5E7EB`, r 1.5) | 88 | 0 | 46 | 12 | — |
| «فاتورة مبيعات» / «SALES INVOICE» | 88 | 0.5 / 7 | 46 | 6.5 / 4.5 | 12 B / 7 |
| «رقم» + `invoice_number` | 88 / 106 | 13.5 | 18 / 28 | 5 | 8 / 8.5 B |
| «التاريخ» + `date` | 88 / 106 | 18.5 | 18 / 28 | 5 | 8 |
| «الوقت» + `time` | 88 / 106 | 23.5 | 18 / 28 | 5 | 8 |
| rule | 0 | 29.3 | 134 | 0.5 | 0.8 pt |

**Party (16):**
- Rect x=0, y=1, w=134, h=14, border 0.5.
- `customer_name` «العميل»: x=2, y=2, w=80, h=5, fs 9 B.
- `customer_phone`: x=84, y=2, w=48.
- `customer_address`: x=2, y=8, w=80, fs 8.
- `payment_method`: x=84, y=8, w=48, fs 8.

**Details:**

| م | الصنف | الكمية | السعر | الخصم | الإجمالي | Σ |
|---|---|---|---|---|---|---|
| 6 | 54 | 14 | 20 | 14 | 26 | **134** |

- Style: grid with `lineWidth:0.5 #6B7280`, header `#E5E7EB`, `headerFontSize:8`, `fontSize:8.5`, `rowHeightMm:6`, `headerRowHeightMm:8.5`, `bilingualHeaders:true`, `autoRowHeight`.

**Totals (40):**
- End box: x=76, y=1, w=58, h=28, border 0.6. Rows h=5.5 at y=2/7.5/13: subtotal, discount cond, tax. Labels at x=78, w=30; values at x=108, w=24, end.
- Total bar: y=19.5, h=9, fill `#E5E7EB`, `total` fs 11 B.
- Start side: payment grid x=0, w=72, two columns of w=35.5, h=5, rows at y=2/7/12:
  - cash / bank
  - click / paid
  - remaining (red) / change
- `amount_in_words`: x=0, y=30, w=134, h=8, fs 7.5.

**Footer (24):** `qr_code` x=114, y=2, w=20, h=20; footer note x=0, y=2, w=110, h=9, fs 7.5; thank-you y=12, fs 8, center; `page_number` y=19, fs 6.5.

#### A5-MD — عصري

- **Header (34):**
  - Band rect x=0, y=0, w=134, h=20, fill `@accent`, r 2.5.
  - Logo plate x=2.5, y=2.5, w=15, h=15.
  - `company_name` x=21, y=3, w=70, h=7, fs 13 B, `@accentInk`.
  - Phone/address x=21, y=10.5/14.5, fs 7.5, `@accentInk`.
  - «فاتورة» x=94, y=3, w=38, h=9, fs 16 B, end, `@accentInk`.
  - Chips at y=22, h=9, widths 44/44/44 at x=0/45/90 (gaps 1 → sum 134), fill `@accentSoft`: «رقم», «التاريخ», «الدفع».
- **Party (14):** «إلى»/customer as in A4-MD, scaled. Name fs 10 B.

**Details:**

| الصنف | الكمية | السعر | الإجمالي | Σ |
|---|---|---|---|---|
| 62 | 16 | 24 | 32 | **134** |

- Style: no verticals, rows 0.3 `#E5E7EB`, header fill `@accent` with white text, zebra `@accentSoft`, fs 8.5, row 6.5.
- **Totals (36):** end stack x=74, w=60; pill y=21, h=10, fill `@accent`, `total` fs 12 B. Start: payment card w=70, fill `#F8FAFC`.
- **Footer (22):** QR 18 at start, note, accent bar 1.2 at the bottom.

#### A5-MN — بسيط

Columns:

| الصنف | الكمية | السعر | الإجمالي | Σ |
|---|---|---|---|---|
| 66 | 16 | 22 | 30 | **134** |

Hairline rows, header underline 0.9, title «فاتورة» fs 18 B, total fs 13 B under a double rule. Otherwise A4-MN scaled by 0.7.

#### A5-CP — مضغوط للتجزئة (half-sheet retail)

- Header 20 (one line): logo 14×14; name fs 11 B; phone/tax fs 7; inv/date at the end side fs 7.5.
- Party 8 (one line): «العميل:» name · phone.

| م | الكود | الصنف | الكمية | السعر | الإجمالي | Σ |
|---|---|---|---|---|---|---|
| 6 | 18 | 50 | 14 | 20 | 26 | **134** |

- Style: grid 0.4, header `#EEEEEE`, fs 8, row 5.5.
- Totals 26: a single row of three framed cells at y=0, h=9, w=44/45/45: «الفرعي», «الضريبة», «الإجمالي» (bold, filled). Payment line `payment_breakdown` y=11, fs 7.5; `change`/`remaining` y=16.
- Footer 16: note and QR 14.

---

### 3.4 80 mm designs (page 72, margins 2/2/6/2, content 68)

Common thermal header block, used by CL, MN and TX unless stated:

| Element | x | y | w | h | font | note |
|---|---|---|---|---|---|---|
| `logo` (cond `has_logo == 1`, G11) | 24 | 0 | 20 | 12 | — | centred |
| `company_name` | 0 | 12.5 | 68 | 6 | 12 B, center | — |
| `company_address` | 0 | 18.5 | 68 | 4 | 8, center | — |
| `company_phone` «هاتف» | 0 | 22.5 | 34 | 4 | 8, start | — |
| `company_tax_number` «ض.» | 34 | 22.5 | 34 | 4 | 8, end | — |
| rule | 0 | 27.2 | 68 | 0.5 | — | 0.5 pt solid (CL) / dashed (MN, G3) |

Header band = 28. Until G11 lands, ship logo-less variants: shift y by −12.5, giving a 15.5 header.

#### T80-CL — كلاسيكي بجدول

- **Info (23):**
  - Title rect x=0, y=1, w=68, h=7, border 0.8 pt. «فاتورة مبيعات · SALES INVOICE» fs 9.5 B, center.
  - `invoice_number` «رقم»: x=0, y=9, w=40, h=4.5, fs 8.5 B, start.
  - `date`: x=40, y=9, w=28, fs 8, end.
  - `cashier_name` «الكاشير»: x=0, y=13.5, w=40, fs 8.
  - `time`: x=40, y=13.5, w=28, end.
  - `customer_name` «العميل»: x=0, y=18, w=68, h=4.5, fs 8.5.

**Details (≥20):**

| الصنف | الكمية | السعر | الإجمالي | Σ |
|---|---|---|---|---|
| 30 | 10 | 13 | 15 | **68** |

- Style: `outerBorder:true, horizontalLines:true, verticalLines:true, lineWidth:0.5, lineColorHex:#000000, headerBackgroundHex:null, headerFontSize:8.5, fontSize:8.5, rowHeightMm:5.5, headerRowHeightMm:6, autoRowHeight:true (G4)`.

**Totals (32):**
- Stack rows h=5, label at x=0, w=40, start; value at x=40, w=28, end; fs 8.5:
  - `subtotal` «المجموع» y=1
  - `discount` «الخصم» y=6 (cond)
  - `tax_amount` «ضريبة 16%» y=11
  - `delivery_fee` «التوصيل» y=16 (cond)
- Total frame: rect x=0, y=21.5, w=68, h=9, border **1.2 pt** black (G3). «الإجمالي» fs 10 B at x=1, w=30; `total` fs 13 B at x=31, w=36, end.

**Footer (66):**
- Payment rows h=4.5, fs 8.5, label w=40 / value w=28; each `> 0`:
  - `cash_paid` «نقداً» y=1
  - `bank_paid` «بطاقة/بنك» y=5.5
  - `click_paid` «كليك» y=10
- `paid_total` «المدفوع» y=14.5, B.
- **Same slot at y=19 (mutually exclusive):** `change` «الباقي للعميل» (cond `change > 0`, B) or `remaining` «المتبقي آجل» (cond `remaining > 0`, B).
- Rule y=24.5.
- `qr_code`: x=20, y=26, w=28, h=28 (the disclaimer takes the bottom 20 %).
- `sales_invoice_footer_note`: x=0, y=55, w=68, h=6.5, fs 7.5, center (2 lines need G4-text or h=6.5).
- «شكراً لزيارتكم · Thank you»: y=61.5, h=4.5, fs 8.5 B, center.

#### T80-MD — عصري جريء (bold mono; the accent is ignored on thermal)

- **Header:**
  - `company_name` fs 15 B centred.
  - Below it a **double rule** (G3): 0.9 pt plus a 0.3 pt line 0.8 mm apart.
  - Title as white text in a solid black bar: rect x=0, y=…, w=68, h=7, fill `#000000`, text `#FFFFFF`. ⚠️ Human validation on 2+ printer models. Fall back to a frame if fill quality is poor.

**Details:**

| الصنف | الكمية | السعر | الإجمالي | Σ |
|---|---|---|---|---|
| 34 | 9 | 12 | 13 | **68** |

- Style: `horizontalLines:true` 0.3, `headerRuleWidth:1.0`, no verticals, no outer, fs 9, header 8.5 B, row 6, `autoRowHeight`.
- **Total:** solid black bar h=10 with white `total` fs 14 B (same ⚠️). Payment rows as in T80-CL.

#### T80-MN — بسيط بخطوط متقطعة

- Separators are dashed 0.4 pt (G3). No table rules.

| الصنف | الكمية | السعر | الإجمالي | Σ |
|---|---|---|---|---|
| 32 | 9 | 12 | 15 | **68** |

- Style: all lines false; `headerRuleWidth:0.6 dashed`; fs 8.5, row 5.5.
- Total: «الإجمالي» left/right at fs 14 B between two dashed rules. No box.

#### T80-TX — ضريبي مفصّل

- Info adds `customer_tax_number` «الرقم الضريبي للمشتري» (G8) and `invoice_type_label`.

| الصنف | الكمية | السعر | الضريبة | الإجمالي | Σ |
|---|---|---|---|---|---|
| 26 | 9 | 11 | 9 | 13 | **68** |

- Style: grid 0.4, fs 8, header 8 B, row 5.5, `autoRowHeight`.
- Totals add `taxable_amount` and `tax_breakdown` (fs 7.5).
- QR 32×32 at x=18. Fiscal QR scannability needs a human check at that size.

#### T80-CP — سريع (express / stacked rows)

- Header 15 (no logo): name fs 12 B, plus phone fs 8.
- Info 9: `invoice_number` · `date` `time` on one line, fs 8.
- Details with `style.itemLayout:"stacked"` (G4b, reuses the narrow 2-line layout): line 1 is the name over the full 68 mm; line 2 is «2 × 125.500» at the start and the total at the end. Columns `name 68 | quantity 20 | price 22 | total 26` (stacked mode places its own geometry [H]; `layout_engine.dart:200` `_compactQuantityPriceFraction`). Separator 0.3 between items.
- Totals 18: `total` fs 13 B only, plus discount/tax conditional.
- Footer 20: `change`/`remaining` slot, thank-you. QR optional (cond `qr_code != ''`).

---

### 3.5 58 mm designs (page 50, margins 2/2/6/2, content 46)

Common header (26):

| Element | x | y | w | h | font |
|---|---|---|---|---|---|
| `logo` (cond `has_logo`) | 13 | 0 | 20 | 10 | — |
| `company_name` | 0 | 10.5 | 46 | 5.5 | 11 B, center |
| `company_address` | 0 | 16 | 46 | 3.5 | 7.5, center |
| `company_phone` | 0 | 19.5 | 46 | 3.5 | 7.5, center |
| `company_tax_number` «ض.» | 0 | 23 | 46 | 3 | 7.5, center |
| rule | 0 | 25.8 | 46 | 0.4 | — |

#### T58-CL — كلاسيكي (auto stacked)

- **Info (21):**
  - Title rect x=0, y=1, w=46, h=6, border 0.8: «فاتورة مبيعات» fs 9 B, center.
  - `invoice_number` «رقم»: y=8, w=46, h=4.5, fs 8 B (w=46 stops the 3-line wrap seen in W4).
  - `date`: x=0, w=23, start; `time`: x=23, w=23, end; both at y=12.5, fs 7.5.
  - `cashier_name` «الكاشير»: y=16.5, fs 7.5.
- **Details:** columns `name | quantity | price | total` with flex 46/12/16/18. The narrow stacked layout engages automatically (content 46 ≤ 52). Style: `horizontalLines:true` 0.4 black, outer/vertical false, `fontSize:8`, `headerFontSize:7.5`, `rowHeightMm:4.5`.
- **Totals (30):**
  - Rows h=4.5, label at x=0, w=26; value at x=26, w=20, end; fs 8: subtotal y=1, discount y=5.5 (cond), tax y=10, delivery y=14.5 (cond).
  - Total frame: rect y=19.5, h=7.5, border 1.0. «الإجمالي» fs 9 B; `total` fs 11 B, end.
- **Footer (62):**
  - Payment rows h=4.5, fs 8: cash, bank, click, paid at y=1/5.5/10/14.5. `change`/`remaining` share the slot at y=19.
  - Rule y=24.
  - `qr_code`: x=10, y=25.5, w=26, h=26.
  - Footer note: y=52, h=6, fs 7, center.
  - Thank-you: y=58, h=4, fs 7.5 B.

#### T58-FL — مسطّح ٣ أعمدة (flat; no price column, so the stacked mode does not engage)

| الصنف | الكمية | الإجمالي | Σ |
|---|---|---|---|
| 24 | 8 | 14 | **46** |

- Style: horizontal lines 0.3, fs 7.5, header 7.5 B, row 5, `autoRowHeight` (G4). For groceries with short names.

#### T58-MN — بسيط

Dashed separators (G3), no frames, and `total` fs 12 B between dashed rules. Header without the CR line.

#### T58-CP — سريع (paper saver)

- Header 12: name fs 10 B, phone fs 7.
- Info 5: `invoice_number` · `date` on one line, fs 7.5.
- Stacked rows; total fs 11 B.
- No QR unless fiscal (`qr_code` empty means it is dropped automatically).
- Footer 8: thank-you only.

---

### 3.6 Document variants (derived by the generator from the sales spec)

| Variant | Category / doc type | Papers × styles | Title AR · EN | Deltas from the sales spec |
|---|---|---|---|---|
| مرتجع مبيعات | `sales_return` | A4/A5/80/58 × CL, MD | «إشعار مرتجع مبيعات · SALES RETURN» | See below |
| فاتورة مشتريات | `purchase` | A4/A5/80/58 × CL, MD | «فاتورة مشتريات · PURCHASE INVOICE» | See below |
| مرتجع مشتريات | **`purchase_return`** (fixes W7) | A4/A5/80 × CL | «مرتجع مشتريات · PURCHASE RETURN» | As purchase; watermark «مرتجع»; refund rows |
| عرض سعر | `quotation` (not wired, `template_resolver.dart:170-173`) | A4/A5 × CL, MD | «عرض سعر · QUOTATION» | See below |
| سند قبض / صرف | (vouchers are printed by `vouchers_pdf_generator.dart`, outside templates) | A5 × CL | «سند قبض · RECEIPT VOUCHER» | See below |

- **Sales return:**
  - Meta adds `original_invoice_number` «الفاتورة الأصلية» (G8).
  - Watermark «مرتجع» (G10, 60 pt, 8 % grey; A4/A5 only).
  - Total label «إجمالي المرتجع».
  - The payment block becomes «المُعاد نقداً» `cash_amount` and «المُعاد للبنك» `bank_amount`. No change or remaining.
  - Footer note «تم استلام البضاعة المرتجعة بحالة سليمة».
  - Signatures: customer and cashier.
- **Purchase invoice:**
  - The party card becomes «المورد · Supplier» with `supplier_name`.
  - Columns add الكود; «السعر» becomes «التكلفة».
  - No QR.
  - Signatures «المستلم / أمين المستودع».
  - Payment rows «المدفوع للمورد» and «المتبقي للمورد».
- **Quotation:**
  - `valid_until` «صالح حتى» (G8).
  - No payment block.
  - A terms box (free text, 3 lines, fs 8) and a signature.
  - **Build the design now; ship it once the doc type is wired.**
- **Receipt voucher:**
  - Fields: voucher no., date, party, amount box (fs 16 B, framed), `amount_in_words`, method, «وذلك عن», two signatures.
  - **Needs voucher token wiring first (P3).** Until then, keep the current static form.

Kitchen, shift closing and statements are **out of scope** for this set; keep the current files.

**Library naming:** «{style} · {doc} · {paper}», e.g. «كلاسيكي بإطار · فاتورة مبيعات · A4». This avoids clashing with existing names, which matters because deployment matches on name and category (`ready_template_deployment.dart:373-376`).

---

## 4. Gaps to close first, migration, library, theme, tests

### 4.1 Ordered gap list (all opt-in: the 25 existing goldens must stay byte-identical)

| Order | Gap | Effort | Why first |
|---|---|---|---|
| 1 | **G12** Upgrade path keeps `bandHeights`/`margins`; "untouched" check for authored positions | 0.5 d | Without it, the first in-place upgrade of a new seed corrupts it |
| 2 | **G1** Element fill/border/radius (no migration; existing columns plus `extraStyles`) | 2–3 d (painter, plan, pipeline, writer, export, fingerprint, editor panel) | Unlocks the totals box, chips, accent band and title box |
| 3 | **G2** Header text colour, zebra, `headerRuleWidth`, bilingual-bg bug, honour `cellPaddingMm` | 1 d | Unlocks the MD/MN tables |
| 4 | **G3** Line stroke width and dash/double | 0.5–1 d | Thermal look |
| 5 | **G4** `autoRowHeight` (measured name wrap) and `itemLayout:"stacked"` on 80 mm | 2–3 d | Long Arabic names: the most common real-paper failure |
| 6 | **G5** Collapsible stack | 1.5 d | Totals/payment without holes |
| 7 | **G8** Tokens: `page_number`/`page_count` (bug), `amount_in_words` (JOD/fils تفقيط), `customer_tax_number`, `original_invoice_number`, `taxable_amount`, `tax_breakdown`, `items_count`/`total_quantity`, `has_logo` (G11) | 2–3 d (plumbing through print data) | Tax and return correctness |
| 8 | **G6+G7** Theme (`@roles`) plus font family; `style_json` column migration | 2 d | Theme picker |
| 9 | **G9** Bilingual labels; **G10** watermark | 1 d each | Polish |

**Without G1–G5** the set can still ship a reduced "v0", since the table grid and fonts already work. But the boxes, accent band and zebra would be missing, so do not ship the MD family before G1/G2.

### 4.2 Migration and deployment (never overwrite user work)

Current mechanism [V], in `ready_template_deployment.dart`:
- **Delivery log:** keys in `app_settings.ready_templates_delivered` (:41, :346-350), so deleted templates are never resurrected.
- **Upgrades** (`kReadyTemplateUpgrades`, :77-118): replace in place only when the fingerprint is in `legacyFingerprints` and positions are derived (:418-429). Otherwise a copy named `copyName` is added (:430-451).
- **Additions** (`kReadyTemplateAdditions`, :121-128): imported if no template has the same name and category; deferred behind seed guards (:379-389).

Proposed extension:
1. **Catalog file** `assets/invoice_templates/ready/catalog.json`, entries like `{key:"cl.sales.a4", rev:1, file:"ready/cl_sales_a4.json", family:"CL", doc:"sales_invoice", category:"invoice", paper:"A4", install:"gallery|auto"}`.
   - New files live in `assets/invoice_templates/ready/`, so the old 25 stay untouched.
   - Register the folder in `pubspec.yaml` assets, and extend `template_files_are_complete_test` to the catalog.
2. **Install registry** (no schema change): `app_settings.ready_templates_installed = {key: {templateId, rev, fingerprint}}`. The fingerprint is recorded at install.
   - **Untouched** = `readyTemplateFingerprint(now) == recorded`. This removes the brittle name match and the "positions derived" assumption.
3. **New rev** of an installed key:
   - Untouched: `replaceTemplateContentFromJson` (fixed per G12), keeping id, name and bindings.
   - Modified: add «… — إصدار rev N» as a **new entry** and keep the user's copy.
   - Deleted (templateId missing): do nothing.
4. **Install policy:** do **not** auto-insert all ~45 designs.
   - Auto-install (`install:"auto"`) only one recommended design per (doc × paper): CL for A4/A5/80/58 sales, return and purchase.
   - Everything else appears in the gallery as **virtual cards** («جاهز — غير مثبت»).
   - «استخدم هذا القالب» installs a copy, created **without bindings**, matching the existing sheet promise (`new_template_sheet.dart:88`). It can then offer «تفعيل لـ…».
5. **Old seeds:** leave them as they are. Optionally add an "مُستبدَل" (superseded) badge that suggests the CL equivalent; changing their content would change 25 goldens and user muscle memory.
6. **Fingerprint evolution:** when G1/G6 add fields to `readyTemplateFingerprint` (:162-231), append a field **only when non-default**. Otherwise every existing `legacyFingerprints` value (e.g. `kLegacySalesReturn80Fingerprint`, :74) stops matching.

### 4.3 Library thumbnails and gallery UX

- **Today [V]:**
  - Thumbnails are real layouts (`template_library_providers.dart:312-343`), painted as **monochrome role blocks** (`template_thumbnail_view.dart:99-137`), which ignore `colorHex`/`backgroundHex`. Every style therefore looks the same.
  - The "قالب جديد" (new template) sheet is a plain `ListTile` list (`new_template_sheet.dart:101-150`).
- **Proposed:**
  - Paint `rect` fills, header backgrounds and zebra with their real colours (G1/G2 data are already in `PaintOp`). Draw text as grey bars, bold text darker.
  - Cache the thumbnail per (templateId, updatedAt) and per catalog key and rev.
  - Gallery grid with paper chips (A4 · A5 · 80 · 58), a doc filter (مبيعات · مرتجع · مشتريات · عرض سعر) and style chips (كلاسيكي · عصري · بسيط · ضريبي · مضغوط).
  - Each card: thumbnail, name, «جاهز/مثبت/معدّل» badge, and actions «معاينة» (full PDF preview with sample data, including the long-name stress set), «استخدم», «استخدم وفعّل».
  - Add `TemplateFilter` values for document category; today only paper and kind exist (`picpos_template_card.dart:134-166`).

### 4.4 Accent and theme picker (one click)

- **Data:** template `theme` (G6). Elements and table style reference roles (`@accent`, `@accentSoft`, `@accentInk`), never hex. Applying a theme means replacing one JSON object; there is no element rewrite, and undo is trivial.
- **UI:**
  - A row of 8 swatches (palette in §3.0) on the gallery card hover and in the editor toolbar («لون القالب»).
  - Font toggle «نسخ / Cairo».
  - A custom colour; the soft tint is auto-computed as `mix(accent, white, 0.9)`, and the ink is auto-picked by WCAG contrast.
- **Thermal:** the picker is disabled with the hint «الطابعة الحرارية أحادية اللون»; roles resolve to black.
- **Fingerprint:** a user's theme change counts as a modification, so future upgrades add a copy instead of replacing. That is correct.

### 4.5 Test strategy

| Layer | Test | Where |
|---|---|---|
| Characterization | All 25 existing goldens unchanged after every renderer task (opt-in styling) | `test/unit/printing_characterization_test.dart`, goldens in `test/goldens/printing/` |
| Golden per new design | One `ready_<key>.txt` fingerprint per catalog entry, standard sample data | Same test. Replace the hard-coded count `25` (:240) with the asset list plus catalog length; update with `--update-goldens` (:22) |
| Geometry lint (pure Dart, fast) | See the checks below | new `test/structural/ready_templates_geometry_test.dart` |
| Stress render | See the scenarios below | new `test/unit/ready_templates_stress_test.dart` using `test/helpers/pdf_probe.dart` |
| Deployment | See the cases below | extend `test/unit/ready_template_deployment_test.dart` (add `timeout: Timeout(Duration(minutes: 2))`, see analysis F4) |
| Round-trip | export → import of each new design yields identical goldens (positions, `bandHeights`, `style`, theme) | extend the lossless import/export test from `4d079226` |
| Widget | Gallery filters, install, theme swatch changes thumbnail colours, «استخدم وفعّل» binds | `test/widget/template_library_layout_test.dart` |

Geometry lint checks, per catalog file:
- Flex sum equals content width (±0.01).
- Every element satisfies `0 ≤ x`, `x + w ≤ contentW`, `y + h ≤ bandHeight`.
- Paged-paper band sum ≤ content height.
- No overlapping **text** boxes within a band. Rects and lines may underlay; an explicit `overlapOk` covers the rest.
- Font ≥ 7.5 (58), ≥ 8 (80), ≥ 7 (A5/A4 small print).
- `textAlign` ∈ {start, center, end}.
- Every `content` token is in the resolver's known set (a parsed list from `print_values.dart`), so no silent blank.
- Conditions parse.
- Category and type are consistent with the doc.

Stress render scenarios, for every design:
- Data: Arabic long names (e.g. «مؤسسة النور التجارية للمواد الغذائية والتموينية بالجملة والتجزئة» and a 90-character item name); amounts 12,345.678 with 3 decimals.
- Payment combinations: cash only; cash + bank; cash + bank + click; overpaid → change; credit → remaining; return refunds.
- Optional parts: no logo / logo; empty customer.
- Paging: 1, 25 and 60 items (A4/A5).

Stress assertions:
- No TXT outside the page box.
- No TXT bbox overlap between different elements.
- No number split across lines (a regex on adjacent TXT ops).
- Table header repeated on page 2.
- Totals not split from the footer.
- `page_number` reads «صفحة 2 من 3».

Deployment cases:
- Install, then modify, then rev bump gives a copy.
- Untouched plus rev bump replaces in place and keeps id and bindings.
- Deleted is not resurrected.
- A second boot is idempotent.
- Theme change counts as a modification.

### 4.6 What only a human can judge (real printed output)

1. Thermal: legibility of 7.5–8.5 pt Noto Naskh/Cairo on 203-dpi heads. Choose the default font per paper.
2. Solid black bars (T80-MD) and any fill on thermal: banding, fading, paper curl, head heat.
3. 58 mm edge clipping, given the 50 mm engine page against a ~48 mm head (driver scaling differs between Xprinter/Epson/Sunmi).
4. QR scannability at 22–32 mm, including the fiscal JoFotara payload length and the non-fiscal disclaimer overlap.
5. Accent colours on office laser printers in grayscale: does `accentSoft` zebra disappear (target ≥ 6 % grey) and does white text on accent stay readable?
6. Overall aesthetics and brand fit of each family; Arabic/English mixing in titles.
7. A4 double-sided and letterhead use (margins, whether the footer pin collides with pre-printed paper).

---

## 5. Phased implementation plan (independent worker tasks)

Each task leaves the 25 existing goldens byte-identical unless it says otherwise. Run `flutter test --dart-define=APP_BRAND=picpos` on the listed files.

| # | Task | Scope files | Acceptance tests | Effort | Depends |
|---|---|---|---|---|---|
| W0 | **Pre-fixes:** G12 upgrade keeps `bandHeights`/`margins`; `page_number`/`page_count` tokens; header bg in the bilingual branch; honour `cellPaddingMm` | `invoice_template_dao.dart:388-409`, `ready_template_deployment.dart:238,418-429`, `layout_engine.dart:359-384`, `print_values.dart`, `pdf_painter.dart:181-206`, `paint_plan.dart` | New unit: replace keeps `bandHeights`. PDF probe has «صفحة 1 من 2». Bilingual header shows fill. 25 goldens unchanged | 1 d | — |
| W1 | **G1** element box style (fill, border, width, radius via `extraStyles`) for rect and text | `template_document.dart`, `template_render_pipeline.dart:197-213`, `paint_plan.dart`, `pdf_painter.dart`, `template_layout_writer.dart`, export (`invoice_template_dao.dart:557-645`), fingerprint (non-default only), `editor_properties_panel.dart` | Unit: rect with fill gives a filled op. Round-trip export/import. Old fingerprints unchanged | 2–3 d | W0 |
| W2 | **G2+G3** table header text, zebra, header rule; line stroke and dash | `template_document.dart:287-337`, pipeline :345-384, writer :255-270, `paint_plan.dart:179-296`, painter, editor table panel :600-713 | Unit per flag; goldens unchanged when absent | 1.5–2 d | W0 |
| W3 | **G4** `autoRowHeight` and `itemLayout:"stacked"` | `layout_engine.dart:413-586`, `paint_plan.dart` | Stress: a 90-character name on A4/80 has no overlap; row height grows; paging still correct | 2–3 d | W0 |
| W4 | **G5** collapsible stack | `layout_engine.dart:_placeBand`, `TemplateElement` (stack id) | Discount 0 leaves no hole; band shrinks on thermal | 1.5 d | W1 |
| W5 | **G8/G11** tokens plus print-data plumbing (`amount_in_words` with a JOD تفقيط helper, `customer_tax_number`, `original_invoice_number`, `taxable_amount`, `tax_breakdown`, `items_count`, `total_quantity`, `has_logo`) | `print_values.dart`, `PrintPayload`, `sales_repository_impl.dart` print-data builders, `printing_service.dart`, palette `editor_outline_panel.dart` | Unit per token; palette-renderable structural test (`designer_palette_is_renderable_test`) | 2–3 d | — |
| W6 | **G6/G7** theme and font: `style_json` column (Drift migration), `@role` resolution, `BaseGenerator.newDocument(family)` | `invoice_template_tables.dart`, migration, `base_generator.dart:58-161`, pipeline `buildDocument`, writer/export | Theme swap changes colours only. Font family appears in probe (`TXT … Cairo-Bold`) | 2 d | W1, W2 |
| W7 | **Template kit generator and lint:** a Dart generator (`tool/ready_templates/`) that emits catalog JSON from style × paper × doc specs (§3); geometry lint test | new `tool/ready_templates/*.dart`, `assets/invoice_templates/ready/**`, `pubspec.yaml`, `test/structural/ready_templates_geometry_test.dart` | Generated files equal committed files (a test regenerates in memory). Lint is green | 2 d | (W1–W3 for full styles; can start with CL/MN on today's primitives) |
| W8a–d | **Author sets:** a = A4, b = A5, c = 80 mm, d = 58 mm. Sales families first, then variants | generator spec files only, plus goldens | Per-design golden, stress suite green, lint green | 1.5–2 d each | W7 (+W1–W5 for MD/TX) |
| W9 | **Catalog deployment and gallery:** install registry, rev upgrades, auto-install policy, virtual cards, «استخدم / استخدم وفعّل» | `ready_template_deployment.dart`, `template_library_providers.dart`, `new_template_sheet.dart` (or a new `ready_gallery_sheet.dart`), `picpos_template_card.dart` filters | Deployment cases in §4.5; widget tests | 2–3 d | W7 |
| W10 | **Coloured thumbnails and theme picker UI** | `template_thumbnail_view.dart:92-137`, gallery card, editor toolbar | Widget: swatch changes thumbnail colour; thermal picker disabled | 1.5 d | W6, W9 |
| W11 | **Human print round:** print every design on A4 laser (colour and grayscale), 80 mm and 58 mm on at least 2 printer brands; record decisions | checklist in `.agents/invoice-designer/print_validation.md` | Owner sign-off per §4.6 items | 1 d plus owner time | W8 |

**Recommended order:**
1. W0.
2. W1, W2, W5 in parallel.
3. W3, W7.
4. W4, W6.
5. W8a–d in parallel (start W8 with CL/MN as soon as W7 lands).
6. W9, W10.
7. W11.

Total is about 22–30 worker-days.

**Risks:**
- **Fixed geometry vs variable data:** v2 boxes do not grow. Mitigated by W3/W4 and the stress suite; still the top risk for long Arabic company names and addresses (a header `company_address` at w=88 holds about 55 characters at 8 pt [H]).
- **Fingerprint churn:** adding fields to `readyTemplateFingerprint` breaks the existing `legacyFingerprints`. Only append non-default fields (§4.2-6).
- **Two renderers still alive:** old v1 assets (`thermal58_quick_sale`, `a5_sales_tax_invoice`, the A4 commercial/professional/tax files) keep the v1 look until users switch. Communicate the gallery as the "new generation".
- **Library clutter:** about 45 designs. Mitigated by gallery-only virtual cards and auto-install of one design per doc × paper.
- **Thermal fills and 58 mm width:** need W11; keep frame-based fallbacks.
- **Fonts:** possible subset `Cairo-Bold.ttf` [H]. Validate glyph coverage (Arabic presentation forms, ٪, Arabic-Indic digits) before using Cairo for print.
- **Duplicate root `invoice_templates/` tree:** workers may edit the wrong copy. Point every task at `assets/invoice_templates/ready/`.
- **Quotation and vouchers:** designs can be produced, but they will not print through templates until the doc types are wired (`template_resolver.dart:170-186`; `vouchers_pdf_generator.dart`).
