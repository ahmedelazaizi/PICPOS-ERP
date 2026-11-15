# تقرير الاختبار المرئي E2E لتطبيق Windows (PicPos)

> التاريخ: 2026-11-15. الأداة: `integration_test` على جهاز `windows` (Debug)، بتطبيق حقيقي `lib/main.dart` وقاعدة بيانات **مؤقتة** تحت `D:\qa\visual-tmp` (يتحقق الـharness من المسار قبل أي كتابة ويرفض ما عداه). لا اتصال بـPostgreSQL. كل أمر flutter عبر القفل العام `D:\qa\tools\flutter_serial.ps1`.

## 1. ماذا يعمل

| المكوّن | المسار |
|---|---|
| Harness (إقلاع التطبيق، الإعداد الأولي عبر `SetupFinishRunner` الحقيقي، الدخول، اللقطات، التقاط الأخطاء، حارس المسار المؤقت) | [visual_harness.dart](<../../integration_test/support/visual_harness.dart>) |
| تفاعلات البيع/الدفع/الوردية/التنقل | [pos_flow.dart](<../../integration_test/support/pos_flow.dart>) |
| بذور بيانات QA (منتجات ثلاثة، عميل، مورّد) | [seed.dart](<../../integration_test/support/seed.dart>) |
| الرحلات J1–J10 | `integration_test/j01_…` إلى `j10_…` |
| المشغّل | [run_visual_e2e.ps1](<../../tool/visual_e2e/run_visual_e2e.ps1>) |

المشغّل: `& tool\visual_e2e\run_visual_e2e.ps1 [-Only j01,j02] [-RunName x] [-OsCapture] [-KeepTemp]`. يشغّل `flutter analyze integration_test` أولاً (بوابة أخطاء)، ثم كل ملف رحلة **وحده** بـ`flutter test integration_test\<file> --device-id=windows --dart-define=APP_BRAND=picpos`، ثم يقتل عمليات `PicPos.exe` الناتجة، ويمسح مجلد البيانات المؤقت للملف، ثم يكتب `D:\qa\visual\<RunName>\index.md` (جدول الرحلات + الملفات + كل لقطة: رحلة/خطوة/طريقة/ملف/حالة الرحلة) و`results.jsonl` و`shots.jsonl` و`logs\*.log`.

حواجز أمان ثابتة في الـharness:
- التحقق من أن `PICPOS_DATA_DIR` ومسار قاعدة البيانات تحت `D:\qa\visual-tmp` مرتين (قبل التشغيل وبعد فتح القاعدة).
- **درج النقد:** `CashDrawerServiceIO.rawSink` (البذرة الموجودة في الإنتاج) يلتقط كل كتابة ESC/POS ولا يصل أي بايت إلى الطابعة.
- **الطباعة (إضافة هذه الجولة):** `PdfComputeHelper.nativeLayoutOverride` و`directPrintOverride` (خطّافا الاختبار الموجودان أصلاً) تلتقطان كل مهمة طباعة؛ لا طابعة حقيقية ولا حوار طباعة ويندوز. بدونهما كان إغلاق الوردية يتعلق على حوار الطباعة الأصلي (راجع J7).
- SQLCipher: يُنسخ `sqlite3.dll` المشفّر فوق نسخة Debug قبل أول فتح للقاعدة.

## 2. طريقة اللقطة على Windows (قرار موثّق)

| الطريقة | النتيجة المُقاسة | القرار |
|---|---|---|
| `binding.takeScreenshot` (IntegrationTestWidgetsFlutterBinding) | **يرمي** `MissingPluginException(No implementation found for method captureScreenshot on channel plugins.flutter.io/integration_test)` على Windows. مسجَّل في كل تشغيل بخطوة `probe-binding-takeScreenshot` في J1 (`shots.jsonl`) | مرفوض |
| لقطة OS بـ`PrintWindow` (سكربت [capture_window.ps1](<../../tool/visual_e2e/capture_window.ps1>)، خيار `-OsCapture`) | تنتج صورة 1920×1080 **بيضاء/سوداء فارغة** (مثال `D:\qa\visual\probe1\J1\03_after_login_dashboard__os.png`، كل الصور بالحجم نفسه 15330 بايت) لأن سطح Flutter مرسوم بـGPU/ANGLE ولا تلتقطه `PrintWindow` | مرفوض؛ الخيار باقٍ في المشغّل للتشخيص فقط |
| **الطبقة الجذرية: `renderView.debugLayer.toImage(rect, pixelRatio)` ثم PNG** | يعمل بثبات في كل الرحلات (≈200 لقطة)، بالأبعاد الدقيقة للنافذة المنطقية، بلا اعتماد على نافذة OS أو التركيز | **المعتمد** (`method = flutter-layer` في index.md) |

