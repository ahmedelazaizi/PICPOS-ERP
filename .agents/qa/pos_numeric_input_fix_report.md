# إصلاح DEFECT-196 — مدخلات الأرقام في شاشة البيع الحيّة PicPos

المنفِّذ: Avalon · التاريخ: 2026-12-04 · لا commit ولا push.

## الخلاصة

- أُصلحت **ثلاثة** مواضع نصٍّ يدوي في `lib/presentation/pos_picpos/**` (أربع قراءات `double.tryParse` + قراءة يدوية واحدة بـ`replaceAll`) وتُقرأ الآن بـ`NumberUtils.tryParseLocale`.
- (قيد الجولة الأولى، رُفع في التصحيح: حوار الوزن في `pos_payment_dialogs.dart` كان يُعدّ مجمَّداً خطأً؛ المجمَّد خمسة ملفات أخرى. أُصلح الآن؛ انظر القسم الأخير.)
- `NumberUtils.tryParseLocale` **لم يُغيَّر** (لا خلل مُثبت).

## ما يفعله `tryParseLocale` (قراءةٌ كاملة لـ `number_utils.dart:65-82`)

1. `null` أو نص فارغ بعد `trim()` ⇒ `null`.
2. يحوّل الأرقام `٠-٩` إلى لاتينية.
3. يحوّل `٫` و`،` و`,` إلى `.` (**كلّ فاصلة فاصلةٌ عشرية**).
4. يحذف كل ما ليس رقماً أو `.` أو `-`.
5. `double.tryParse` على الناتج.

نتيجتان تهمّان القرار (مؤكَّدتان باختبار `test/unit/locale_number_parse_test.dart` الموجود قبلي):
- «1,000» ⇒ **1.0** (لا فاصل آلاف)؛ «1.234,5» و«1,234.5» ⇒ `null`.
- الحروف تُحذف: «abc» ⇒ `null`، لكن «5a» ⇒ 5، و«1e3» ⇒ 13 (كان `double.tryParse('1e3')` = 1000). حالتان هامشيتان لا تظهران مع مفاتيح رقمية؛ تُذكران هنا ولم أعالجهما.

## الجرد (1) — كل موضع يحلّل رقماً في `lib/presentation/pos_picpos/**` ومسار البيع الحيّ

| الملف:السطر | يقرأ | المصدر | القرار |
|---|---|---|---|
| `screens/picpos_pos_cart_edit.dart:204` | كمية السطر (F6) | حقل نصّ يدوي | **أُصلح** |
| `screens/picpos_pos_cart_edit.dart:205` | سعر السطر (F6) | حقل نصّ يدوي | **أُصلح** |
| `screens/picpos_pos_cart_edit.dart:206` | خصم السطر % أو قيمة (F6) | حقل نصّ يدوي | **أُصلح** |
| `widgets/picpos_items_table.dart:645` | كمية/سعر/خصم خانات الجدول (`_NumberCell._commit`، الخلايا الثلاث) | حقل نصّ يدوي | **أُصلح** (+ مرشّح الإدخال) |
| `widgets/picpos_loyalty_redeem_dialog.dart:64` | مقدار الاستبدال (قيمة/نسبة/نقاط) | حقل نصّ يدوي، `replaceAll(',', '.')` يدوياً | **أُصلح** (+ مرشّح الإدخال) |
| `providers/picpos_search_controller_barcode.dart:106` | وزن/سعر من باركود ميزان (احتياطي) | **نظام**: باركود | **لم يُغيَّر** (انظر الدليل) |
| `providers/picpos_search_controller_barcode.dart:84` | PLU (`int.tryParse`) من باركود | **نظام** | لم يُغيَّر |
| `widgets/picpos_numeric_keypad_dialog.dart:115` | لوحة الأرقام | يدوي | **سبق أن كان** `tryParseLocale` |
| `widgets/picpos_numeric_keypad_dialog.dart:168` | `double.parse(_parsed!.toStringAsFixed(..))` | قيمة مُحلَّلة سلفاً | لا شيء |
| `widgets/picpos_cost_required_dialog.dart:15` | تكلفة صنف | يدوي | **سبق أن كان** `tryParseLocale` |
| `screens/picpos_pos_quick_return_lines_editor_dialog.dart` | كمية المرتجع السريع | لوحة الأرقام (`PicPosNumericKeypadDialog`، السطر 155) | لا `tryParse` في الملف؛ سليم |
| `screens/picpos_pos_no_invoice_return.dart` ، `picpos_pos_quick_return_cart.dart` | سطور المرتجع | باركود (`ScaleBarcodeHandler`) ولوحة الأرقام | لا قراءة نصّ يدوي |
| `screens/picpos_pos_checkout_support.dart` ، `picpos_pos_checkout.dart` | الدفع | لا `tryParse` في `pos_picpos/**` (قيم الدفع تأتي من حوار مشترك في `pos/` المجمَّد) | لا قراءة هنا |
| `screens/picpos_pos_product_entry.dart:59` | وزن حيّ | `PosDialogs.showWeightInput` في `pos/` المجمَّد | **غير مُصلَح** (DEFECT-200) |

