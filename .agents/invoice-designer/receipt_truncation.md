# Sales receipt cut after ~15 items on a real thermal printer — investigation

Branch `feat/invoice-designer-phase1-20261108`, HEAD `e1844427`. Read-only investigation. No repo source was edited, no test was run and no printer was used. Every claim below cites file:line in the repo or in the pub cache.

## TL;DR

**Root cause (high confidence, from reading the code):** the templated print path hands the PDF to the `printing` plugin **without a page format**. The plugin therefore asks the Windows driver for **A4 paper (210 × 297 mm)**. On Windows the plugin builds the DEVMODE (the per-job paper settings) from the Dart `format` argument, **not from the PDF page**. It then draws each PDF page 1:1 onto **one** device page. Anything below the device page's physical height is clipped silently.

- Before `273c9d20`, an unknown printer meant A4-sheet pagination at 289 mm (297 − 8). Each 289 mm page fit inside the 297 mm device page, so the receipt came out in **two pieces**.
- After `273c9d20`, the app sends **one tall page** (for example ≈ 550 mm for 40 rows), but the job still asks for 297 mm. So exactly **one A4 length** prints, which is about 15–17 rows on the 80 mm design. `lib/services/printing/print_target.dart:104` itself notes that ">17 items" made two pieces at 289 mm. The rest of the page (totals, payment, footer, QR) is never drawn.

**Minimal safe fix:** pass the real MediaBox format (tallest page) from `_pushToPrinter` to `directPrintBytes` / `layoutBytes`, as every other print path already does since `842eb360`. **Also** cap one roll page at ≤ 3200 mm, because DEVMODE `dmPaperLength` is a `short` in 0.1 mm units, so 3276.7 mm is the hard maximum. Today's `kMaxContinuousPageMm = 5000` would overflow it. Then add a printer-profile length setting and a long-ruler diagnostic for drivers that clamp the length.

---

## 1. Exact print path of a POS sales receipt

1. `PrintingServiceImpl.printReceipt` — `lib/services/printing_service.dart:396`.
   - The printer is `db.getActivePrinterByPurpose('pos_receipt')` (L438).
   - The route is `sales_receipt / thermal / receipt` (L387-392).
   - If a template exists (`hasTemplate`, L446-455), it calls `TemplatedInvoiceService.printWithTemplate(directPrint: true, type: 'thermal', category: 'receipt', documentType: 'sales_receipt', printerId: …)` (L472-514).
   - Only when the template path throws does it fall back to `InvoiceGenerator.printThermalReceipt` (L535).
2. `printWithTemplate` resolves the printer and the target **before** rendering, through `_TemplatedOutputRoute.resolve` (`lib/services/templated_invoice_service/template_output_route.dart:54-90`).
   - `PrinterResolver.resolveByPrinter` / `resolveReceiptPrinter` → a Windows queue from `Printing.listPrinters()` (`lib/services/printer_resolver.dart:42,116`).
   - `classifyPrintTarget(...)` (`lib/services/printing/print_target.dart:116-166`).
3. Rendering:
   - **v2 (band layout, `layoutVersion >= kBandLayoutVersion`)** — `lib/services/templated_invoice_service.dart:342-405` → `TemplateRenderPipeline.render(... maxContinuousPageMm: route.target.maxPageMm)` (L396) → `LayoutEngine.paginate` → `PdfPainter.paint`.
   - **v1 (flow)** — L407-573 → `_TemplatedInvoiceLayout._addDocumentPages` (`template_layout.dart:90-131`).
4. **Hand-off — the defect.** Both v1 and v2 call `_TemplatedInvoiceResolution._pushToPrinter(bytes, category, printer)` (`templated_invoice_service.dart:399` and `:568`). That function is `lib/services/templated_invoice_service/template_resolution.dart:132-145`:
   ```dart
   if (printer != null) {
     return PdfComputeHelper.directPrintBytes(printer: printer, bytes: bytes);   // L139 — no format
   }
   return PdfComputeHelper.layoutBytes(bytes);                                  // L144 — no format
   ```
5. `PdfComputeHelper.directPrintBytes` → `Printing.directPrintPdf(..., format: format ?? PdfPageFormat.standard)` (`lib/services/printing/pdf_compute_helper.dart:78-83`). `layoutBytes` likewise passes `format ?? PdfPageFormat.standard` to `Printing.layoutPdf` (L131-135).
   - `PdfPageFormat.standard = a4` = 21.0 × 29.7 cm (`pdf-3.12.0/lib/src/pdf/page_format.dart:42-46,84`; `pubspec.lock` pins `pdf 3.12.0` and `printing 5.14.3`, L1023-1030).
   - The helper's own doc already warns about this exact trap (`pdf_compute_helper.dart:59-63`): *"على Windows تبني `printing` بنيةَ `DEVMODE` من [format] لا من صفحات الـPDF"*. It was found for labels on 2026-11-03.
