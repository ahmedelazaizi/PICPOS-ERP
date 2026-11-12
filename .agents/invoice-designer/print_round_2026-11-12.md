# Print validation round — simulated (2026-11-12)

Branch `feat/invoice-designer-phase1-20261108`, HEAD `0314a506`. **No physical printer.** Real pipeline
(`TemplatedInvoiceService.printWithTemplate` → `_pushToPrinter` → `PdfComputeHelper`) with the print overrides capturing
the bytes handed to the driver and `PdfComputeHelper.lastRequestedFormat`; PDFs inspected with PyMuPDF; PNGs read by eye.

## How to reproduce
```
flutter test test/print_audit/print_round_test.dart          # 61 tests, ~2 min; last test = PyMuPDF audit
```
- Harness: `test/print_audit/print_round_test.dart`; audit: `tool/print_round/audit_pdfs.py` (needs `PYTHONPATH=D:\qa\pymupdf`, set by the test; `PRINT_ROUND_SKIP_PY=1` skips it).
- Outputs (outside the repo): PDFs `D:\qa\print-validation\pdf\` (59), PNGs @110 dpi `D:\qa\print-validation\png\` (`<id>_p<N>.png`; multi-page: first, second, last), `manifest.json`, `results.json`, `logs\audit_stdout.txt`.
- The audit asserts per scenario: page count, page size (mm) vs paper, requested driver format vs page, every row marker once, row end markers (no clipped names), item/Arabic tokens, total present **and on the last page only**, no word outside the page box, blank paper below content, QR present + size, numbers overlapping numbers, repeated table header, ruler marks.

> **Run location caveat.** At the time of the run `lib/domain/entities/product_entity.dart` (another worker's uncommitted edit)
> did not compile: a `///` comment contained `payload \nameEn` which became a real newline (line ~52). I did not touch `lib/`.
> The suite ran in a copy `D:\qa\wt` (lib/test/tool/assets copied from the working tree) with **only that comment repaired in the copy**.
> Re-run in the repo once that worker fixes the comment. Result in the copy: **61 tests green, 59 scenarios, 0 failing** (known defect D1 is reported as a warning, see below).

## Scenario results
| ID | Scenario | Result | Evidence |
|---|---|---|---|
| A40 | 80mm receipt, 40 rows, direct to POS-80 | **PASS** | 1 page 72×692.4 mm; requested format 72×692.4 (= page, not A4); totals/QR/footer visible, 5 mm bottom gap. `png\A_thermal80_40rows_p1.png` (+ crops `v*_*.png`) |
| A120 | 80mm, 120 rows | **PASS** | 1 page 72×1693.5 mm, requested = page; every row once. `png\A_thermal80_120rows_p1.png` |
| A600 | 80mm, 600 rows | **PASS** | 3 pages 3190/3199/1427 mm (≤3200 cap); requested 72×3199.2 = tallest; each row exactly once; header (company + table header) repeated on pages 2–3; totals only on the last. `png\A_thermal80_600rows_p1..p3.png` |
| A58 | 58mm, 40 rows | **PASS** | 1 page 50×881 mm, requested = page. |
| A-dlg | 80mm 40 rows via print dialog (no printer) | **PASS** | same size/format as A40. |
| B | Bound 80mm template on «Microsoft Print to PDF» (registered 80mm), 45 rows | **PASS** (see O2) | decision `paginatedBound`, 4 pages 72×287/284/221 mm, 45 rows once each, totals only on page 4. `png\B_bound80_on_pdf_printer_45rows_p1..p4.png` |
| C | Long-print ruler | **PASS** | 1 page 72×600 mm, requested 72×600; 11 full-width lines + numbers 5…55 سم, closing line «نهاية الاختبار — طولها 60 سم». `png\C_long_print_ruler_p1.png` |
| D | All 42 ready designs (a4/a5/80mm/58mm; sales, returns, purchases, statements; sample data) | **PASS** | all 1 page, correct paper (A4 210×297, A5 148×210, rolls 72/50 mm wide), invoice no./items/total on paper, no word outside page; QR on all 4 `_sales_tax` designs. Viewed: A4 modern, A4 purchase-return classic, 80mm modern/classic, 58mm. |
| D-cash | Cash customer ×5 (A4 modern/classic, A5 tax, 80, 58) | **PASS** | customer name/phone/tax no. absent, no empty card, rest intact. |
| E1 | A4 tax, 8 long-name rows (90 chars), 3 payments, discount, delivery, 2 tax rates | **PASS with D1** | long names wrap on 3 lines, none clipped; spills to 2 pages (6+2 rows; totals only on p2); payment card correct (نقداً 100 / بنك 50 / مدفوع 175 / متبقي). tax card clipped → D1. `png\E_a4_tax_long_8rows_p1/p2.png` |
| E2 | A4 tax, 70 long rows | **PASS with D1** | 10 pages, each row once, totals last page only. |
| E3/E4 | 80/58mm tax, 12 long rows, 3 payments | **PASS with D1** | one continuous page; `png\vE3_bot.png`, `png\vE4_bot.png`. |
| E5 | A5 classic, 20 long rows | **PASS** | 4 pages, totals last. |

