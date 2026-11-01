# تقرير insights وultrareview وخطة الإصلاح — PicPos (2026-10-30)

## تحديث الحالة 2026-10-30 (بعد جولات التنفيذ)

> **نطاق هذا القسم:** يلخص ما نُفِّذ بعد كتابة التقرير الأصلي أدناه، ويحل محل حالات الجدول القديم عند التعارض. هذه المهمة توثيق فقط: لم يُشغَّل أي أمر build أو اختبار أو التطبيق، ولا توجد نتائج تشغيل جديدة. ما يُوصف هنا بأنه «مختبر» مصدره ما أُبلغ من جولات التنفيذ. تحققت بالقراءة فقط من وجود معظم الملفات والمعرّفات المذكورة.

### (1) حالة البنود 1–15

- **البنود 1–13 و15:** منفذة ومختبرة بحسب ما أُبلغ من جولات التنفيذ.
- **البند 8:** أُصلح مسار المقر، فتُكتب `business_profile` والأعلام محلياً في `lib/presentation/screens/first_run/first_run_finish_server.dart`. لم يُؤكَّد أن هذا هو سبب حالة المالك، لكن المالك أكد أنه استعمل مسار المقر. هذا يخالف الفرضية الواردة في السؤال 2 من الملحق (الخادم فقط)، ولم يُتحقق بعد من القيمة المكتوبة فعلياً.
- **البند 14:** جولات 1–7 على نحو 400 ملف: استُبدلت `AppColors` الثابتة بأدوار picpos، ورُفع `fontSize` الذي يساوي 10 أو أقل إلى 11، وأُضيفت أداة `test/support/contrast_audit.dart`. بقيت مواضع بلا `context`، ولم تُجرَ معاينة بصرية للوضعين الفاتح والداكن.

### (2) الإصلاحات الأمنية والاستقرار المنفذة

منفذة، ولم تُعَد اختباراتها في هذه المهمة:

- **S-01:** `host_owned_setting_keys`
- **S-02:** `backup_path_guard`
- **S-03:** `server_price_discount_guard` و`server_return_exchange_guard`
- **S-04:** `secure_token_store`
- **R1:** `failed_autopost_retry`
- **R2:** جزئياً، عكس التسوية عند الإلغاء
- **R3:** `checkout_attempt_id`
- **R4:** `server_invoice_number`
- **R5:** UPSERT في `delta_pull`
- **R9:** ترقيم MAX
- **أعلام CLI الإدارية:** `admin_flags` و`recovery_confirm.txt`
- **حوار رمز الاسترداد**
- **زر تبديل الثيم:** `theme_mode_provider` و`theme_toggle_tile`

سياسة `zero_cost_policy` الافتراضية صارت `warn` (`kDefaultZeroCostPolicy = 'warn'` في `lib/data/database/sale_cost_resolver.dart:11`). هذا يغيّر ما ورد في البندين 10 و11 من الجدول القديم، الذي كان يذكر `block`. لم أفحص الاختبارات التي قد تثبّت القيمة القديمة.

### (3) المتبقي

- **قيد التنفيذ:** تعديل فاتورة الشراء، وإعادة احتساب التسوية، وسباق المرتجع المتزامن.
- **غير منفذ:** لا نسخ احتياطي لقاعدة PostgreSQL.
- **غير منفذ:** `--reset-setup-wizard` ما زال بلا شرط، ويُقرأ مباشرة في `lib/main.dart:725`.
- **مؤجل:** قيد UNIQUE لرقم الفاتورة.
- **البند 14:** مواضع بلا `context`، ومعاينة بصرية للوضعين الفاتح والداكن.
- **لم يُشغَّل فعلياً:** التطبيق، والطابعة، والدرج، وPostgreSQL.
- **اختباران يفشلان بحسب ما أُبلغ:** `test/structural/file_size_ratchet_test.dart` و`test/structural/i18n_coverage_test.dart`، بسبب ملف الجرد الخاص بالمالك `lib/presentation/cycle_count_picpos/screens/cycle_count_picpos_screen.dart` (30773 بايت، وهو الحجم المقيس الآن) ومفتاح «لا توجد أصناف موجبة المخزون متاحة للجرد». لم أشغّلهما ولم أتحقق من السبب بالتشغيل.

## نتائج التشغيل الفعلي (2026-10-31)

> **المصدر:** ما أبلغه المالك عن جلسة التشغيل في 2026-10-31. لم أُعِد في هذه المهمة أي بناء أو اختبار أو تشغيل للتطبيق. ما فحصته بنفسي قراءة فقط: وجود `build_picpos.bat` وقسم المحرك فيه، ووجود المجلد `D:\qa\verify2`، ووجود ملف الاختبار المذكور أدناه، وأثر الإصلاحات في الكود.
> **النطاق:** يُكمِّل هذا القسم ما كُتب عن التشغيل في 2026-10-30، ومنه عبارات «لم يُشغَّل» و«لا PostgreSQL حقيقية»، فهي وصف لتلك المهمة وحدها ولم تُعدَّل. عند التعارض فيما تحقق حياً تُعتمد النتائج هنا. ويُحدِّث هذا القسم جزئياً حالة البنود 1 و6 و14 دون تعديل الجدول.

### البناء والبيئة

- **البناء:** `flutter build windows --release` مع استبدال `sqlite3.dll` بنسخة SQLCipher كما في القسم 5 من `build_picpos.bat` (السطور 96–135). بدون هذا الاستبدال تظهر شاشة «النظام يحتاج لإعادة الإعداد» برمز `DB_READ_ERROR`، لأن `sqlite3.dll` العادية تُظلِّل نسخة SQLCipher، كما تشرح تعليقات الملف نفسه.
- **التشغيل:** على PostgreSQL 18 محلية، بمجلد بيانات معزول `PICPOS_DATA_DIR=D:\qa\verify2`. سُجِّل الدخول وصُوِّرت شاشات الوضع الداكن. لم يُذكر في ما أُبلغ مكان حفظ الصور.

### ما تحقق حياً (بحسب ما أُبلغ)