6. History:
   - `842eb360` (2026-11-03, *"pass final page format on all direct print paths"*) added `saveToBytesWithMediaBox` / `directPrintDocument` and fixed the legacy generators. It **did not touch** the templated `_pushToPrinter` (its `--stat` lists only `pdf_compute_helper.dart` plus a test).
   - `ba2f41c8` (2026-11-10) rewrote `_pushToPrinter` and kept the format-less calls.
   - So the main receipt path has **never** passed a format. It was hidden while the roll was split into 289 mm pages that fit A4.
7. For comparison, paths that **do** pass the MediaBox:
   - legacy `lib/services/generators/thermal_receipt_generator.dart:160-191`
   - `lib/services/printing/thermal_receipt_generator.dart:243,247,461,1365`
   - `lib/services/printing/template_pdf_renderer.dart:145,149`
   - `lib/services/generators/thermal_voucher_generator.dart:322-338,578-594`
   - The print-test screen also omits it: `lib/presentation/print_test_picpos/screens/print_test_picpos_screen.dart:174,192`.

### The `printing` 5.14.3 Windows plugin (pub cache `C:\Users\Dell\AppData\Local\Pub\Cache\hosted\pub.dev\printing-5.14.3`)

- Dart side: `lib/src/method_channel.dart:189-205` sends `'width': format.width, 'height': format.height, 'usePrinterSettings'` to the native `printPdf`. The native side reads them in `windows/printing_plugin.cpp:77-88`.
- `windows/print_job.cpp` `PrintJob::printPdf` (L77-176):
  - DEVMODE size includes `DC_EXTRA`. `dmFields = DM_ORIENTATION | DM_PAPERSIZE | DM_PAPERLENGTH | DM_PAPERWIDTH` and `dmPaperSize = 0`, which means custom size (L97-102).
  - `dmPaperWidth/Length = round(pt * 254 / 72)` in **0.1 mm units**, cast to **`short`** (L105-110). Maximum is 32767 → **3276.7 mm**. A taller page overflows to a negative length, which is undefined driver behaviour.
  - Landscape is chosen when width > height (L103). Not relevant here.
  - `usePrinterSettings == true` sets `dm = nullptr`, so the driver's stored default form is used (L94-95). The dm buffer then leaks, which is harmless.
  - Direct print: `CreateDC("WINSPOOL", printer, nullptr, dm)` (L149).
  - Dialog: `PrintDlg` with `hDevMode = dm` and `PD_PRINTSETUP` (L114-147). The user or driver may change it.
  - It then reads `GetDeviceCaps(PHYSICALWIDTH/HEIGHT, HORZRES/VERTRES, PHYSICALOFFSETX/Y, LOGPIXELSX/Y)` (L157-171) **only to report a layout format back to Dart**. Our `onLayout: (_) async => bytes` ignores it (`pdf_compute_helper.dart:80,132`).
  - It never queries `DC_MAXEXTENT` or `DC_PAPERS`. So it does **not** check the driver's max length. The driver silently clamps or ignores a custom size it does not support.
- `PrintJob::writeJob` (L224-286): `StartDoc`, then for **each PDF page** `StartPage` → `FPDF_RenderPage(hDC, page, -marginLeft, -marginTop, pdfW*dpiX, pdfH*dpiY, 0, FPDF_ANNOT|FPDF_PRINTING)` → `EndPage`.
  - It is a **1:1 render onto the printer DC**: no scaling to fit, no tiling of one tall page onto several device pages. Whatever lies below the device page's physical height is clipped by GDI. This is the observed "nothing after ~15 items".
- **pdfium raster caps:** the print path renders **directly to the HDC**. There is no app-side bitmap and no `kMaxPageHeight` or 32767 px cap in the plugin.
  - `FPDFBitmap_Create` exists only in `rasterPdf` (L323-397, used by `Printing.raster`). There it is `width*scale × height*scale` with no cap; it is limited only by memory and int overflow.
  - At 203 dpi a 72 mm × 1000 mm page is ≈ 576 × 8000 px. That is fine for GDI.
  - So the clip is **paper length (DEVMODE/driver)**, not a pdfium height limit.

## 2. What our code sends (page height)