## Defects
**D1 — HIGH (tax receipts): the second tax rate in «ملخص الضريبة» is truncated/missing.** With two rates (16 % and 4 %), every `_sales_tax` design prints only the first rate's three lines and the second rate's label «النسبة: 4%» — its taxable and tax values are cut off (A4: card border cuts through the line, `png\E_a4_tax_long_8rows_p2.png`; 80 mm: `png\vE3_bot.png`; 58 mm: the last visible line collides with the amount-in-words, `png\vE4_bot.png`). Totals themselves are fine; only the per-rate summary. Evidence in the audit: `KNOWN DEFECT D1` warnings for every E scenario with a tax design (values 3207.384 / 128.295 etc.).
Proposed fix (not applied; `lib/` frozen): the `tax_breakdown` element/card height must grow with the number of rate lines (measure the multi-line text in the layout engine, or set the design's block height from `lines × 3 rows`) — the ready design tool (`tool/ready_templates/`) sizes it for one rate. Single-rate Jordanian invoices (the common case) are unaffected. Once fixed, turn `knownDefectNumbers` in the harness into `numbers`.

**Observations (not defects / low):**
- O1 (low) A4/A5 designs repeat the footer **with the QR** on every page of a multi-page invoice (QR on page 1 of 2 as well as the last).
- O2 (medium, needs owner decision) Case B: «paginated on A4» means the driver is asked for **72×287 mm pages** (`requested = 72×287.4`), not A4 sheets with a narrow column. On a real PDF printer the result is a PDF of 72 mm-wide pages (verified in the PDF; sensible for an 80 mm template, but the `PrintDecision` message says “sheets”). Confirm it is what the owner expects.
- O3 (low) thermal QR measures 21.8 mm (checklist asks 22–32); 58 mm *compact* 18.7 mm and it omits the cashier name (design choice). Real scan needed.
- O4 (low) amounts print with Latin digits and 3 decimals and no currency word next to the numbers (currency only in the amount-in-words line). Matches existing goldens; flag if the owner expects Arabic-Indic digits / «د.أ».
- O5 (info) the purchase-return card «ملخص المرتجع» has empty space above its total; 58 mm sales designs warn the «95.000» (taxable) line is not on the receipt (designs do not show it).
- Audit tuning note: fitz reports bbox "overlaps" between adjacent Arabic words that carry tanween (e.g. «ليس إيصالاً ضريبياً»); on the PNG they are clean, so they are warnings, not failures. Number-over-number overlaps are failures (0 found).

## What only a real printer can confirm
- Whether the **driver accepts the paper length** (692 mm, 1693 mm, 3199 mm pages) — `lastRequestedFormat` is correct, but DEVMODE acceptance/cutting is the driver's.
- Cutter behaviour: cut position after the last line (5 mm bottom gap here), multi-page 600-row cut between pages.
- Font density/darkness at 8 pt on thermal, Arabic joining as rendered by the printer, edge clipping of the ~48 mm (58 mm) / 72 mm head.
- QR scannability at 21.8 mm.
- Colour vs grey on A4 laser (header bands).
- Case B on a real PDF printer / actual A4 printer.

## Owner's physical round (Arabic)
**قبل البدء:** ثبّت الإصدار، افتح «مكتبة النماذج ← معرض القوالب الجاهزة» وفعّل تصميماً واحداً في كل مرة («استخدم وفعّل»). أنشئ فاتورتين: (1) ٣ أصناف + صنف باسم طويل ٨٠ حرفاً + دفعة نقد وأخرى بنك + خصم + عميل باسم طويل، (2) ٤٠ صنفاً على الأقل.

**اختبار الطباعة الطويلة (المسطرة):** من «اختبار طباعة» اضغط زر «اختبار طباعة طويل» واختر الطابعة الحرارية 80 مم. تُطبع ورقة 72×600 مم بخط أفقي كل 5 سم وأرقام «5 سم، 10 سم … 55 سم» وفي آخرها «نهاية الاختبار — طولها 60 سم». **اقرأ الرقم الأخير الظاهر**: لو ظهرت «نهاية الاختبار» فالسائق يقبل 60 سم كاملة. لو توقّف عند «35 سم» مثلاً فالسائق يقصّ الورقة عند 35 سم؛ سجّل الرقم + اسم الطابعة + طراز الورق، وكرر على كل طابعة حرارية.

**بعدها لكل طابعة (A4 ليزر، حراري 80، حراري 58):**
1. اطبع فاتورة الـ ٤٠ صنفاً من شاشة البيع/السجل: يجب أن تخرج ورقة واحدة متصلة وتظهر الإجماليات والـ QR والملاحظة السفلية دون قصّ. سجّل أطول فاتورة نجحت بلا قطع (الفاتورة الأكبر ١٢٠ صنفاً ≈ 1.7 م — قد يرفضها السائق؛ هذا هو المطلوب قياسه).
2. اطبع فاتورة ٦٠٠ صنف مرة واحدة: يجب أن تستمر على ورقة ثانية ويتكرر رأس الجدول وتأتي الإجماليات في آخر ورقة فقط.
3. على «Microsoft Print to PDF»: اربط قالب 80 مم صراحةً بفاتورة البيع واطبع ٤٥ صنفاً: يجب أن يُطبع القالب المربوط (لا الـ A4 الافتراضي) في عدة صفحات والإجماليات في الأخيرة (انظر ملاحظة O2).
4. فاتورة بنسبتي ضريبة (16% و4%) على قالب ضريبي: **تحقق من سطري النسبة الثانية** (العيب D1 المعروف — يتوقع ألا يظهر الخاضع/الضريبة للنسبة الثانية).
5. فاتورة نقدية: لا بطاقة عميل فارغة. اقرأ كل QR بكاميرا الهاتف من مسافة عادية (حراري 22 مم تقريباً).
6. التقط صورة لأي نص مقصوص أو متداخل أو حرف عربي غير متصل وأرسلها مع اسم التصميم والطابعة.

لكل تصميم وطابعة اكتب ✔/✘ حسب جدول `print_validation.md` (البنود 1–12).