- **(أ)** أزرار أسفل السلة مقروءة في الوضع الداكن.
- **(ب)** زر تبديل الثيم يعمل من أول ضغطة.
- **(ج)** البند 1: ظهر حوار «لا يمكن مغادرة شاشة البيع» بالخيارين «تعليق الفاتورة ثم الانتقال» و«إلغاء والبقاء»، ويعمل الخياران فعلاً. التعليق يزيد عداد «فواتير معلقة».
- **(د)** البند 6: خصم بالقيمة 0.50 ⇒ الإجمالي 6.49. الخصم 1.99 (28٪) تجاوز سقف الكاشير 15٪ (`pos_manual_discount_cap`)، فطُلب تصريح مسؤول. السقف إعداد قابل للتعديل، ويشمل المدير. هذا يجيب جزئياً عن سؤال السقف في جدول البند 6، ولم يُذكر اختبار ثبات المبلغ عند تغيّر الأصناف (سؤال 7 في الملحق).
- **(هـ)** بيع نقدي كامل في PostgreSQL: فاتورة `SINV-1` مكتملة، وقيد متوازن 12.58/12.58، وحركة مخزون −1.

### عيوب وُجدت وأُصلحت (بحسب ما أُبلغ)

- `lib/core/widgets/app_empty_state.dart`: تباين 1.12 بسبب ألوان فاتحة ثابتة. القراءة الحالية للملف تُظهر لون الأيقونة عبر `context.coreSoftIcon`.
- `lib/presentation/dashboard_picpos/widgets/picpos_donut.dart`: حلقة «لا بيانات» كانت `Colors.grey.shade300`. القراءة الحالية لا تحتوي على `Colors.grey.shade300`، لكن يبقى `Colors.grey.shade600` في السطر 11 لوضع الفاتح، ولم يُقَس تباينه.
- `checkout_controller.processPayment` في `lib/presentation/pos/providers/checkout_controller.dart`: خلل قديم كان يبتلع `ShiftRequiredException` فيعرض «AppException(SHIFT_REQUIRED_FOR_CASH_REFUND)» نصاً خاماً، ويمنع المدير (بلا وردية) من أي بيع نقدي. أُضيف `on ShiftRequiredException` مع `rethrow` (السطور 136–140) واختبار `test/integration/checkout_shift_required_prompt_test.dart`، فصار يظهر حوار «افتتاح وردية جديدة».
- **التحقق بعد الإصلاح:** لم يُسجَّل في ما أُبلغ إعادة قياس التباين أو معاينة حلقة «لا بيانات»، ولا تشغيل الاختبار الجديد بعد الإصلاح.

### ما لم يُتحقق

- فتح الدرج الفعلي: لا طابعة ولا درج في البيئة، ولا سطر `drawer` في السجل.
- طباعة الفاتورة.
- مرتجع حقيقي.
- ملصقات الباركود.
- معاينة شاشات التقارير والموارد البشرية والتصنيع والحسابات.

### ملاحظة مفتوحة

- حقل «الرصيد الافتتاحي» في حوار الوردية يعرض JOD، بينما `system_currency=EGP`. لم يُحسم بعد.

---

> **النوع:** توثيق فقط. أُنشئ هذا الملف، ولم يُعدَّل أي ملف آخر في الشجرة.
> **المصادر:** التقارير الثلاثة في `docs/plans/` (`2026-10-30-study-pos-quicksale.md`، `2026-10-30-study-setup-dev-settings.md`، `2026-10-30-study-ui-and-health.md`)، وحالة الشجرة من `git status` و`git diff --stat` للقراءة فقط على الفرع `feat/tables-reservations-permissions` (عند البدء: 75 ملفاً معدَّلاً متتبَّعاً و56 عنصراً غير متتبَّع؛ وعند الفحص الأخير: 80 و58، والفرق من جهات أخرى أثناء المهمة، ولم ألمس أيّاً منها).
> **التحقق:** قراءة ملفات، وفحص وجود الملفات والاختبارات، وعدّ بنمط نصي. **لم تُشغَّل** اختبارات ولا `flutter analyze` ولا بناء ولا التطبيق.
> **الحالات:** حالات البنود في القسم 2 هي التي أعطاها المالك. الأدلة تُظهر وجود الملفات والاختبارات وبعض المواضع، ولا تُظهر نتائج الاختبارات.

---

## 1) الملخص التنفيذي

1. صُنِّف 12 بنداً من 15 بالحالة «تم» (منها البند 12 كنسخة أولى بحدود)، والبند 8 «معلّق»، والبند 14 «جولة أولى جارية»، والبند 15 هذا التقرير.
2. العائق الأكبر في البند 8 قرار وقراءة بيانات، لا كود: تحديد مسار المعالج (مستقل/مقر/فرع)، ثم قراءة `business_profile` من القاعدة الفعلية.
3. الحزمة غير المُدمجة كبيرة: 80 ملفاً معدَّلاً و58 عنصراً غير متتبَّع عند الفحص الأخير (75 و56 عند البدء)، وتخلط عمل الدراسات بتعديلات المستخدم (مثل `cycle_count_*`). يلزم فرزها قبل اعتبار أي حالة نهائية.
4. لا دليل تشغيلي في هذه المهمة: لم يُشغَّل أي اختبار ولا التطبيق ولا طابعة ولا PostgreSQL. ما تحقق منه وجود الملفات والاختبارات وقراءة مواضع محددة فقط.
5. مخاطر الاستقرار الأعلى ما زالت كما وردت: `as num` في طبقة DB (433 موضعاً حالياً)، و`catch (_) {}` (225)، و`INSERT OR REPLACE` (20) غير مترجمة لـPG.
6. خطأ 42601 لم يُحسم: أُضيف تسجيل تشخيصي، لكن جملة الفشل لم تُلتقط بعد لأن `Documents\server_errors.log` غير موجود لهذا الحساب على هذا الجهاز.
7. أُصلح جزئياً ما ورد في تقرير الصحة: `avg_days` عبر الدالة `asNumOrNull` في Dart (بلا `CAST` في SQL)، مع اختبار `test/unit/party_profile_as_num_test.dart`.
8. اختبارا `file_size_ratchet` و`i18n_coverage` يفشلان بحسب ما أُبلغ، بسبب ملف الجرد الذي يملكه المستخدم (30773 بايت) ومفتاح نصّي لم يُعثر عليه في `assets/i18n/en.json`. لم أشغّلهما.
9. ظهر خلل منخفض جديد: تعليقات عربية مشوّهة (ترميز مزدوج) في `lib/services/printing/label_preset_store.dart`، وهو ملف غير متتبَّع.
10. الخطوة التالية الأصغر: جواب المالك على Q1 وQ2 وQ17 في الملحق، ثم جمع `settings.business_profile` للبند 8، وإعادة تشغيل الخادم لالتقاط جملة 42601.