بحثتُ `double|int|num .tryParse|parse` و`tryParseLocale` و`TextEditingController|TextField` في كل `lib/presentation/pos_picpos/**`؛ المواضع أعلاه هي كلّها.

خارج النطاق ووُثّق دون تغيير: `lib/presentation/picpos_shell/picpos_return_form_kit.dart:679` (كمية المرتجع في شاشتي المرتجعات) ⇒ DEFECT-201. وفي `lib/presentation/pos/**` المجمَّد مواضع كثيرة بـ`double.tryParse` (قرأتُها في البحث ولم ألمسها) ⇒ DEFECT-200.

### دليل قرار باركود الميزان (لم يُغيَّر)

- المسار لا يبلغ السطر 106 إلا إذا كان `barcode.length == 13 && barcode.startsWith('2')` (`picpos_search_controller_barcode.dart:44-52`): `startsWith('2')` لاتينيّ، فباركودٌ بأرقام عربية يسقط قبل ذلك أصلاً.
- `valueStr = barcode.substring(7, 12)` أرقامُ ملصق ميزان (فايرْبيرد/أكلاس) مطبوعةٌ رقمياً، ثم `/1000`؛ القيمة قادمة من جهاز لا من كاتبٍ يدوي، و`tryParseLocale` كان سيعطي النتيجة نفسها لنصٍّ لاتيني.
- لم أقرأ مواصفات جهازٍ بعينه؛ الدليلُ هو بوّابة `startsWith('2')` والمعالج الرئيسي `ScaleBarcodeHandler.tryParse` (في `pos/` المجمَّد، لم يُقرأ بتعمّق). **لم يُغيَّر** ولا يلزم.

### قرار فاصل الآلاف (الولاء والجدول)

- حوار الولاء كان `replaceAll(',', '.')` ثم `double.tryParse` ⇒ «1,5» ⇒ 1.5 و«1,000» ⇒ 1.0. و`tryParseLocale` يعطي الأمر نفسه تماماً (كلّ فاصلة ⇒ `.`)؛ **لا تعارض**، فلا فاصل آلاف في مبلغ النقاط قبل ولا بعد. أبقيتُ السلوك.
- **تغيّر سلوكٌ واحد في الجدول**: مرشّح الإدخال القديم `[0-9.]` كان يُسقط الفاصلة بصمت فيتحوّل «3,5» المكتوب بلوحة مفاتيح فيزيائية إلى **35** (قياس الاختبار قبل الإصلاح: `Actual: <35.0>`)، وهو أخطر من الرفض. بعد الإصلاح «3,5» ⇒ 3.5، و«1,000» ⇒ 1.0 (لا 1000). هذا متّسق مع لوحة الأرقام ومع BUG-U14؛ وأُبلغ به لأن من اعتاد كتابة «1,000» لألفٍ سيحصل على واحد. لوحة الأرقام (الطريق المعتاد باللمس) لم تتغيّر.

## fail-first (2)

الاختبارات الجديدة (كلها LF، الأولى والثانية والثالثة لا تستعمل قاعدة المالك):
- `test/widget/pos_picpos/picpos_numeric_input_locale_test.dart` — جدول السلة (كمية وسعر) + حوار الاسترداد.
- `test/widget/pos_picpos/picpos_numeric_input_line_edit_arabic_test.dart` و`..._latin_test.dart` — حوار F6 يقوده `test/helpers/picpos_line_edit_driver.dart` على شاشة `PicPosPosScreen` الحقيقية (قاعدة ذاكرة).

