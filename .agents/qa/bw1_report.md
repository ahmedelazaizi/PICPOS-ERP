# تقرير B-W1 — ترتيب B لفاتورتَي المبيعات والمشتريات

- الفرع `lane/bw1` عند `07e8a01ee` · بلا commit ولا push · البداية ~19:07 يوم 2026-12-26.
- **الحالة: التنفيذ مكتوب، والتحقق النهائي غير مكتمل** — التشغيل الأخير للاختبارات لم يأخذ قفل flutter المشترك.
- اللقطات (16 لكلٍّ: الفاتورتان × 1366×768 و1100×700 × فاتح وداكن × فارغة وببنود): `.agents/qa/evidence/bw1/before/` من كود `07e8a01ee`، و`after_run1_before_last_fixes/` **قبل آخر إصلاحات** (لا توجد لقطات للحالة النهائية).

## ما أُنجز

الفاتورتان ودجتٌ واحد (`lib/presentation/invoice_form_picpos/`) فرُتّبتا معاً على النمط B4:

- ترويسة مستند 48: «رجوع» · العنوان والرقم والحالة ← «ملاحظات» و«معاينة A4 (بلا حفظ)».
- عمود بيانات 276 (232 حين يقلّ عرض المحتوى عن 1000): الطرف، ثم الحقول القابلة للتحرير، ثم المقفولة، و«أمر الشراء المصدر» أسفله.
- سطر الإضافة والبنود بارتفاع كامل، والتنبيهات سطراً تحت الجدول.
- شريط سفلي بعرض الصفحة: خصم واستحقاق · طريقة الدفع والمدفوع والمتبقي · الإجماليات · الصافي والاعتماد. دون 1080 تصير الإجماليات سطراً فوق المناطق.
- الحوارات على `PicPosDialog`: تجاهل الفاتورة، استبدال البنود، الدفع الجزئي، تجاوز الحد، منتقي البحث؛ والملاحظات ورقة جانبية. المسميات والمفاتيح والقيم المرجعة كما كانت.

**موضع «موظف البيع»:** في عمود فاتورة المبيعات تحت العميل وفوق «المخزن» (تعليق في `picpos_invoice_header.dart`). لم يُضف الحقل ولا استدعاء الطلبات.

**قوائم الفواتير:** لم تُمسّ؛ الخطة تضعها في الدفعتين 2-أ و2-ب لا 1-أ/1-ب.

## ما تغيّر في السلوك الظاهر (بلا تغيير منطق ولا ما يُحفظ)

- رسالة المنع (SnackBar) صارت فوق الشريط السفلي كي لا تغطي زر الاعتماد.
- «مراجعة واعتماد» نصه أبيض في الوضعين (كان في الداكن يبدو معطَّلاً، قبل هذه المهمة)، والصافي بحبر الهوية المقروء.
- دائرة الأحرف في خانة الطرف تُخفى في العمود الضيق، ومؤشر الحد يلتف سطرين.
- أعمدة الجدول: الكمية والسعر والضريبة والخصم أوسع، واسم الصنف يدفع الثمن؛ والوحدة تُدمج شارةً في خانته حين يضيق.
- حقل الملاحظات يأخذ التركيز عند فتح ورقته.

## الملفات

- معدّلة: `picpos_invoice_{bar,cash_rules,density,form,header,layout,line_cells,lines,money,one_time_customer}.dart` · `picpos_party_{credit_line,search_field}.dart` · `shared_widgets/credit_limit_indicator.dart` (وسيط `maxLines` اختياري، افتراضه 1).
- جديدة: `picpos_invoice_dialogs.dart` · `picpos_invoice_quick_add.dart`.
- `picpos_shell/**` لم يُلمس. ملفات مجمّدة: لم يُعدَّل أي منها.
- `en.json`: لا نص جديد.

## اختبارات عُدّل توقّعها (لأن B غيّر الترتيب)

- `compact_layout` و`in_content_area` و`bottom_bar`: صفّا الترويسة/الأعمدة الثلاثة ← عمود المستند؛ «رجوع» و«ملاحظات» و«معاينة» ← الترويسة.
- `compact_layout` و`lines_composition`: دمج الوحدة يتبع عرض الجدول بعد طرح العمود الجانبي.
- `form_test`: حوار الاستبدال صار `PicPosDialog` بدل `AlertDialog`.
- جديدة: `test/widget/design_b/bw1_invoice_actions_test.dart` و`bw1_invoice_shots_test.dart`.