حدّ معروف: لقطة الطبقة لا ترى عناصر النظام خارج Flutter (شريط عنوان النافذة، حوارات ويندوز الأصلية). الطابعة الحقيقية خارج النطاق.

## 3. أوامر وأزمنة

- رحلة واحدة: `& tool\visual_e2e\run_visual_e2e.ps1 -Only j02 -RunName s_j02` (≈2.5–4 دقائق بين بناء Debug وتشغيل؛ زمن الاختبار نفسه 23–65 ثانية).
- المجموعة كاملة: `& tool\visual_e2e\run_visual_e2e.ps1 -RunName full1`. **`full1`: ≈40 دقيقة** (159–253 ثانية لكل ملف، يشمل الانتظار على القفل العام وإعادة بناء Windows في كل ملف). النتائج: `D:\qa\visual\full1\index.md`.
- بعد إصلاحات الاختبار (J7 خطّافات الطباعة، J9 خطوة الإعدادات): تشغيل منفرد `fix1` (J7,J9) ثم تشغيل كامل ثانٍ `full2` (راجع القسم 4 للنتيجة الأخيرة).
- سجلات: `D:\qa\logs\visual_*_runner.log` و`D:\qa\visual\<run>\logs\`.

## 4. نتائج الرحلات

التصنيف: **PASS** = كل الخطوات والتأكيدات الوظيفية وفحص الـoverflow. **FAIL-LAYOUT-ONLY** = كل الخطوات والتأكيدات الوظيفية نجحت (بما فيها عدد نبضات الدرج) وفشل **فقط** تأكيد عدم وجود RenderFlex overflow (تأكيد لم يُضعَّف) بسبب عيوب منتج مسجلة. **FAIL** = فشل وظيفي.

| الرحلة | المحتوى | النتيجة (`full1` ثم بعد الإصلاح) | النبضات / الطباعة | العيوب المرتبطة |
|---|---|---|---|---|
| J1 | إقلاع + إعداد أولي + دخول + الصفحة الرئيسية | FAIL-LAYOUT-ONLY (23 overflow) | 0 | DEFECT-047، DEFECT-048 |
| J2 | بيع نقدي ببندين + معاينة إيصال + نبضة الدرج | FAIL-LAYOUT-ONLY | **1 نبضة بالضبط** (دفعة واحدة `1b 70 00 19 fa 1b 70 01 19 fa` = pin0+pin1) | 047، 048، 053، 059 |
| J3 | بيع بطاقة (لا نبضة) | FAIL-LAYOUT-ONLY | **0** | 047، 048 |
| J4 | بيع آجل لعميل | FAIL-LAYOUT-ONLY | **0** | 047، 048، 059 |
| J5 | مرتجع بفاتورة | FAIL-LAYOUT-ONLY | 0 | 047، 048، 053، 059 |
| J6 | فاتورة مشتريات بسطر بونص بتكلفة صفر | FAIL-LAYOUT-ONLY (31 overflow) | 0 | 047، 048، **049** |
| J7 | إغلاق الوردية + نبضة | `full1`: FAIL (علّق على حوار الطباعة الأصلي)؛ بعد خطّافات الطباعة (`fix1`): **وظيفياً PASS** → FAIL-LAYOUT-ONLY | بيع 1 + إغلاق 1 = **2**، وملف طباعة التقرير 1 ملتقط | 047، 048، **052** |
| J8 | التقارير بعد بيعة | FAIL (تأكيد مقصود) | 1 | **DEFECT-051** (الرحلة تحمل التأكيد صراحة) |
| J9 | الإعدادات + مفتاح الدرج يُطفأ ثم بيع نقدي بلا نبضة | `full1`: FAIL اختبار (طلبنا خطوة «الدفع» بدل «الطباعة»)؛ `fix1`: تقدّم حتى زر الحفظ الذي صار «حفظ (1)»؛ أُصلح الانتقاء بـ`textContaining('حفظ (')` وتحقق في `full2`: وظيفياً PASS | 0 (محقَّق) | 053، 059 |
| J10 | عربي RTL / إنجليزي LTR عند 1366×768 و1920×1080 | FAIL-LAYOUT-ONLY (24) | 0 | 047، 048، **050** |

> الأرقام النهائية لـ`full2` في القسم 8 (تُحدَّث عند اكتمال التشغيل).

## 5. مسار اللقطات (من `full1`)
جذر: `D:\qa\visual\full1\<Journey>\NN_name.png` (92 لقطة). أهمها:
- Login: `J1\02_login_screen.png`؛ أول تشغيل: `J1\01_first_run_screen.png`؛ الرئيسية (شاشة البيع السريع فارغة): `J1\03_after_login_home.png`
- POS بالأصناف: `J2\04_cart_two_items.png`؛ حوار الدفع: `J2\05_payment_dialog_cash.png`؛ تسلّم النقد: `J2\06_cash_tendering.png`؛ معاينة الإيصال: `J2\09_receipt_preview.png`
- بطاقة: `J3\04_payment_dialog_card.png`، `J3\06_receipt_preview_card.png`؛ آجل: `J4\06_credit_customer_picker.png`
- المرتجع: `J5\04_return_invoice_picker.png`، `J5\05_return_lines_editor.png`
- المشتريات بسطر بونص: `J6\09_bonus_line_zero_cost.png`
- إغلاق الوردية: `J7\05_closing_dialog.png`، `J7\06_closing_reconciliation.png`، `J7\08_after_close.png`
- التقارير: `J8\06_reports_hub_after_sale.png`، `J8\07_sales_report.png`
- الإعدادات: `J9\08_quick_sale_payment_step.png`، `J9\07_quick_sale_policy_expanded.png`
- RTL/LTR: `J10\03_ar_rtl_1366x768.png`، `04_en_ltr_1366x768.png`، `05_ar_rtl_1920x1080.png`، `06_en_ltr_1920x1080.png`

## 6. عيوب مرئية رُصدت بالنظر إلى اللقطات
(المسجَّل منها سابقاً: DEFECT-047…053؛ الجديد من هذه الجولة: **DEFECT-059**.)
1. **تجاوز Overflow** في كل رحلة تفتح البيع السريع: 23 تقريراً في أول لحظة (بطاقات تحميل المنتجات 3px يميناً = 047، وصف أزرار «مصاريف/الدرج/معلقة…» 1px = 048). مشتريات: 8 تقارير إضافية (049). إنجليزي 1366: زر «Bookings» 22px (050) — لقطة `J10\04_en_ltr_1366x768.png` تُظهر الشريط الأحمر/الأبيض على الزر.
2. **قص نصوص:** أزرار أسفل لوحة الدفع («مرتجع»، «الفاتورة السابقة»، «استبدال»…) تظهر بنقاط حذف في بدايتها حتى عند 1600×900؛ عند 1366×768 تتفاقم؛ ترويسات جدول السلة بالإنجليزي تنكسر وسط الكلمة («Discou/nt»، «Quantit/y»).
3. **اتجاه RTL/LTR:** في الإنجليزي (LTR) يبقى ترتيب أعمدة جدول السلة معكوساً (المجموع…المادة من اليسار) ونص مربعات البحث مقطوع من البداية (`…Search for a product`)؛ «المستودع» تبقى عربية داخل الواجهة الإنجليزية. عند 1920×1080 المحتوى لا يستثمر المساحة (شبكة المنتجات في ركن صغير وبطاقات صغيرة جداً).
4. **أرقام وعملة (053):** «JOD 5.750» في حوار الدفع مقابل «د.أ 5.750» في السلة/الإيصال؛ سعر الوحدة في السلة «3.5/2.25/0.5» بمنزلة/منزلتين بينما المجاميع بثلاث منازل؛ كمية «1.0» في معاينة الإيصال بينما الجدول «1»؛ أرقام هندية «١٫٤١٣٫٦٠» في المعاينة الحية لإعدادات البيع السريع وإيصال المعاينة المصغّر مقابل اللاتينية في باقي الشاشة؛ بطاقات مركز التقارير تقرّب 3.500 إلى «4» (051).
5. **نص خام/ bidi (059):** `**مطفأٌ**` بنجمتين حرفيتين في إعدادات الطباعة؛ «* *العميل»؛ عنوان «SINV-1# فاتورة» بدل «فاتورة #SINV-1».
6. **إغلاق الوردية (052):** رأس الحوار بلا عنوان وحوار أبيض داخل واجهة داكنة؛ في `J7\08_after_close.png` يظهر الحوار بمؤشر دوران على زر التأكيد بينما الوردية أُغلقت في القاعدة (الانتظار على طباعة التقرير؛ مع خطّاف الطباعة يكتمل).
7. **قائمة العميل في حوار الدفع الآجل:** القائمة المنسدلة تتجاوز حدود الحوار للأسفل (`J4\06_credit_customer_picker.png`) — ملاحظة تصميم بلا overflow مُبلَّغ.
8. **مفاتيح تقنية ظاهرة:** إعدادات البيع السريع تعرض أسماء المفاتيح (`pos_skip_payment_dialog_single_method`…) لكل صف؛ تقني ومقبول لمسؤول لكنه غير مترجم.
9. **حالات فارغة:** السلة الفارغة («امسح باركود أو اكتب كود الصنف للبدء») والتقارير بلا بيانات تُعرض سليمة؛ لم أرَ حالة فارغة مكسورة.

## 7. ما غُيِّر
**لا تغيير في `lib/` في هذه الجولة** (بذرة `CashDrawerServiceIO.rawSink` موجودة في HEAD، وخطّافات الطباعة `PdfComputeHelper.nativeLayoutOverride/directPrintOverride` موجودة أصلاً بـ`@visibleForTesting`). ما عدّلته:
- `integration_test/support/visual_harness.dart`: خطّافات الطباعة؛ تصنيف FAIL-LAYOUT-ONLY (التأكيد نفسه لم يُضعَّف)؛ تجميع الـoverflow بحسب الموضع؛ حقل `printJobs`؛ مسبار `binding.takeScreenshot`.
- `integration_test/j01…` (المسبار)، `j08…` (نص السبب بذكر DEFECT-051)، `j09…` (خطوة «الطباعة» وزر «حفظ (n)»).
- `tool/visual_e2e/run_visual_e2e.ps1`: عمود «Overflow sites».
- `.agents/qa/defects_register.md`: DEFECT-059.
- نسخ احتياطية: `D:\qa\backup-visual\`.

## 8. نتائج `full2` (التشغيل الكامل بعد الإصلاحات)
حتى لحظة كتابة هذا التقرير (D:\qa\visual\full2\index.md يُكتب عند انتهاء J10):

- J1 ،J2 ،J3 ،J4 ،J6: FAIL-LAYOUT-ONLY كما في ull1 (النبضات: 0 ،1 ،0 ،0 ،0).
- **J7: وظيفياً PASS** (نبضتان = بيع + إغلاق، طباعة تقرير ملتقطة 1) ويفشل فقط على الـoverflow.
- **J9: وظيفياً PASS** (الإعداد pos_open_drawer_on_print=false محفوظ، بيع نقدي بعده = 0 نبضة) ويفشل فقط على الـoverflow.
- J8: FAIL مقصود = DEFECT-051.
- **J5: تعليق (hang) في ull2**: توقف بعد «shift opened through db.openShift (setup)» ولم يصل إلى لقطة الدخول؛ أوقفه حارس المهلة بعد 900 ثانية (خُفّضت المهلة الافتراضية إلى 480 ثانية). نجح J5 (وظيفياً) في ull1 خلال 45 ثانية، فهو تعليق متقطع غير مفسَّر (يُشتبه قفل قاعدة/حلقة بعد openShift المباشر)؛ يحتاج إعادة تشغيل منفرد للتحقق: & tool\visual_e2e\run_visual_e2e.ps1 -Only j05.
- J10: كان قيد التشغيل؛ نتيجة ull1: FAIL-LAYOUT-ONLY.

## 9. ما تبقى
- طابعة حرارية ودرج حقيقيان (القص، الهوامش، التنقيط، زمن النبضة عبر PowerShell/winspool) — لا يثبت إلا على جهاز حقيقي (PRN-004/PRN-010).
- مثبّت Windows (Release/Inno) وتشغيل على جهاز نظيف؛ اختبار على نسخة Release بدل Debug.
- الهاتف (Android) عبر `tool/device_lab` — لم يدخل في هذه الجولة.
- إصلاح عيوب الـoverflow ليتحوّل FAIL-LAYOUT-ONLY إلى PASS؛ ثم تشغيل مقارنة صور (golden) مقابل `D:\qa\visual\<baseline>` (غير مبنيّة بعد).
- مسارات غير مغطاة: مرتجع بلا فاتورة/استبدال، دفع مختلط، شاشة PosScreenV2 القديمة (D5–D7 في الخطة).
- زمن التشغيل الكامل ≈40 دقيقة لأن كل ملف يعيد بناء Debug؛ تسريعه بجمع الرحلات في ملف واحد غير ممكن لأن `main()` وحدة العملية الواحدة (singletons) تمنع إعادة الإقلاع داخل الملف نفسه.