- `PaperSpec`: `TemplateRenderPipeline.buildPaper` (`lib/services/printing/template_render_pipeline.dart:304-320`). A template ≤ 80 mm becomes `PaperSpec.continuous(widthMm: paperWidth - 8, …)`, so an 80 mm template gives a **72 mm** wide page.
- `LayoutEngine.paginate` (`lib/services/printing/layout_engine.dart:73-219`):
  - For continuous paper, `flowBottom = maxContinuousPageMm - margins.bottom` (L110-111).
  - The page height is **tight to content**: `paper.heightMm ?? draft.contentBottomMm + paper.margins.bottom` (L209-210).
  - `PdfPainter.paint` uses exactly that `PdfPageFormat(widthMm*pt, heightMm*pt)` (`lib/services/printing/pdf_painter.dart:63-68`).
- `maxContinuousPageMm`:
  - For a roll target it is `kMaxContinuousPageMm = 5000` (`layout_engine.dart:43`, `print_target.dart:56-57`).
  - For a sheet target it is `sheetHeightMm − 8` = **289 mm** for A4 (`print_target.dart:21,24,56-57`).
- So a 40-row 80 mm receipt on a roll target is **one** PDF page, 72 mm × ≈ (header + 40 × row + trailer) mm. That is **hundreds of mm, well under 5000**, and the page is correct.
  - Its DEVMODE request, however, is **210 × 297 mm** (A4 from `PdfPageFormat.standard`).
  - Note: a receipt longer than 3276 mm (≈ 250+ rows) would also overflow `short` even with the format passed. Fix by clamping, see §4.
- v1 flow path: a ≤ 80 mm roll target uses `pw.Page(PdfPageFormat(canvasWidth, double.infinity))`, which is a single page sized to content (`template_layout.dart:72-82,98-113`). A sheet target uses `pw.MultiPage(maxPages: 200)` at 289 mm (L116-129). It has the same format-less hand-off (`templated_invoice_service.dart:568`).
- Legacy generators (`lib/services/printing/thermal_receipt_generator.dart` and `lib/services/generators/thermal_receipt_generator.dart`) also produce one content-tight page. However, they pass `format: output.format` (MediaBox, `pdf_compute_helper.dart:193-200`). **That is why the fallback receipt would print fully and the template receipt does not.**
- **No item cap anywhere:**
  - `take(`, `sublist(0,1x`, `maxItems`, `itemsPerPage` and `maxRows` in `lib/services` hit only logging and stack trims, `web_read_policy_interceptor.dart` (SQL rows) and `aclas_sdk_upload.dart`.
  - `layout_engine.dart:38-42` documents "NO row cap".
  - The "15" is **paper length**, not a row count.

## 3. Raw / ESC/POS paths in the repo and printer profiles

- **No receipt-printing ESC/POS path exists.** There is no `esc_pos_*`, `flutter_thermal_printer`, `blue_thermal_printer`, socket-9100 printing or raster `GS v 0`. Every receipt goes PDF → `printing` → GDI driver.
- Raw-bytes infrastructure that could be reused:
  - `lib/services/cash_drawer_service_io.dart:47-191` sends **RAW** bytes through the Windows spooler. It uses PowerShell `Add-Type` with winspool `OpenPrinter / StartDocPrinter(pDataType="RAW") / WritePrinter` (L71-137), then `copy /b \\localhost\<share>` and `print /d:` fallbacks. It is used after every legacy receipt print (`generators/thermal_receipt_generator.dart:175,188`). So the owner's queue already accepts RAW ESC/POS (the drawer opens).
  - `ffi` is a direct dependency (`pubspec.yaml:83`). `win32` is transitive (`pubspec.lock:1564`). An FFI winspool call is therefore possible without PowerShell.
  - ESC/POS only for the VFD customer display: `lib/services/cfd/cfd_serial_transport.dart:13,150`.
  - Sockets on 9100 exist only for **scales** (`scale_*`, `label_scale_service.dart`).
  - Windows `Printing.raster` is supported (`print_job.cpp:323-404`, `canRaster: true`).
- **Printer profiles** (`lib/presentation/screens/printers_screen.dart`) have:
  - `printerType` = `usb` / `thermal` (COM) / `network` (L283, L295, L551-619), with IP and port (default 9100, L207, L278);
  - `paperWidthMm`;
  - a purpose (`pos_receipt`, `kitchen`, …).
  - These are **labels only** for printing. `PrinterResolver` maps every profile to a **Windows queue** by name, port or IP (`printer_resolver.dart:48-104,112-155`). `resolveByPurpose` falls back to the system default (L100-104).
  - So whatever type the owner picked, the receipt goes through the **Windows driver** (GDI). There is no profile field for paper length.
  - With an 80 mm profile, `classifyPrintTarget` returns a **roll** (`print_target.dart:140-144`); an unknown printer with a narrow template also returns a roll (L151-158). Either way the result is one tall page, and the A4 DEVMODE clips it.