---

## 2) بنود المستخدم 1–15

الجدول يعرض الحالة المعتمدة والأدلة. «الاختبارات» تعني وجود الملف فقط، ولم يُشغَّل أيٌّ منها. الملفات «معدَّل» متتبَّعة وتغيّرت، و«جديد» غير متتبَّعة.

> **إشارة إلى التحديث:** الجدول أدناه هو حالة البنود عند كتابة التقرير، ولم يُحذف منه شيء. للحالة بعد جولات التنفيذ (البنود 8 و14، والإصلاحات، وسياسة `zero_cost_policy`، والمتبقي) انظر القسم «تحديث الحالة 2026-10-30 (بعد جولات التنفيذ)» في أول هذا الملف.

| البند | الحالة | الدليل: ملفات | الاختبارات (وجودها فقط) | ما لم يُتحقق منه |
|---|---|---|---|---|
| 1 — منع التنقل/الخروج وتعليق الفاتورة وتعليق تلقائي عند الخمول | تم | `lib/presentation/pos/logic/hold_cart_before_leaving.dart` (جديد)، `lib/presentation/shell/app_shell_cart_gate.dart` (جديد)، `lib/presentation/widgets/inactivity_detector.dart` (معدَّل)، `lib/domain/models/app_close_cart_gate.dart` (معدَّل)، `lib/app_main_screen_navigation.dart` (معدَّل)، `lib/presentation/shell/app_shell.dart` (معدَّل) | `test/unit/hold_cart_before_leaving_test.dart`، `test/widget/inactivity_detector_cart_hold_test.dart`، `test/widget/cart_not_empty_blocked_dialog_test.dart`، `test/unit/app_close_cart_gate_test.dart` (معدَّل) | السلوك وقت التشغيل. لم تُعدَّل `test/unit/screen_tabs_test.dart` ولا `test/widget/screen_tabs_bar_test.dart`، فتغطية حالة «الشريط مخفي + تنقل» غير مُتحقَّق منها. |
| 2 — الدرج عند الحفظ النقدي والمختلط | تم | `lib/presentation/pos_picpos/screens/picpos_pos_checkout.dart` (معدَّل؛ قرار `openDrawer` مستقل عن الطباعة في السطور 393–404 مع تعليق «قرار 2026-10-30»)، `lib/presentation/pos_picpos/screens/picpos_pos_decisions.dart` (`shouldKickDrawer` في السطر 175) | `test/widget/picpos_pos_keys_test.dart` (معدَّل)، `test/unit/quick_sale_policy_effect_test.dart` (معدَّل) | الركلة المزدوجة عبر `ThermalReceiptGenerator` لم تُتحقَّق. الطابعة والدرج الحقيقيان لم يُختبرا. قيمة `method` في الدفع المختلط لم تُتتبَّع. |
| 3 — إخفاء زرّي «مرتجع» و«استبدال» | تم | `lib/presentation/pos_picpos/widgets/picpos_payment_panel.dart` (معدَّل، نحو 166 سطراً)، `lib/presentation/pos_picpos/widgets/picpos_payment_panel_buttons.dart` (جديد) | `test/widget/pos_picpos/picpos_payment_panel_layout_test.dart` (معدَّل، +70) | هل تحترم الاختصارات هذا الإعداد (سؤال 9 في دراسة نقطة البيع)؛ العرض على الشاشة الفعلية. |
| 4 — مرتجع بلا فاتورة داخل البيع السريع (سقف 500 افتراضي، سعر بصلاحية) | تم | `lib/domain/models/no_invoice_return_policy.dart` (جديد؛ `kNoInvoiceReturnCapDefault = 500` في السطر 23)، `lib/domain/usecases/sales/add_return_line_usecase.dart` (جديد)، `lib/presentation/pos_picpos/screens/picpos_pos_no_invoice_return.dart` (جديد)، `lib/presentation/settings_picpos/widgets/no_invoice_return_cap_card.dart` (جديد)، `lib/core/permissions/permission_codes.dart` (معدَّل، +2)، `lib/domain/usecases/sales/complete_sale_usecase.dart` (معدَّل) | `test/unit/no_invoice_return_unit_test.dart`، `test/integration/no_invoice_return_persist_test.dart`، `test/widget/pos_picpos/picpos_no_invoice_return_lines_test.dart`، `test/unit/cart_return_lines_controller_test.dart` | منع خلط البيع والمرتجع في سلة واحدة لم يُتحقَّق. الصلاحية المحددة لتعديل السعر لم تُفحص. أثر القيد والمخزون والخزنة لم يُفحص داخل الاختبار. |
| 5 — زر إلغاء وضع المرتجع | تم | `lib/presentation/pos_picpos/widgets/picpos_return_mode_banner.dart` (معدَّل؛ `onCancel` وزر الإلغاء في السطور 22–56)، `lib/presentation/pos_picpos/screens/picpos_pos_clear_cart.dart` (جديد) | `test/widget/picpos_return_mode_banner_test.dart` (معدَّل، +19)، `test/widget/picpos_return_mode_test.dart` (غير معدَّل) | مسح `_returnInvoice` و`_returnProductCache` عند الإلغاء. سيناريو «إلغاء ثم إعادة الدخول» غير مرصود في `picpos_return_mode_test.dart` لأنه لم يُعدَّل. الحالة بعد فشل الحفظ. |
| 6 — خصم على الفاتورة بمبلغ ثابت | تم | `lib/presentation/pos_picpos/widgets/picpos_invoice_discount_dialog.dart` (جديد)، `lib/presentation/pos/providers/cart_invoice_discount.dart` (جديد)، `lib/domain/usecases/sales/calculate_invoice_totals_usecase.dart` (معدَّل، 48 سطراً متغيراً)، `lib/presentation/pos/providers/cart_controller.dart` (معدَّل) | `test/unit/invoice_discount_fixed_amount_test.dart`، `test/integration/invoice_discount_fixed_amount_persist_test.dart`، `test/widget/quick_sale_invoice_discount_value_test.dart` | التقريب (مثل 9.99 مقابل 10.00)، والقاعدة الصفرية، والسقف مع `discountLimitIsPercent`، وثبات المبلغ عند تغيّر الأصناف (سؤال مفتوح). |
| 7 — زر مرتجع في ديالوج الفواتير السابقة | تم | `lib/presentation/pos/widgets/pos_previous_invoices_dialog.dart` (معدَّل، 40 سطراً متغيراً)، `lib/presentation/pos_picpos/screens/picpos_pos_invoice_actions.dart` (معدَّل)، `lib/presentation/pos_picpos/screens/picpos_pos_return.dart` (معدَّل) | `test/widget/pos_previous_invoices_return_button_test.dart` (جديد) | أهلية الفاتورة (ليست مرتجعاً ولا مرتجعة كلياً) قبل فتح المحرر. غياب الزر عن الشاشة القديمة. |
| 8 — «شامل» يفتح على «لايت» | معلّق | لا تعديل ضمن `git status` في `lib/presentation/screens/first_run/` ولا `lib/services/setup/`. معدَّل: `lib/core/config/business_profile_provider.dart` (نحو 48 سطراً متغيراً، غالبها حذف، وهو ملك المهمة T9 في الدراسة) | `test/widget/first_run/first_run_standalone_flow_test.dart:44` يثبت `lite` للافتراضي فقط | السبب الجذري غير محدد. لم تُقرأ قيمة `settings.business_profile` بعد الإنهاء أو بعد إعادة التشغيل. مسار المستخدم (مستقل/مقر/فرع) غير معروف. الفرضية من المالك: `business_profile` يُكتب في قاعدة الخادم فقط. |
| 9 — كلمة مرور المطوّر لا تُطلب في الجلسة الجديدة | تم | `lib/core/config/developer_session.dart` (جديد؛ يستمع لـ`authProvider` ويمسح عند تغيّر `userId`، السطور 42–57)، `lib/presentation/screens/developer_tools_screen.dart` (معدَّل، +2) | `test/unit/developer_session_logout_test.dart` (جديد) | بقاء الجلسة بعد إعادة تشغيل التطبيق لم يُعَد إنتاجه، ولم يُعثر على مسار تخزين قرصي يفسره (من دراسة الإعداد). مسار `lib/presentation/widgets/fiscal_year_gate_dialog.dart` لم يُفحص. |
| 10 — حذف مجموعات التصنيفات في أدوات المطوّر | تم | `lib/data/database/daos/category_delete_dao.dart` (جديد)، `lib/presentation/screens/developer_categories/developer_categories_section.dart` و`category_delete_reasons.dart` (جديدان)، مُدرَج في `DeveloperToolsPanels` (`lib/presentation/screens/developer_tools_screen.dart:327` و`:348`)، `lib/data/database/daos/product_crud_dao.dart` (معدَّل، 63 سطراً محذوفاً) | `test/unit/category_safe_delete_test.dart` (جديد)، `test/widget/developer_category_delete_dialog_test.dart` (جديد)، `test/unit/category_soft_delete_bulk_move_test.dart` (معدَّل) | المزامنة إلى الخادم (`deletedAt` في الـdelta). الأبناء و`CategoryBranches` وروابط المطبخ. حماية `isSystemDefault` و`isLocked` داخل الـDAO. |
| 11 — البيع بالسالب وتكلفة الصنف | تم | `lib/data/database/sale_cost_resolver.dart` (جديد؛ `kDefaultZeroCostPolicy = 'block'` في السطر 11)، `lib/presentation/pos_picpos/widgets/picpos_cost_required_dialog.dart` (جديد)، `lib/data/database/daos/sales_mutations_dao.dart` (معدَّل)، `lib/data/database/daos/purchase_dao.dart` (معدَّل؛ تبديل الحسابات المدينة والدائنة في كتلة تسوية المخزون السالب) | `test/unit/negative_sale_cost_resolution_test.dart` (جديد)، `test/integration/picpos_cost_required_retry_test.dart` (جديد)، `test/widget/picpos_cost_required_dialog_test.dart` (جديد) | اتجاه القيد لم يُختبر بقيد فعلي؛ التبديل مرصود في الفرق فقط. تقارير الربح بعد وصول الشراء. أسئلة المالك Q3 وQ4. |
| 12 — ملصقات الباركود: مقاسات وعدد نسخ | تم نسخة أولى (بحدود: أصناف ممرَّرة فقط، رول فقط للمخصص) | `lib/services/printing/barcode_label_spec.dart`، `lib/services/printing/barcode_label_printer.dart`، `lib/services/printing/label_default_copies.dart`، `lib/services/printing/label_preset_store.dart` (كلها جديدة؛ `label_preset_store.dart` يحفظ المقاسات في SharedPreferences)، `lib/presentation/screens/products/widgets/barcode_label_batch_dialog.dart` (جديد، يُستدعى من `barcode_print_dialog.dart`)، `lib/services/printing/report_pdf_generator.dart` (معدَّل) | `test/unit/barcode_label_layout_test.dart` (جديد)، `test/widget/barcode_label_batch_dialog_test.dart` (جديد) | الطباعة على طابعة حرارية فعلية. مطابقة المقاس للطابعة. تعليقات `label_preset_store.dart` مشوّهة (القسم 3). ما خارج الحدود المعلنة لم يُتحقَّق منه. |
| 13 — مكتبة النماذج ومصمم الفواتير (بوابة الربط) | تم | `lib/services/templated_invoice_service/template_resolution.dart` (معدَّل، 64 سطراً متغيراً)، `lib/services/templated_invoice_service.dart` (معدَّل، +18)، `lib/services/printing_service.dart` (معدَّل)، `lib/data/providers/template_library_providers.dart` (معدَّل، +28)، `lib/presentation/template_library_picpos/widgets/template_gallery_card.dart` (معدَّل)، `lib/domain/models/picpos_template_card.dart` (معدَّل) | `test/unit/template_binding_gate_matches_print_test.dart` (جديد) | لم يُعدَّل `lib/presentation/screens/invoice_designer/invoice_designer_templates.dart` (زر «تعيين كافتراضي» في السطر 322 حسب الدراسة). ملف البلاطة `lib/presentation/settings_picpos/screens/settings_picpos_tiles.dart` (السطر 187 حسب الدراسة) صار معدَّلاً أثناء المهمة من جهة أخرى، ولم أفحص التعديل. أي أن مفهومي الافتراضي ما زالا قائمين. |
| 14 — الإعدادات والوضع الداكن | جولة أولى جارية | `lib/presentation/settings_picpos/screens/quick_sale_policy_screen_picpos.dart` (معدَّل، +6)، `lib/presentation/settings_picpos/widgets/no_invoice_return_cap_card.dart` (جديد)، و`lib/presentation/settings_picpos/screens/cfd_settings_card_picpos.dart`، و`lib/presentation/settings_picpos/screens/network_mode_settings_picpos.dart`، و`lib/presentation/settings_picpos/screens/payment_methods_settings_picpos.dart`، و`lib/presentation/settings_picpos/screens/settings_picpos_tiles.dart`، و`lib/presentation/settings_picpos/widgets/database_encryption_dialogs.dart` (الخمسة معدَّلة أثناء المهمة من جهة أخرى، ولم أفحص محتواها) | `test/widget/settings_picpos_theme_contrast_test.dart` (جديد)، `test/widget/dark_mode/dark_mode_smoke_test.dart`، `test/structural/dark_tokens_match_picpos_theme_test.dart` (موجودان، غير معدَّلين) | لا تعديل في `lib/core/theme/` ضمن `git status`. محتوى ملفات الإعدادات المعدَّلة أثناء المهمة لم يُفحص، ولم تُشغَّل الاختبارات الجديدة. لا مراجعة بصرية للوضعين. |
| 15 — هذا التقرير | هذا التقرير | `docs/plans/2026-10-30-insights-and-fix-plan.md` (جديد) | لا اختبارات مطلوبة | — |