## التحقق

| الفحص | النتيجة |
|---|---|
| `dart analyze lib` + `design_b` + 4 ملفات اختبار (20:05–20:11) | بلا أخطاء ولا تحذيرات؛ 11 ملاحظة info قديمة |
| `dart analyze lib\presentation\invoice_form_picpos` على الحالة النهائية | No issues found |
| `verify_delivery.ps1 -Base 07e8a01ee` | FAIL=0 · WARN=1 (عمليات dart/flutter شغّالة) |
| تشغيل 1 (20:02): لقطات + 17 ملف اختبار للفاتورة | **281 نجحت، 19 سقطت** |
| تشغيل 2 على الحالة النهائية | **لم يعمل**: انتظر القفل من 20:04 إلى 20:55 ثم ألغيته عند حدّ الوقت |

إذن **لا يُعدّ أي اختبار ناجحاً على الحالة النهائية**، ولا `design_b` (ومنها البيع السريع والاختبار الجديد `bw1_invoice_actions_test`) ولا `test/structural` شُغّلت قط في هذه المهمة.

سقوط التشغيل 1 وما فُعل بعده (كله غير مُثبت بتشغيل):

- توقّعات ترتيب قديم (صفّا الترويسة، مواضع «رجوع/ملاحظات/معاينة»، دمج الوحدة): حُدّثت الاختبارات.
- فيضان 12 بكسلاً في هاتف الطرف عند 1100: أُخفيت دائرة الأحرف في العمود الضيق.
- عمود الخصم انسحق عند 820 (6.5 بكسل): وُسّع العمود ورُفع أدنى عرض للجدول إلى 638.
- `picpos_line_tax_rate_test` (حالتان): أرجّح أن رسالة المنع غطّت زر الاعتماد؛ رُفعت فوق الشريط. **استنتاج لا إثبات.**
- `form_test` استبدال البنود: الحوار صار `PicPosDialog`.
- ظاهر في لقطات التشغيل 1: بلا نسبة في حبّة الضريبة وسعر مبتور عند 1100؛ وُسّع العمودان.

التشغيل المطلوب قبل الدمج:

```powershell
$env:PICPOS_GOLDENS='1'; $env:PICPOS_SHOTS_TAG='bw1_after'
$t = @('test/widget/design_b','test/structural',
  'test/widget/invoice_in_content_area_test.dart','test/widget/sales_invoice_branch_and_preview_test.dart',
  'test/widget/purchase_cost_field_test.dart','test/widget/screen_tabs_invoice_exit_test.dart',
  'test/widget/screens_theme_contrast_round6c_test.dart','test/widget/screens_theme_contrast_round7b_test.dart',
  'test/static/picpos_light_surface_guard_test.dart','test/phase1/edit_no_change/purchase_screen_no_change_test.dart',
  'test/integration/purchase_invoice_typed_values_test.dart','test/unit/go_blockers_tax_rate_unit_mismatch_test.dart')
$t += (Get-ChildItem test/widget/picpos_invoice_*_test.dart,test/widget/picpos_line_*_test.dart,test/widget/picpos_party_search_field_test.dart,test/widget/picpos_purchase_account_j1b_test.dart | % { "test/widget/$($_.Name)" })
powershell -NoProfile -File D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File D:\PICPOS-lanes\bw1\tool\qa\with_sqlcipher.ps1 flutter test --no-pub --timeout=8x @t
```

## B-W1-fix (بدأ ~21:17 يوم 2026-12-26)

تشغيل المنسّق (`D:\qa\logs\bw1_lead.log`): 1627 ناجحة و5 ساقطة. هذا القسم يحلّ محلّ «التشغيل 2 لم يعمل» أعلاه.