## 4. Ranked causes and fix plan

### Likely causes (ranked)
1. **(Very likely, code-proven)** `_pushToPrinter` omits `format`, so the DEVMODE asks for A4 (297 mm) and the 1:1 render onto one device page clips everything below ≈ 297 mm minus the printer's top offset. It fits the history exactly: two 289 mm pieces before `273c9d20`, one 297 mm cut after. It also fits "same length every time".
2. **(Secondary, appears after fixing 1)** The driver ignores or clamps the custom `dmPaperLength`.
   - Generic "POS-80" / XPrinter / Rongta drivers usually offer forms such as `80(72.1) x 297 mm` and `80 x 3276 mm`.
   - Epson APD offers "Roll Paper 80 × 3276 mm".
   - Some drivers honour only the form chosen in *Printing Preferences*. Some clamp to `DC_MAXEXTENT`.
   - Not verifiable without the owner's driver (see §5 diagnostics).
3. **(Latent)** Pages longer than 3276.7 mm overflow the `short` (`print_job.cpp:105-110`), while `kMaxContinuousPageMm = 5000`. It does not affect a 40-item receipt.
4. **(Ruled out)** A pdfium bitmap or height cap (the print path renders to the HDC); an app row cap (none found); the PDF page height (it is content-tight and correct).

### Fix options

**(a) — RECOMMENDED, minimal.** Pass the page format of the PDF we actually built.
- In `template_resolution.dart:132-145`, add a `required PdfPageFormat format` and forward it to both `directPrintBytes(..., format:)` and `layoutBytes(..., format:)`.
  - v1: replace `pdf.save()` (`templated_invoice_service.dart:565`) with `PdfComputeHelper.saveToBytesWithMediaBox(pdf)`.
  - v2: make `TemplateRenderPipeline.render` / `PdfPainter.paint` also return the format, or the `List<PositionedPage>` sizes.
- Use the **tallest page** (width, `max(heightMm)`), **not** `pages.last`. The DEVMODE is one per job, and the last roll page can be the short one.
  - Note: `saveToBytesWithMediaBox` returns `pages.last.pageFormat` (`pdf_compute_helper.dart:197-199`). That is fine for single-page and equal-sheet jobs, but should become the max for mixed heights.
- Clamp the requested length to ≤ 3200 mm, and lower `kMaxContinuousPageMm` from 5000 to **3200** (or make it the profile max, option d). Above that, the engine already breaks on row boundaries with a repeated header (`layout_engine.dart:38-42`).
- Optional: round the requested length **up** to a whole 10 mm, and add +5 mm of bottom slack to absorb the printer's `PHYSICALOFFSETY`.
- Also fix `print_test_picpos_screen.dart:174,192` so the test page uses the same contract.
- Trade-off: none for drivers that honour custom sizes (most POS drivers do). The roll still ends with one cut. Drivers that clamp need (d)/(e).

**(b) Split a long roll into pages of a safe length (e.g. 1000 mm, or the profile max) on row boundaries.**
- Already supported by `paginate(maxContinuousPageMm:)`, including keep-trailer-together (`layout_engine.dart:131-156`).
- Trade-off: many thermal drivers **cut or feed per page**. Epson APD defaults to cut at end of document, but XPrinter and generic POS drivers often default to per page. The result could be a receipt in pieces again, the very complaint before `273c9d20`.
- Use it only as a fallback when the profile max length is < content, and say so in the print-decision note.