> **ملاحظة:** الملفات الثلاثة للدراسات وبعض مجلدات المستخدم ضمن العناصر غير المتتبَّعة. لم أعدّل شيئاً منها.

---

## 3) سجل المخاطر والاستقرار (مرتّب بالخطورة)

| # | الخطورة | الخطر | المقياس الحالي | ما أُصلح | ما بقي |
|---|---|---|---|---|---|
| 1 | حرجة | أرقام PostgreSQL من نوع `numeric` تصل كنصوص، فتنهار التقارير على PG فقط | ` as num` = 433 في `lib/data/database` (تقرير الصحة: ~411 بنمط `data[…] as num`)، و872 في `lib` كلها | `avg_days` في `lib/data/database/daos/party_profile_dao.dart` عبر `asNumOrNull` (السطر 11، والاستعمال في السطر 275)، مع `test/unit/party_profile_as_num_test.dart` | بقية الـDAOs، وأعلاها `sales_analytics_dao.dart` (52) و`accounting_reports_dao.dart` (39). `lib/data/database/supabase_database.dart` (65) ومساره على PG غير مُتحقَّق منه. لا يوجد اختبار هيكلي جديد يمنع التكرار. |
| 2 | حرجة | جملة SQLite تمرّ إلى PG دون ترجمة: `INSERT OR REPLACE` | 20 موضعاً: 10 في `lib/services/delta_pull_service.dart`، و2 في `lib/main.dart`، والباقي في 8 ملفات | لا شيء. `lib/data/database/pg_compat_sql.dart` غير معدَّل، ويترجم `OR IGNORE` فقط (الأسطر 92–182) | الترجمة أو التحويل إلى upsert صريح لكل موضع (المهمة P1-3). |
| 3 | عالية | استثناءات مبتلعة في مسارات أمنية وترخيص وقفل | `catch (_) {}` = 225 في `lib`. الأعلى في الخدمات: `scale_service_io.dart` (16). الحرجة: `login_lockout_store.dart` (1)، `license_service.dart` (3)، `lib/services/auth/credential_stamp_store.dart` (4) | لا شيء. الملفات غير معدَّلة | الاستبدال بتسجيل سبب عبر `DiagnosticLogger` (المهمة P1-2). |
| 4 | عالية | خطأ 42601 غير محدد السبب الجذري | ظهر في `reconcileWithDb` (`lib/services/network_service.dart:331` يستدعي التسجيل التشخيصي) | تسجيل تشخيصي: `lib/services/deployment/reconcile_db_read_log.dart:8`، واستدعاؤه في `network_service.dart:331`، وتعديل `lib/services/deployment/provisioning_applier.dart` (معدَّل، 71 سطراً متغيراً) | الجملة لم تُلتقط. `Documents\server_errors.log` غير موجود لهذا الحساب. `_logFailed` في `lib/data/database/connection_io.dart:174` لم يتغيّر، فالجملة قبل `fixSql` غير مسجَّلة. السبب الجذري غير معروف. |
| 5 | عالية | مؤقتات دورية قد لا تُلغى، فيتداخل تشغيلها | `Timer.periodic` = 23 | لا شيء مرصود | مراجعة `dispose` لكل مؤقت، وخاصة `lib/services/mirror_heartbeat_service.dart:50-58` و`lib/services/network_service.dart:925-928` (حسب التقرير). |
| 6 | عالية | `unawaited` على مسارات المزامنة والتخزين | `unawaited(` = 449 في `lib` (يشمل `DiagnosticLogger.log`) | لا شيء | المواضع الحرجة في تقرير الصحة: `lib/services/interceptor/cwi_core_support.dart:218`، `lib/services/offline_sync_worker/offline_sync_worker_drain.dart:142,475`، `lib/services/cloud_sync/cloud_sync_service.dart:315`، `lib/services/server_proxy.dart:64-83,122`. |
| 7 | متوسطة | `use_build_context_synchronously` | 2: `lib/presentation/purchase_returns_picpos/screens/purchase_returns_picpos_logic.dart:48` و`lib/presentation/sales_returns_picpos/screens/sales_returns_picpos_logic.dart:84` | لا شيء. الملفان غير معدَّلين | `if (!context.mounted) return;`. |
| 8 | متوسطة | ضجيج `PG-PARITY-EXTRA` يخفي الإشارات الحقيقية | حسب تقرير الصحة: `database_pg_parity.dart:387-425` | لا شيء | تجميع أسماء الجداول الخام تلقائياً، أو توسيع القائمة البيضاء. |
| 9 | متوسطة | مفهومان للافتراضي في القوالب (`is_default` و`template_bindings`) | حسب الدراسة: `lib/presentation/screens/invoice_designer/invoice_designer_templates.dart:322` و`lib/presentation/settings_picpos/screens/settings_picpos_tiles.dart:187` | البوابة وُحِّدت (بند 13) | إزالة «تعيين كافتراضي» من المصمم، وإخفاء البلاطة أو تحويلها. |
| 10 | متوسطة | افتراض `zero_cost_policy` متناقض (DAO `warn` مقابل seeder `block`) | حسب الدراسة | وُحِّد عبر `kDefaultZeroCostPolicy = 'block'` في `lib/data/database/sale_cost_resolver.dart:11`، ويُستعمل في `accounting_autopost_cash_sale_dao.dart` و`accounting_autopost_documents_dao.dart` | لم أتحقق من كل مسارات القراءة. `lib/data/database/database_seeder.dart` لم يُفحص. |
| 11 | متوسطة | بقاء فتح المطوّر بعد إعادة التشغيل (غير مفسَّر) | دراسة الإعداد | المسح عند تغيّر المستخدم والمهلة (البند 9) | إعادة إنتاج أولاً (Q10). |
| 12 | منخفضة | تعليقات عربية مشوّهة (ترميز مزدوج) في ملف جديد غير متتبَّع | `lib/services/printing/label_preset_store.dart:1-2، 13، 30، 34، 61`؛ 207 محرفاً من النطاق `U+00D8`/`U+00D9`، وكلها في التعليقات | لا شيء | تصحيح التعليقات قبل الدمج. لم أعدّل الملف لأنه خارج المهمة. |
| 13 | منخفضة | اختبارا البنية يفشلان بحسب التقارير | `test/structural/file_size_ratchet_test.dart` و`test/structural/i18n_coverage_test.dart` (موجودان) | لا شيء | `lib/presentation/cycle_count_picpos/screens/cycle_count_picpos_screen.dart` (30773 بايت، ومعدَّل من المستخدم)، ومفتاح «لا توجد أصناف موجبة المخزون متاحة للجرد» الموجود في `cycle_count_picpos_screen.dart:231` و`lib/presentation/screens/cycle_count_screen.dart:190`، ولم يُعثر على نصه بالبحث الحرفي في `assets/i18n/en.json`. |
| 14 | منخفضة | تحذيرات `flutter analyze` | 21 تنبيهاً info (تقرير الصحة، تشغيل سابق) | لا شيء | استبعاد `build/` و`scripts/` و`tool/` في `analysis_options.yaml`، وتعليق `tool/ci/apk_scan.dart:271`. |