| الساقط | التشخيص | ما فُعل | تحقّق بتشغيل؟ |
|---|---|---|---|
| `bw1_invoice_actions_test` (4: مبيعات ومشتريات × 1166 و900) | **عيب في الشاشة، لا في التوقّع.** النقر خارج حقل كمية (`onTapOutside` ← `unfocus`) ينقل التركيز إلى نطاق المسار فوق `CallbackShortcuts` فلا يصل F9. هذا من الكود لا من الترتيب الجديد: `picpos_line_number_field.dart` وربط الاختصارات لم يتغيّرا عن `07e8a01ee` (استنتاج من الـdiff؛ لم أشغّل القاعدة). | `Focus` صار `FocusScope` بعقدة `_formScope` (`parentScope` كي يخرج Tab من الشاشة) في `picpos_invoice_form.dart`. لا تغيير في الحفظ ولا الحساب. | **نعم**: 4/4 نجحت (00:54)، والتركيز بعد الاعتماد على `FocusScopeNode` وF9 حفظ. |
| `lines_composition` «المبيعاتُ سبعةٌ» عند 1000 | **توقّع قديم.** عمود المستند يضيّق الجدول فتُدمج «الوحدة» شارةً (مقصود، وحُدّث اختبار المشتريات له سابقاً). | التوقّع يتبع الدمج، وأُضيف للصنف `unitName` ويُتأكَّد أن الوحدة ظاهرة (عموداً أو شارة) عند 1600 و1200 و820. | **لا** (`dart analyze` فقط). |

أثر الإصلاح الظاهر: F2 وF9 وEsc تعمل بعد النقر في أي مكان من الشاشة، وEsc يسأل قبل فقد البنود.

- `bw1_invoice_actions_test`: أُضيف تأكيدان بعد زر الاعتماد (`[false]`) وبعد F9 (`[false, false]`) **بعد** التشغيل الناجح؛ القيمتان طبعهما ذلك التشغيل، والملف بصيغته الأخيرة لم يُشغَّل.
- `dart analyze lib` (22:13–22:18، بعد الإصلاح): 10 ملاحظات info، لا شيء منها في `invoice_form_picpos`، بلا أخطاء ولا تحذيرات. والملفات الثلاثة المعدّلة: No issues found.
- `verify_delivery.ps1 -Base 07e8a01ee` (22:18): FAIL=0 · WARN=1 (عمليات dart/flutter شغّالة).
- **لم يعمل:** المجموعة الكاملة و`test/structural` ولقطات «بعد». انتظرت القفل المشترك 55 دقيقة للتشغيل الأول، ومن 22:18 إلى 22:52 للثاني خلف تشغيلات `t2` و`t4` و`int43`، ثم ألغيته.
- **فيضان 12 بكسلاً عند 1100 والسعر المبتور: لم يُتحقَّق من زوالهما.** إصلاحاهما من العامل السابق، ولا لقطة للحالة النهائية. في `after_run1_before_last_fixes/purchase_1100_light_lines.png` (قبلهما) يظهر أيضاً: حبّة ضريبة بلا نسبة، و«منها ضريبة» وتاريخ الاستحقاق مبتوران؛ تُفحص هذه في اللقطات الجديدة.
- التشغيل المطلوب قبل الدمج (يشمل `test/structural` واللقطات في `build/design_b_shots/bw1_after/`، والسجل `build/bw1fix/full.log`):

```powershell
powershell -NoProfile -File D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File D:\PICPOS-lanes\bw1\build\bw1fix\full.ps1
```

- كتبت سجلّ تشغيلي الأول في `D:\qa\logs\bw1fix_diag.log` (خارج الشجرة، خطأ مني)، ثم نقلته إلى `build/bw1fix/diag.log`.

## ملاحظات باقية

- `picPosHeaderIsThreeColumns` و`headerCellHeightAt` و`kPicPosHeaderThreeColumnsBelow` لم يعد لها مستعمل في `lib`؛ أبقيتها لأن اختبارها قائم.
- في `picpos_invoice_money.dart` كود ميت قديم (`build` و`_hero` و`_payment` و`_actions`) تثبّته اختبارات مصدرية؛ لم ألمسه.
- D0306 (تجاوز الحد) في التصميم مضمَّن داخل صندوق المنع؛ أبقيته حواراً كي لا يتغير سير العمل. ومنتقيات D0301 بقيت في الوسط لا ملاصقة لزرها.