**قبل الإصلاح** (عبر `tool\qa\run_full_gate.ps1`، السجلات في `D:\qa\logs\`):

- `full_gate_picpos_20261204_102737.log` (الملف الأول): `+9 -13` ثم أخطاء؛ المقتطفات:
  - «٣٫٥» ⇒ `Expected: a numeric value within <1e-9> of <3.5>  Actual: <5.0>` (لم تتغيّر الكمية)
  - «3,5» ⇒ `Expected ... <3.5>  Actual: <35.0>`
  - «٣،٥» و«١٢٣٫٤٥» و«٢» و«٠٫٢٥٠» ⇒ `Actual: <5.0>`
  - السعر «١٢٣٫٤٥» ⇒ `Actual: <20.0>`
  - الاسترداد «٢٠» و«٢٫٥» و«٢،٥» و«١٢٫٤٥» و«٢» و«٠٫٢٥٠» ⇒ `Expected: exactly one matching candidate  Actual: _KeyWidgetFinder:<Found 0 widgets with key [<'loyalty_redeem_preview_discount'>]: []>` (المعاينة لا تظهر لأن المرشّح يحذف الأرقام العربية)
  - الحالات اللاتينية «3.5» «12» «0.250» و«20» و«2.5» **نجحت** قبل الإصلاح (هي خطّ انحدار).
- حوار F6 (الملفان، مع إعادة سطر `cart_edit` مؤقتاً إلى `double.tryParse`): `full_gate_picpos_20261204_104548.log` (عربي): `Expected ... <3.5>  Actual: <1.0>`؛ `full_gate_picpos_20261204_104611.log` (لاتيني/فاصلة): `Expected ... <12.5>  Actual: <10.0>` (السعر «12,5» مرفوض فبقي 10).

## الإصلاح (3)

بتعديل `Edit` فقط:

- `picpos_pos_cart_edit.dart`: ثلاثة أسطر `double.tryParse(x.text.trim())` ⇒ `NumberUtils.tryParseLocale(x.text.trim())` (الاستيراد موجود سلفاً). `trim()` والحدود و`?? ` و`null` كما هي.
- `picpos_items_table.dart`: سطر `_commit` ⇒ `NumberUtils.tryParseLocale(...)`، مع استيراد `number_utils.dart`، ومرشّح الإدخال `[0-9.]` ⇒ `[0-9٠-٩.,٫،]` (بلا المرشّح لا يستقبل الحقلُ الأرقامَ العربية أصلاً فلا يفيد تغيير القراءة وحده).
- `picpos_loyalty_redeem_dialog.dart`: السطر 64 ⇒ `NumberUtils.tryParseLocale(_ctrl.text.trim())`، مع الاستيراد، ومرشّح الإدخال `[0-9.,]` ⇒ `[0-9٠-٩.,٫،]`.

لا تغيير في تقريب أو خصم أو ضريبة أو رسائل خطأ. لم يُلمس `lib/presentation/pos/**` ولا `weight_input_dialog.dart` ولا أي جدول Drift أو `database.dart` أو `*.g.dart` أو الترحيل؛ لا `build_runner`؛ لا `dart format`.

## اختبارات الانحدار (4)

الحالات في الملفات الثلاثة (بعد الإصلاح نجحت كلها):
- لاتيني: «3.5» «12» «0.250» (كمية)، «20» «2.5» (استرداد)، «3.5» في F6.
- عربي-هندي: «٣٫٥» «١٢٣٫٤٥» «٢» «٢٠» «١٢٫٤٥».
- فاصلة: «3,5» و«٣،٥» و«2,5» و«٢،٥» و«12,5» (F6).
- JOD ثلاث خانات: «٠٫٢٥٠» ⇒ 0.25 (كمية الجدول والاسترداد وخصم F6).
- فارغ: كمية الجدول «» ⇒ تبقى 5 (يُرفض ولا يُصفَّر، كالسابق).
- «٠» و«٠٫٠» و«0» في الاسترداد ⇒ لا معاينة وزرّ التطبيق معطَّل (الحالة السابقة نفسها).

## ملاحظة اختبارية: DEFECT-199

حوار F6 يُتلف متحكّماته عند الإغلاق بينما يُرسَم في حركة الخروج، فأي إطار بعد «حفظ» يُسقط التأكيد ويُشوّه الشجرة في الاختبار (وسجّلتُه DEFECT-199 دون إصلاح). لذلك يتحاشى السائق الإطارات بعد «حفظ»، ويضمن كل ملف اختبار شاشة كاملة واحداً؛ لأن ثاني اختبار شاشة كاملة في الملف نفسه تعلّق حتى المهلة (3 دقائق) في هذه البيئة (قياس: ثلاث محاولات؛ لم أحدّد السبب الجذري، فقسّمتُه).

## التحقق (أوامر ونتائج)

القياس بعد الإصلاح:

| الأمر | النتيجة |
|---|---|
| `dart analyze lib` | 0 أخطاء (3 issues غير أخطاء، لم أفحصها) |
| `dart analyze test` | 0 أخطاء (336 issues غير أخطاء سابقة؛ لا شيء في ملفاتي: بُحث بالاسم) |
| `run_full_gate.ps1 -Target test/widget/pos_picpos/picpos_numeric_input_locale_test.dart` | `+21: All tests passed!` exit 0 (`full_gate_picpos_20261204_104638.log`) |
| `... picpos_numeric_input_line_edit_arabic_test.dart` | `+1: All tests passed!` exit 0 |
| `... picpos_numeric_input_line_edit_latin_test.dart` | `+1: All tests passed!` exit 0 |
| `... -Target test/structural` | `+1017 ~6: All other tests passed!` exit 0 (`full_gate_picpos_20261204_105250.log`، يشمل سقف حجم الملفات) |

بقية البوابات، كلٌّ بأمر `run_full_gate.ps1 -Target <ملف>` وخرج `exit=0`:

- `test/widget/pos_picpos` (المجلد كاملاً، يشمل الاختبارات الجديدة وسابقاتها): `+94 All tests passed`.
- كل ملفات `test/widget/` المطابقة لـ`pos_*` و`picpos_pos_*` و`task_7_*` (20 ملفاً): كلها `All tests passed`.
- ما يخص الملفات المعدَّلة أو `tryParseLocale`: `loyalty_redeem_dialog_test` (+4)، `screens_theme_contrast_round6a_test` (+6)، `quick_sale_discount_doors_test` (+15)، `picpos_invoice_form_test` (+48)، `unit/locale_number_parse_test` (+8)، `unit/picpos_cart_permissions_test` (+49)، `unit/picpos_add_party_dialog_fork_test` (+7)، `unit/money_field_text_test` (+4)، `unit/pos_cart_item_note_wiring_test` (+5): كلها نجحت.
- (`test/structural/picpos_respects_conditional_permission_test` و`quick_sale_policy_read_style_guard_test` المرتبطان بـ`picpos_pos_cart_edit.dart` داخل `test/structural` أعلاه.)

## ما لم يتحقق / قيود

- حوار الوزن الحيّ: **أُصلح في الجولة التصحيحية** (القسم الأخير).
- لم أقس أثر الإصلاح على جهاز حقيقي ولا بلوحة مفاتيح عربية فعلية؛ الاختبارات تُدخل النص عبر `enterText`.
- لم أشغّل الجولة الكاملة `test/`.
- نهايات الأسطر: **تصحيح** لادّعاءٍ سابق في هذا التقرير كان خاطئاً: قياسي الأول أخذ نسخة HEAD عبر إعادة توجيه PowerShell `>` التي تضيف CR، فبدت CRLF. القياس الصحيح (`cmd /c "git show HEAD:<path> > ملف"` ثم عدّ البايتات): `picpos_pos_cart_edit.dart` HEAD CR=0 LF=376 ← الآن CR=0 LF=376؛ `picpos_items_table.dart` HEAD LF=728 ← 729؛ `picpos_loyalty_redeem_dialog.dart` 203 ← 204؛ `pos_payment_dialogs.dart` HEAD LF=770 ← الآن CR=0 (LF فقط). أي لم تتغيّر النهايات (LF قبل وبعد). `defects_register.md` HEAD CR=1241 LF=1241 ← الآن CR=1256 LF=1256 (CRLF سليم). الملفات الجديدة كلها CR=0.
- لم أتحقق من أن `1e3` و`5a` الهامشيتين لا تظهران في الميدان.

## جولة التصحيح: حوار الوزن وحوارات الدفع في `pos_payment_dialogs.dart` (إكمال DEFECT-196 وإصلاح DEFECT-200)

الإذن: تعديل `lib/presentation/pos/widgets/pos_payment_dialogs.dart` وحده.

**الجرد في الملف (كل ما يحلّل نصاً يدوياً):**

| السطر (قبل) | يقرأ | القرار |
|---|---|---|
| 90-91 | مبلغ بطاقة / كليك (`_recalculate`) | يدوي، أُصلح |
| 100 | مبلغ نقدي (`_recalculate`) | يدوي، أُصلح |
| 392-394 | نقدي/بطاقة/كليك عند التأكيد (دفع متعدد) | يدوي، أُصلح |
| 617 | وزن حوار الوزن `?? 0` | يدوي، أُصلح |
| 724 | رسوم التوصيل | يدوي، أُصلح |

لا `inputFormatters` في الملف ولا عند إنشاء `weightController` في `pos_dialogs.dart:42` (متحكّم بلا مرشّح)، فلا حاجة لتوسيع مرشّح؛ حقل الوزن يقبل الأحرف العربية أصلاً.

**قرار تقني مهمّ:** ملف `pos_payment_dialogs.dart` هو `part of` لـ`pos_dialogs.dart` فلا يقبل `import`، ولا يصل `NumberUtils` من استيرادات المكتبة الأم. إضافة import إلى `pos_dialogs.dart` خارج الإذن، فكتبتُ داخل الملف `_posTryParseLocale` وهي نسخة طبق الأصل من خوارزمية `NumberUtils.tryParseLocale` (أرقام عربية، `٫ ، ,` ⇒ `.`، حذف ما سوى `\d . -`). كان أول إصدار لها (مع تعليق طويل) رفع الملف إلى 30826 بايت فكسر `file_size_ratchet_test` (سقف 30720)، فاختصرتُها (الملف الآن 30230 بايت) دون تعديل أي سقف. **الخيار الأنظف:** إن سمحتَ بسطر import واحد في `pos_dialogs.dart` يُستبدل الدالة المنسوخة بـ`NumberUtils.tryParseLocale`. (سألتُ ولم يتوفر سائل تفاعلي.)

**fail-first:** `test/widget/pos_picpos/picpos_weight_dialog_locale_test.dart` (يستدعي `PosDialogs.showWeightInput` العامة، يكتب النص، يضغط «إضافة»، ويقرأ القيمة المعادة). قبل الإصلاح (`full_gate_picpos_20261204_110443.log`): `+4 -4 Some tests failed`؛ «٠٫٧٥٠» و«١٫٢٥» و«1,25» و«٢» ⇒ `Expected: true  Actual: <false>` (الحوار لا يُغلق لأن الوزن قُرئ 0)؛ ونجحت «0.5» و«2» و«0.750» و«abc» (لا إضافة). بعد الإصلاح: `+8: All tests passed!` (`full_gate_picpos_20261204_111052.log`)؛ «٠٫٧٥٠» ⇒ 0.75 و«١٫٢٥» ⇒ 1.25 و«0.5» ⇒ 0.5 و«abc» ⇒ لا إضافة كالسابق.

**التحقق بعد التصحيح:**
- `dart analyze lib`: 0 أخطاء؛ `dart analyze test`: 0 أخطاء.
- `-Target test/widget/pos_picpos/picpos_weight_dialog_locale_test.dart`: `+8` نجح.
- `-Target test/widget/pos_picpos`: `+102` نجح.
- `-Target test/structural`: `+1017 ~6: All other tests passed!` (مرّة أولى فشل `file_size_ratchet_test` بسبب 30826 بايت كما ذُكر، وبعد الاختصار نجح).
- ما يذكر `pos_payment_dialogs`/`PosDialogs`: `picpos_quick_sale_cash_customer_credit_test` (+6)، `pos_payment_dialog_allowed_methods_test` (+5)، `quick_sale_payment_path_test` (+10)، `screens_theme_contrast_round6a_test` (+6)، `unit/pos_cart_item_note_wiring_test` (+5، في الجولة قبل الاختصار؛ لم يُعَد بعده: الدالة المعدَّلة لا يلمسها): كلها نجحت.

**لم يتحقق / بقي:** مواضع `lib/presentation/pos/**` الأخرى (`pos_dialogs.dart:157` وملفات الدفع الأخرى وغيرها) لم تُلمس ولم يُفحَص أيّها حيّ في PicPos (DEFECT-200). سلوك الحروف الزائدة تغيّر في هذه الحوارات أيضاً («5a» ⇒ 5 بعد أن كان ⇒ 0). لا اختبار لحوار الدفع المتعدد بنص عربي (لم أكتبه).