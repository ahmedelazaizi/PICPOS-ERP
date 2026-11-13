# Quotation — notes (13/11/2026)

Outputs in `D:\qa\delivery-quote\`: `PicPos_Quotation.docx/.pdf` (3 pages, blank lump-sum cells), `PicPos_Quotation_Calculator.xlsx` (2 sheets, RTL, live formulas), `build_quote.py` (regenerator), `build_calculator.py`, `verify_quote.py`.

## !! Arithmetic discrepancy in the brief
35,673 EGP / 50.79 = **702.3627** USD (not 702.34 / "702.3430"). Hence total received = 2,100 + 1,691 + 702.36 = **4,493.36 USD**, not 4,493.34.
The documents use the computed values (702.36 / 4,493.36), so the shown "35,673 at 50.79" reconciles. If the owner insists on 4,493.34, either the EGP amount or the rate differs
(35,673 / 702.34 = 50.79 only approx. -> 50.7923; 702.34 x 50.79 = 35,671.9). Owner must confirm the EGP amount / rate; changing it = edit constants `EGP`, `EGP_RATE` in build_quote.py and cells C33/D33 in the workbook.

## Numbers
- Rate 5.00 USD/h. Reservations first release 258/322/454 h = 1,290 / **1,610** / 2,270. Full scope 448/562/788 = 2,240 / 2,810 / 3,940 (option, outside total).
- Recipes/Manufacturing extension (outside total): 95/119/152 + 51/64/82 + 40/50/64 = 186/233/298 h = 930 / 1,165 / 1,490.
- Project total = items 1,3,4,5,6 (owner lump sums) + 1,610.00. Remaining = total - received. Maintenance, VAT: separate, not in total.

## Workbook (sheet "عرض السعر" + "الساعات")
Inputs (yellow, unlocked, validation >= 0): E9, E11:E14 lump sums; E18 maintenance; E25 VAT % (0-100); E39:E42 schedule amounts, B39:B42 dates (date validation), C39:C42 milestones; الساعات!B3 rate, B4 scenario list (متفائل/مرجّح/متشائم), B8:D12 hours. Sheets protected without password.
Formulas: E10 = INDEX(hours row, MATCH(scenario)) x rate; E15 = SUM(E9:E14); E33 = C33/D33 (full precision); E34 = ROUND(SUM(E31:E33),2); E35 = IF(5 lump sums entered, ROUND(E15-E34,2), ""); E44 = OK (green) / "فرق: x $" (red) / waiting.

## Verification (verify_quote.py, LibreOffice recalculation of copies, temp dir only)
- Blank workbook: Reservations 1,610.00; EGP line 702.3627 (full precision); received 4,493.36; remaining blank. PASS.
- Dummy 1000/500/400/300/200 + 1,610 -> total 4,010.00; remaining -483.36 = 4,010 - 4,493.36; schedule 3,000 -> red difference. PASS.
- Schedule set to the exact remaining -> "OK". PASS. Scenario switch to pessimistic -> Reservations 454 h = 2,270.00. PASS.
- Regenerator tested with dummy JSON to a temp folder (docx+pdf built, totals 6,010.00 / remaining 1,516.64 rendered); delivered files contain no dummy numbers.
- Delivered PDF text scanned: no paths / file extensions.

## Regenerator
`python build_quote.py --json amounts.json [--out-dir DIR --name BASE --no-pdf]`; keys: picpos, cashier, van, warehouse, admin, maintenance, vat_percent, schedule[{date,amount,milestone}]. Missing = blank. Totals fill only when all five lump sums are given. Note: the workbook is not regenerated from the JSON (owner types into it).

---
## v2 (Excel only) — `D:\qa\delivery-quote\PicPos_Quotation_v2.xlsx`
Sheets: «عرض السعر» (main), «حساب الساعات» (method + per-day table, 138 days), «المنهجية» (plain Arabic). Regenerate: `python build_v2.py` (imports `hours_calc.py`, reads git of D:\PICPOS-ERP read-only; then recalc with LibreOffice so cached values exist). Check: `verify_v2.py` (temp copies in `check_v2\`, all PASS, 231 formulas).
Key cells (main sheet): rate B7 (=15); scenario B8; adjustment factors D13:D20; include switches D25:D26; maintenance G31; VAT % G32; payments G36:G38, received G39 (=4,493.36); schedule A43:G46, check G48; bottom frame: **Total G51**, VAT G52, **Paid G53**, **Net required G54**.
Hours (activity-based, wall-clock, git history all branches, 2,285 raw / 2,282 unique commits, 138 active days, 378 sessions): total 823.64 h = 12,354.60 USD; net 7,861.24 USD with Section B excluded.
Method: gap >90 min splits sessions; +30 min lead-in; min 0.5 h; max 14 h (split at largest gap); overlapping parallel streams counted once; day = UTC+3; allocation by changed-file counts (no *.g.dart/lock; i18n json follows commit's other files). docs/specs/tools/.agents/design hand-off/patches -> separate row «التخطيط والتوثيق والأدوات وضمان الجودة»; server/web_app/web/supabase/docker -> separate row «الخادم السحابي وتطبيق الويب»; other packages, db, invoice_templates, root build files -> desktop.
Caveat: file-count allocation gives the mobile apps/client lib only ~1–4 h each (sensitivity with per-commit time allocation gave the same picture); owner adjusts with factors. Net with VAT filled = total + VAT − paid.


---
## v3 (Excel only, lump-sum pricing) - `D:\qa\delivery-quote\PicPos_Quotation_v3.xlsx`
Regenerate: `python app_metrics.py` (read-only repo scan -> app_metrics.json), `python build_v3.py <raw.xlsx>`, then LibreOffice recalculation to the final file (the recalculate command refuses to overwrite an existing output). Check: `python verify_v3.py <raw.xlsx>` (temp copies in check_v3, 28 checks, all PASS). v2 and earlier untouched.
Sheets: "عرض السعر" (client), "ملاحظات وشروط" (client), "تقدير التطبيقات (داخلي)" (internal, red tab, banner "داخلي — احذفه قبل الإرسال", visible - owner deletes before sending). RTL, Tahoma, protected without password, 55 formulas, no macros, A4 landscape fit-to-width, no hours/paths in client sheets.
Inputs (yellow): B7 pricing rate 56 (named range سعر_صرف_التسعير), B8 third-payment rate 50.79, B9 VAT %, B10 discount base (1 = main system only, default; 2 = core subtotal), B11 discount % (10%), C16:C20 EGP lump sums, D21 Reservations USD, D37 maintenance, A41:D44 schedule, D50:D51 optional USD, E50:E51 include switches (0).
Prices: system 450,000 EGP = 8,035.71 USD; admin 60,000 = 1,071.43; cashier 45,000 = 803.57; warehouse 40,000 = 714.29; van 35,000 = 625.00 (apps avg 45,000 EGP); Reservations 3,150.00 USD (176,400 EGP ref).
Totals: subtotal D22 = 14,400.00; discount D24 = -803.57 (10% of system line); **total after discount D26 = 13,596.43**; **received D34 = 4,493.36** (2,100 + 1,691 + 35,673/50.79 = 702.36); **net required D35 = 9,103.07**; VAT D27 (blank unless B9); schedule sum D45, check D46:E46 (green OK / red difference).
Formulas: D(item) = ROUND(EGP/$B$7,2); Reservations EGP ref = ROUND(USD*$B$7,2); D24 = -ROUND($B$11*IF($B$10=2,D22,D16),2); D23 = SUMPRODUCT(optional USD, switches); D26 = ROUND(D22+D23+D24,2); D35 = ROUND(D26+N(D27)-D34,2).
Optional (Section B, outside base total unless switch = 1): Reservations full scope 5,485.00 USD; Recipes & Manufacturing V1.0 2,275.00 USD. Basis (internal only): 450,000/56/823.64 h = 9.76 USD/h; 322 h -> 3,142 (rounded 3,150); 562 h -> 5,485; 233 h -> 2,274 (rounded 2,275). All editable initial estimates.
Verification (LibreOffice recalculation of temp copies): base values above PASS; base=2 -> discount -1,440.00, total 12,960.00; switch E50=1 -> total 19,081.43; both switches -> optional 7,760.00, net 16,863.07; VAT 14% test -> VAT 1,903.50, net 11,006.57; schedule 5,000 + 4,103.07 -> "OK"; partial -> red "فرق: -4,103.07 $"; rate 50 -> system 9,000.00 and third payment unchanged 702.36. Main sheet rendered and inspected (one layout fix: check cell widened).
### Internal metrics (app_metrics.py; non-blank Dart lines lib+test, screens = files under screens, tests = test()/testWidgets() calls, endpoints = distinct shared-client operations referenced in the app, commits = git log --all --no-merges -- <dir>)
| App | lib lines | test lines | screens | test files | tests | endpoints | commits | composite | rank | price EGP |
|---|---|---|---|---|---|---|---|---|---|---|
| admin | 2,227 | 2,211 | 6 | 13 | 53 | 11 | 90 | 0.483 | 4 | 60,000 |
| cashier | 6,906 | 4,654 | 13 | 23 | 157 | 25 | 94 | 0.929 | 1 | 45,000 |
| warehouse | 5,038 | 2,739 | 17 | 22 | 131 | 28 | 56 | 0.819 | 2 | 40,000 |
| van | 5,545 | 2,426 | 15 | 19 | 107 | 10 | 95 | 0.722 | 3 | 35,000 |
Composite = mean of (total lines, screens, tests, endpoints, commits) each divided by the max among the four. Admin is priced highest by owner rule although it ranks last by metrics (stated in the internal sheet). Rules checked in the sheet: each >= 30,000, avg 45,000 >= 30,000, admin >= 1.1 x next, order of the other three follows metric rank.