**(c) ESC/POS raster (`GS v 0`) over the RAW spooler.**
1. `Printing.raster(bytes, dpi: 203)` → 576 px (72 mm) wide bitmap.
2. Threshold to 1-bit and send in bands of ≤ 255 rows (`GS v 0 m xL xH yL yH` + data).
3. End with `ESC d n` (feed) + `GS V 66 0` (cut), through winspool RAW (`cash_drawer_service_io.dart`'s helper, preferably via FFI rather than PowerShell).
- Pros: continuous with exactly one cut, no driver paper-length limit at all, faster.
- Cons:
  - new code path (printer-model quirks: 58/80 mm dot width 384/576, `GS v 0` vs `ESC *`, density);
  - bypasses driver settings (logo, speed);
  - doesn't work for non-ESC/POS printers;
  - needs a profile opt-in ("طباعة مباشرة ESC/POS").
- Good phase-2 option, not the hotfix.

**(d) Profile setting «طول الورقة الأقصى (مم) / لفّ متّصل».**
- A new nullable column `maxPaperLengthMm` on printers. Default: unset, meaning 3200.
- `PrintTarget.roll` would carry it, so it feeds both `maxContinuousPageMm` and the requested DEVMODE length cap.
- Lets the owner match a driver that clamps (e.g. 297 → split at 297 with "no cut between" if the driver allows; otherwise use (c)).
- Optionally pass `usePrinterSettings: true` for a profile flagged «استخدم إعداد الطابعة». The owner then picks the `80 x 3276` form in *Printing Preferences*. `PdfComputeHelper` doesn't expose this flag today.

**(e) Diagnostic «اختبار طباعة طويل».**
- From the printer management screen, print one 72 × 1000 mm page: a ruler with a numbered tick every 10 mm and a big label every 50 mm, sent with the same `directPrintBytes(format:)` call.
- The owner reads the last number printed and enters it, which sets (d) automatically.
- Also log `GetDeviceCaps` / `DC_MAXEXTENT` if a small FFI probe is added (`DeviceCapabilitiesW(printer, port, DC_MAXEXTENT)` returns max width/length in 0.1 mm).

### Recommended order
1. **(a)** now: the format pass-through, the max-page-height selection and the ≤ 3200 mm cap, plus tests (below).
2. Ask the owner to reprint a 40-item receipt. If it is still cut at the same length, his driver ignores the custom size. Then he selects the long form (`80 x 3276`) in *Printing Preferences* and we ship **(e)+(d)**.
3. **(c)** as an opt-in later for printers whose drivers can't do long pages.

## 5. Reproduction and diagnostics without a physical printer

- **Unit test (pins the bug).** Harness: `test/unit/binding_wins_over_sheet_swap_test.dart:55-90` (`ScenarioWorld`, `stressItems`, `pdf_probe`, the overrides).
  1. Import `ready/80mm/ready_80mm_sales_modern.json` as the default `receipt` template and insert an 80 mm `pos_receipt` printer.
  2. Set `PdfComputeHelper.directPrintOverride` and `nativeLayoutOverride` to capture bytes (in tests `listPrinters` may resolve nothing, so either may fire).
  3. Run `TemplatedInvoiceService.printWithTemplate(... type:'thermal', category:'receipt', documentType:'sales_receipt', directPrint:true, items: stressItems(40))`.
  4. Assert:
     - `probePdf(bytes).pages.length == 1`;
     - that page's height in mm > 297 and ≥ the content bottom (the totals/QR element is present on page 1);
     - **`PdfComputeHelper.lastRequestedFormat != null`**, with width and height ≈ the MediaBox (`closeTo(…, 0.01)`);
     - `lastRequestedFormat.height / PdfPageFormat.mm * 10 <= 32767`.
  - **Today this fails:** `lastRequestedFormat` is `null`, because `directPrintBytes`/`layoutBytes` are called without a format (`pdf_compute_helper.dart:75,120`). Repeat the test for a v1 (flow) template and for a 400-row receipt (expect > 1 page, each ≤ 3200 mm, no row lost).
- **Guard test.** Grep `lib/` for `directPrintBytes(` / `layoutBytes(` calls without `format:`. The style is like `print_dialog_funnel_guard_test`. Today it flags `template_resolution.dart:139,144` and `print_test_picpos_screen.dart:174,192`. Allowlist non-print callers such as `audit_report_generator.dart:130` (A4 reports, where `standard` is correct).
- **Field diagnostic (owner's PC, no code change).** `DiagnosticLogger` already logs `output target=… printer=…` (`template_output_route.dart:83-88`) and `layoutPdf invoking native dialog (bytes=…)`. After (a), also log the requested `format` in mm. Then a single owner log line shows "72×560 mm requested" versus the paper length that came out. If the paper is still ~297 mm, it is driver clamping, so go to (d)/(e).

## Verification limits
- No test was run, no printer was used, and no driver was inspected. The clipping mechanism comes from reading `print_job.cpp`. The ~15-row ≈ 297 mm match is inferred from the history (`print_target.dart:104`) and was not measured on the owner's template.
- Whether the owner's driver honours `dmPaperSize=0` custom lengths is unknown. That is the residual risk after (a).
- `printing-5.14.2` is also in the pub cache, but `pubspec.lock` pins **5.14.3**, which is the version read here.