### أنماط متكررة (insights)

- الحزمة الحالية تخلط عمل ثلاث دراسات مع تعديلات المستخدم في الملفات نفسها (`business_profile_provider.dart`، `party_profile_dao.dart`، ملفات `cycle_count_*`). الدمج يحتاج خريطة ملكية للملفات قبل أي تعديل.
- كثير من المخاطر سببه افتراضيات مكررة (القوالب، و`zero_cost_policy`، ومدة الجلسة). الحل المتكرر هو مصدر واحد للقيمة الافتراضية مع اختبار يثبّته، وهذا ما بدأ في `kDefaultZeroCostPolicy`.
- الاختبارات الحالية تعمل على SQLite بحسب تقرير الصحة، فالخطران 1 و2 لا يظهران فيها. أي تحقق من PG يحتاج قاعدة حقيقية.
- مهام الإصلاح تتقاطع عند ملفات قليلة (`server_proxy.dart`، `network_service.dart`، `business_profile_provider.dart`)، فيجب تسلسلها.

---

## 4) ما لم يُختبر وفجوات التحقق

- لم يُشغَّل التطبيق في هذه المهمة، ولا توجد لقطات شاشة للوضعين الفاتح والداكن.
- لم يُشغَّل أي اختبار من الاختبارات المذكورة، ولا `flutter analyze`، ولا أي بناء. ما تحقق منه: وجود الملفات والاختبارات (فحص المسارات)، وقراءة مواضع محددة: قرار الدرج، وزر الإلغاء، والحد 500، والاستماع لحالة المصادقة في `developer_session.dart`، وتبديل الحسابات في `purchase_dao.dart`، و`kDefaultZeroCostPolicy`، و`asNumOrNull`.
- لا طابعة ولا درج نقود حقيقيان. الركلة المزدوجة عبر `ThermalReceiptGenerator` لم تُتحقَّق.
- لا PostgreSQL حقيقية. اختبارات PG (`scripts/run_pg_tests.dart`) لم تُشغَّل، ونجاح الاختبارات على SQLite لا يثبت مسار PG.
- `file_size_ratchet` و`i18n_coverage` يفشلان بحسب ما أُبلغ، بسبب `cycle_count_picpos_screen.dart` (30773 بايت) ومفتاح «لا توجد أصناف موجبة المخزون متاحة للجرد». لم أشغّلهما ولم أتحقق من هذا السبب بالتشغيل.
- جملة 42601 غير ملتقطة بعد، فلا يمكن الجزم بالسبب الجذري.
- الحزمة غير مُدمجة (80 معدَّلاً و58 غير متتبَّع عند الفحص الأخير، و75 و56 عند البدء)، فأي نتيجة اختبار تخص الشجرة الحالية وليست فرعاً نظيفاً.
- لم أقرأ محتوى معظم الاختبارات الجديدة، والحكم على تغطيتها معلَّق.
- مسارات لم تُفحص: `lib/presentation/pos_picpos/widgets/picpos_pos_shortcuts.dart`، و`api_sales_handler` لمعالجة `RET-` في وضع client/mirror، و`ProviderScope` بعد تسجيل الخروج، و`lib/presentation/widgets/fiscal_year_gate_dialog.dart`.

