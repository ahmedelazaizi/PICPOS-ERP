# Scope change — bookings remain in the main system (14/11/2026)

Owner decision: «بالنسبة للحجوزات ستظل في النظام كما هي ولن يتم عمل نظام منفصل لها». The standalone PicPos Reservations program is cancelled; bookings remain inside the main system as they are.

## Formal plan v3.5
- Created the new DOCX from the v3.4 copy using `python-docx`; the owner's stamp and unrelated edits were retained. Source v3.4 was not modified.
- Section 5 now covers only the recipes and manufacturing V1.0 track. Removed the reservations sub-section and its effort/dates and commercial-decisions tables; kept the recipes/manufacturing schedule and table. Renumbered the retained aggregation, weekly progress report, and schedule-pressure subsections. The weekly report and schedule-pressure text now refer only to the recipes/manufacturing track.
- Added the neutral management-decision paragraph in section 5 and the sentence in section 1 explaining that v3.5 reflects the management decision.
- Findings table row 6 status changed from a standalone path to: bookings stay in the main system; no standalone program; the original catalog-item link observation and design reference can be discussed separately if requested.
- Section 6 decision 26 status changed to «أُلغي بقرار إدارة الشركة — تبقى الحجوزات داخل النظام». Decision 27's receipt-voucher policy remains, with only the sentence tying it to the standalone program removed.
- Removed the reservations commercial-decision dependency row, the reservations remaining-work row, the reservations scope-risk reference, and stale statements treating reservations decisions as open or as a separately estimated workstream.
- M1 (30/11/2026) and RC1 (17/12/2026) dates are unchanged.
- Output: `D:\qa\delivery-formal\PicPos_Formal_Plan_v3_5.docx` and `D:\qa\delivery-formal\PicPos_Formal_Plan_v3_5.pdf` (30 pages).

## Quotation v4
- Copied the v3 workbook into a new working copy; v3 was not modified. Removed the Reservations main item and full-scope optional row; retained the recipes/manufacturing V1.0 optional extension and the existing styles.
- Updated internal pricing notes to remove Reservations pricing and revised the client schedule note so only the recipes/manufacturing extension is identified as outside the agreed system date.
- Live formulas and LibreOffice recalculation verified: subtotal USD 11,250.00; 10% system-line discount USD 803.57; total after discount USD 10,446.43; total received USD 4,493.36; net required USD 5,953.07.
- Exact labeled result cells: `D26` «الإجمالي بعد الخصم»; `D34` «إجمالي المدفوع سابقاً»; `D35` «الصافي المطلوب».
- Payment reconciliation: 2,100 + 1,691 + (35,673 / 50.79 = 702.36) = 4,493.36 USD. VAT formula remains live and blank at the default blank rate; a 14% test produced 1,462.50 USD. The upcoming-payment check remains live; with a matching 7,415.57 USD schedule in the VAT test, `D46` returned `OK`.
- Output: `D:\qa\delivery-quote\PicPos_Quotation_v4.xlsx`.

## Checks and owner follow-up
- The requested no-path/no-filename regex found 0 hits in the final DOCX and 0 hits across all 30 PDF pages. PDF signature is `%PDF-`; pages were rendered with PyMuPDF and visually reviewed (all pages, with final patched pages 4 and 26–28 reviewed again). The company stamp remains visible.
- Quotation verification script: 29/29 checks passed. LibreOffice recalculation passed for the delivered workbook and the VAT/schedule behavior test.
- Not stated literally in the owner's decision: the finding-row-6 note that the original catalog-link observation and the supplied design reference can be discussed separately if requested is an implementation of the requested handling, not part of the quoted decision. The recipes/manufacturing scope, estimates, dates, and optional price are retained from the prior plan/quotation, not added by this decision.
- Owner to verify: whether the quotation date should remain 13/11/2026 despite the 14/11/2026 management decision; whether the retained optional recipes/manufacturing scope and 2,275 USD estimate remain approved; and whether to raise the original catalog-link/design-reference discussion now or only if requested.
- No product code or source-version file was changed. QA helper scripts and render previews are retained only under the allowed delivery folders; the initial PDF export was preserved under `D:\qa\logs\PicPos_Formal_Plan_v3_5_initial_export.pdf` rather than discarded.