---

## 5) خطة الإصلاح المتبقي (بالأولوية والاعتماديات)

الأحجام تقديرية: **S** أقل من يوم، **M** من يوم إلى يومين، **L** أكثر من يومين. المهام في المستوى نفسه تتوازى إن لم تتقاطع ملفاتها.

| الأولوية | المهمة | الحجم | الملفات | الاعتماد | معيار القبول |
|---|---|---|---|---|---|
| P0-0 | فرز الحزمة الحالية وتحديد ما يُدمج، ثم تشغيل الاختبارات المسمّاة لكل بند | M | لا تعديل ملفات. الاختبارات في القسم 2 | Q17 | كل الاختبارات المسمّاة تنجح على الشجرة المدموجة، ويُسجَّل الأمر ونتيجته. |
| P0-1 | البند 8: جمع الأدلة ثم الإصلاح | S للجمع، M للإصلاح | للجمع: قراءة `settings.business_profile` محلياً وعلى الخادم، دون تعديل. للإصلاح المحتمل: `lib/presentation/screens/first_run/first_run_finish_server.dart`، و`lib/presentation/screens/first_run/first_run_finish_tail.dart`، و`lib/services/setup/server_setup_writer.dart`، و`lib/domain/models/first_run/first_run_draft.dart`، و`lib/core/config/business_profile_provider.dart` (معدَّل؛ يُنسَّق مع P2-7) | Q1 وQ2 | القيمة `unified` لباقة النظام الكامل بعد إقلاع بارد في المسارات الثلاثة (مستقل، مقر، فرع). |
| P0-2 | التقاط جملة 42601 | S (تشغيلي) | لا تعديل في هذه المرحلة. الملفات الموجودة: `lib/services/network_service.dart:331`، و`lib/services/deployment/reconcile_db_read_log.dart`، و`lib/data/database/connection_io.dart` | لا شيء | الجملة الكاملة مع اسم المفتاح في سجل واحد. بعدها تُفتح مهمة إصلاح مستقلة. |
| P1-1 | مساعد أرقام مشترك، ثم تعميم `as num` | M | `lib/data/database/sql_value.dart` (جديد، ينقل `asNumOrNull` من `lib/data/database/daos/party_profile_dao.dart:11`)، و`lib/data/database/daos/sales_analytics_dao.dart`، و`lib/data/database/daos/accounting_reports_dao.dart`، و`lib/data/database/daos/party_reconciliation_dao.dart`، و`lib/data/database/daos/treasury_reports_dao.dart`، و`lib/data/database/daos/manufacturing_v180_dao.dart`، واختبار هيكلي جديد | P0-0 (الدالة في ملف معدَّل من المستخدم، فتُنقل بعد فرز الحزمة) | لا `as num` في الملفات المذكورة. الاختبار الهيكلي يفشل عند إضافة `as num` جديد في `lib/data/database`. |
| P1-2 | استبدال `catch (_) {}` الحرجة | S–M | `lib/services/login_lockout_store.dart`، و`lib/services/license_service.dart`، و`lib/services/auth/credential_stamp_store.dart`، ثم `lib/services/server_proxy.dart` (4 مواضع) | لا شيء | لا `catch (_) {}` صامت في الملفات المذكورة. كل حالة تسجّل سبباً عبر `DiagnosticLogger`، ويوجد اختبار يؤكد ذلك. |
| P1-3 | ترجمة `INSERT OR REPLACE` | M | `lib/data/database/pg_compat_sql.dart`، ومواضع الـ20 (أعلاها `lib/services/delta_pull_service.dart`)، واختبار لينت جديد | P0-2 مفيد لكنه ليس شرطاً | لا `INSERT OR REPLACE` في `lib/` دون تحويل إلى upsert صريح، ويفشل الاختبار عند إضافة جديد. لا تُحوَّل بتعبير نمطي عام لأن هدف `ON CONFLICT` يختلف لكل جدول. |
| P1-4 | التحقق السلوكي من البنود 4 و5 و7 (دون تطوير) | S | الاختبارات المسماة في القسم 2 | P0-0 | لكل حالة في الدراسات (السلة المختلطة، إلغاء الوضع وإعادة الدخول، أهلية الفاتورة) اختبار أو قرار مكتوب. |
| P2-1 | تحذيرات الأداء والمؤقتات | M | `lib/services/mirror_heartbeat_service.dart`، و`lib/services/network_service.dart` (السطور ~900–930 فقط، بعد P0-2)، و`lib/services/cloud_sync/cloud_sync_service.dart`، و`lib/services/server_proxy.dart` (بعد P1-2) | P0-2، P1-2 | لا تداخل بين `runOnce` و`syncNow`، وكل مؤقت يُلغى في `dispose`. |
| P2-2 | ضجيج التحليل وتحذيرات PG-PARITY | S | `lib/data/database/database_pg_parity.dart`، و`lib/presentation/purchase_returns_picpos/screens/purchase_returns_picpos_logic.dart`، و`lib/presentation/sales_returns_picpos/screens/sales_returns_picpos_logic.dart` (حسب التقرير)، و`analysis_options.yaml` | لا شيء | سجل إقلاع بلا `PG-PARITY-EXTRA` كاذبة، و`flutter analyze` بلا `use_build_context_synchronously` في الملفين. |
| P2-3 | ثيم مركزي: رموز الألوان والخطوط | L | `lib/core/theme/app_colors.dart`، و`lib/core/theme/picpos_theme*.dart`، و`lib/core/theme/app_tokens.dart` (جديد)، واختبار هيكلي جديد | P1-1 لا؛ يسبق البند 14 | اختبارات الثيم الحالية تنجح. الاختبار الهيكلي يمنع `Colors.black*` و`AppColors.text*` الصلبة خارج قائمة استثناءات. |
| P2-4 | إكمال البند 13: توحيد واجهة الافتراضي | M | `lib/presentation/screens/invoice_designer/invoice_designer_templates.dart` (إزالة «تعيين كافتراضي»)، و`lib/presentation/settings_picpos/screens/settings_picpos_tiles.dart` (البلاطة، معدَّل أثناء المهمة من جهة أخرى؛ يُنسَّق قبل أي تعديل) | Q13 | لا يبقى زر في المصمم القديم يكتب `is_default`. |
| P2-5 | بقايا البند 12 | M–L | `lib/services/printing/barcode_label_printer.dart`، و`label_preset_store.dart` (التعليقات)، ومسار A4 | Q12 | تجربة على طابعة حرارية حقيقية، ومقاس مطابق للطابعة. |
| P2-6 | بقايا البند 11: backfill و`last_cost` | M–L، وقد يتطلب ترحيل مخطط | `lib/data/database/daos/sales_mutations_dao.dart`، و`lib/data/database/daos/purchase_dao.dart`، و`lib/services/journal_entry_factory.dart`، و`lib/data/database/daos/sales_analytics_dao.dart` | Q3 وQ4، ومحظور حتى الجواب | تقرير الربح قبل وبعد الـbackfill، وقيد التسوية في الاتجاهين. |
| P2-7 | البند 9: إعادة إنتاج مسار إعادة التشغيل | S | `lib/core/config/developer_session.dart` | Q10 | تحديد هل الخلل في المسح أم في إعادة بناء الـScope. |
| P3 | سلوك البندين 1 و3 (تسجيل التعليق، الاختصارات) | S–M | `lib/presentation/shell/app_shell_cart_gate.dart`، و`lib/presentation/pos_picpos/widgets/picpos_pos_shortcuts.dart` | Q14، Q15 | قرار مكتوب ثم اختبار. |
| P3 | البند 14 (الجولة الثانية): ترحيل شاشات الإعدادات إلى الثيم المركزي | L | `lib/presentation/settings_picpos/**` | P2-3 | مراجعة بصرية في الوضعين مع لقطات. |

**الاعتماديات بين الملفات المشتركة:**
- `lib/core/config/business_profile_provider.dart` يعدّله P0-1 (البند 8) وP2-7 (البند 9). يُنفَّذان بالتتابع.
- `lib/services/network_service.dart`: يضيف P0-2 التسجيل، ويعمل P2-1 على الأسطر ~900–930. يُنفَّذان بالتتابع.
- `lib/services/server_proxy.dart`: P1-2 ثم P2-1.
- `lib/data/database/daos/party_profile_dao.dart`: معدَّل من المستخدم. تُنقل الدالة في P1-1 بعد فرز الحزمة.
- `cycle_count_picpos_screen.dart` (30773 بايت) خارج الخطة. القرار للمستخدم بين التقسيم أو رفع حد `file_size_ratchet` (Q16).

**التحقق بعد كل مهمة:** `flutter analyze` على الملفات المعدَّلة، ثم `flutter test` للاختبارات المسمّاة، ثم `test/structural/` (خاصة `picpos_permission_parity_test.dart` و`quick_sale_policy_read_style_guard_test.dart`)، وأيضاً `test/unit/presentation_db_import_guard_test.dart`.

---

## 6) الملحق: أسئلة مفتوحة للمالك

1. **(البند 8)** أي مسار إعداد استُعمل: مستقل أم مقر أم فرع؟ وما نص الخيار الذي اختاره بالضبط؟ وهل يتكرر بعد إعادة التشغيل؟
2. **(البند 8)** في مسار المقر والفرع، هل تُكتب `business_profile` في القاعدة المحلية أيضاً، أم تبقى في الخادم فقط؟ (الفرضية الحالية: الخادم فقط.)
3. **(البند 11)** هل نضيف نافذة سؤال عند البيع لصنف بلا تكلفة، أم لا نسأل أبداً؟ وعند صنف لم يُشترَ قط: سؤال الكاشير، أم سعر البيع، أم تكلفة صفر مع تحذير؟
4. **(البند 11)** هل تقبل تعديل `cost_price` في فواتير البيع القديمة عند وصول الشراء (يغيّر تقارير الربح التاريخية)، أم يُكتفى بقيد التسوية؟ وهل نضيف «آخر تكلفة» كحقل مستقل مع ترحيل مخطط؟
5. **(البند 4)** هل تُسمح السلة المختلطة (بيع ومرتجع بلا فاتورة) في المرحلة الأولى؟ وما طرق الاسترداد المسموحة، وهل يوجد سقف قيمة إضافي؟
6. **(البند 4)** «سعر بصلاحية»: أي صلاحية بالضبط، ومن يمنحها؟ وهل المطلوب موافقة مدير عند تجاوز سعر البيع الحالي؟
7. **(البند 6)** إذا تغيّرت الأصناف بعد خصم بالقيمة، هل يثبت المبلغ أم تثبت النسبة؟
8. **(البند 2)** هل يُثبَّت أن الحفظ النقدي يفتح الدرج كقرار نهائي؟ وهل تريد صفاً إعدادياً مستقلاً مثل `drawer_on_save` بدل ربطه بصف `drawer`؟
9. **(البند 2)** هل يُركل الدرج مرتين عبر `ThermalReceiptGenerator`؟ يُحسم بتجربة على جهاز أو بتتبع `printInvoice`.
10. **(البند 9)** هل بقاء الفتح بعد إغلاق التطبيق وإعادة تشغيله حدث فعلاً، أم بعد تسجيل خروج ودخول فقط؟ وهل تريد مهلة مطلقة إضافةً إلى المهلة المنزلقة؟
11. **(البند 10)** عند حذف تصنيف له أبناء: حذف الشجرة أم رفع الأبناء؟ وهل يُسمح بحذف تصنيف يحوي منتجات بنقلها، أم يُرفض الحذف صلباً؟
12. **(البند 12)** هل يلزم دعم طابعات حرارية مباشرة (ZPL/TSPL)، أم يكفي PDF؟ وما المقاسات الشائعة لديكم؟
13. **(البند 13)** هل نُخفي «مصمم الفواتير» نهائياً، أم نُبقيه وضعاً متقدماً؟
14. **(البند 1)** هل يُسجَّل التعليق التلقائي للسلة (عند الخمول أو انتهاء الجلسة) في سجل النشاط؟
15. **(البند 3)** هل تحترم الاختصارات، إن وُجدت، إعداد إخفاء الزرين؟
16. **(ملف الجرد)** هل يُقسَّم `cycle_count_picpos_screen.dart` (30773 بايت، ملك المستخدم)، أم يُرفع حد `file_size_ratchet`؟
17. **(الحزمة)** أي أجزاء الحزمة غير المُدمجة (80 معدَّلاً و58 غير متتبَّع عند الفحص الأخير) تُدمج أولاً، وأيها تُترك لفرعها؟
