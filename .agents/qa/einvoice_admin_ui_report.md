# تقرير: واجهة تفعيل الفوترة الإلكترونية لمدير النظام + إخفاء واجهات الفوترة عند إطفاء المفتاح

المنفِّذ: Avalon · القاعدة `ba3717c1` · لا commit/push · لا Drift/جدول/عمود/`*.g.dart`/`schemaVersion`/ترحيل/`build_runner` · لا رمز صلاحية جديد.

## 1. القرار: ما أُخفي وما بقي ولماذا

| الواجهة | القرار | السبب |
|---|---|---|
| قسم «الفوترة الإلكترونية: التفعيل» (جديد، في الإعدادات) | **يبقى ظاهراً لمدير النظام دائماً** ولو المفتاح مطفأ؛ مخفي عن غيره | وإلا لا يمكن تفعيل الفوترة أبداً. قسم مستقل (`id: einvoice_activation`) لا تحت «المالية» ولا تحت حارس `settingsBackup` ولا يتبع البروفايل |
| شاشة الفوترة التشغيلية `EInvoicingPicposScreen` (قوائم الإرسال والمتابعة) | **تُخفى** حين `!effective`: يلفّها `EInvoiceGateScope` في كتالوج الشاشات فيظهر بيان بسبب الإطفاء بدل الشاشة | قرار المالك: المفتاح يلغي الفوترة وحدها |
| مدخل القائمة الجانبية وبلاطة `tx_einvoice` وخيار «الشاشة الافتراضية» | **تُخفى** عن غير مدير النظام | المزوّد الواحد `activeEInvoicePlatformProvider` يغذّيها كلها (`app_shell`، `report_category_nav`، `reports_picpos_screen`، `default_screen_dropdown`، مزوّدا `auth_providers`) فصار يعيد `null` حين `!effective` — تعديل واحد بدل ستة مواضع |
| مدخل القائمة لمدير النظام نفسه | **يبقى** (تجاوز `bypass` في `screen_visibility.dart:40`)؛ يفتح بيان «غير مفعّلة» لا الشاشة | تغييره يمسّ دالة مشتركة وملفاً على سقف الحجم؛ مسجَّل DEFECT-256 |
| شاشة/حوار إعداد بيانات اتصال المنصة (`_EInvoiceConfigDialog`) | **لم تُنفصل**: حوار داخل الشاشة التشغيلية نفسها | لا يُحتاج قبل التفعيل: `effective` لا يشترط بيانات اتصال (`canTransmit` وحده يشترطها)، فيُفعَّل المفتاح أولاً ثم تُضبط بيانات الاتصال بعد ظهور الشاشة. لم أُضف شيئاً في الملف الكبير |
| بلاطة «إظهار حقول ETA/JOFOTARA» `_EInvoiceVisibilityToggles` في «المالية» | **تُركت كما هي** | `show_*` صارت إظهاراً فقط (قرار الدفعة «أ») |
| حقول بطاقة العميل | **لا شيء يُخفى**: `parties_picpos/**` فيها «الرقم الضريبي» فقط (`PartyTaxIdField`) وهو حقل ضريبة عام اختياري للعميل والمورد، لا حقل فوترة خاص | لا حقول `einvoice_*`/`isDevZone`/نوع هوية في البطاقة اليوم (هذه من دفعة ب) |
| `web_screen_registry.dart` | **لم يُلفّ** (DEFECT-257) | `databaseProvider` على الويب مُعاد توجيهه ولم يثبت لي أن قراءة `einvoice_master` تعمل هناك؛ لفّه قد يحجب شاشة قائمة |

أثر مقصود: أي تثبيت فيه صف ETA/JoFotara مفعَّل والمفتاح مطفأ (الافتراضي) يفقد المدخل والبلاطة لغير المدير حتى يفعّل مدير النظام المفتاح (س-1 في `inbox\leader.md`).

## 2. ما بُني (الملفات وأحجامها بالبايت، LF)

| الملف | قبل | بعد |
|---|---|---|
| `lib/presentation/settings_picpos/widgets/einvoice_activation_block.dart` (جديد) | — | 16,600 |
| `lib/presentation/e_invoicing_picpos/widgets/einvoice_gate_scope.dart` (جديد: الغلاف + نصوص `EInvoiceGate.reason`) | — | 5,358 |
| `lib/services/e_invoicing/einvoice_master_switch.dart` (+`setProfile` +`snapshot`) | 6,948 | 11,185 |
| `lib/data/providers/e_invoicing_providers.dart` (+`eInvoiceGateProvider` +`eInvoiceMasterSwitchProvider`، والإخفاء في `activeEInvoicePlatformProvider`) | 4,588 | 5,880 |
| `lib/presentation/settings_picpos/screens/settings_picpos_screen.dart` (سطر القسم + import) | 27,217 | 27,623 |
| `lib/presentation/settings_picpos/screens/settings_picpos_sections_security.dart` (`_buildEInvoiceActivationSection`) | 13,680 | 15,127 |
| `lib/app_main_screen_catalog.dart` (لفّ الشاشة) | 22,308 | 22,718 |
| `lib/app_main_screen.dart` (import) | 11,994 | 12,069 |
| `lib/presentation/e_invoicing_picpos/screens/e_invoicing_picpos_screen.dart` | 80,653 | 80,653 (لم يُمَسّ؛ السقف 80,671) |
| `assets/i18n/en.json` (41 مفتاحاً يدوياً في آخر الملف) | 1,059,018 | +إضافات فقط (آخر سطر قديم أخذ فاصلة) |
| `.agents/qa/defects_register.md` (CRLF): DEFECT-256 و257 | — | — |

كلها تحت 30KB (لا سقف مرفوع في `file_size_baseline.txt`). لا ملف تحت `lib/presentation/screens/**` ولا من `FROZEN_KEEP.txt`. الواجهة لا تستورد `lib/data/database/**` (تستعمل `lib/data/providers/*` والخدمة).

### الكتابة والقراءة
- **لا مسار كتابة جديد خارج الخدمة**: الدولة ونوع المكلَّف لم يكن لهما دالة آمنة (`setSetting` عارية بلا حراسة ولا تدقيق)، فأُضيفت أضيق دالة `EInvoiceMasterSwitch.setProfile`: مدير النظام وحده (نفس `_isSystemAdmin`)، **والمفتاح مطفأ** (وإلا `master_on`: «أوقف … أولاً»)، رمز دولة غير فارغ (`JO`/`EG`/غيرهما ⇒ `OTHER` محايد)، وتدقيق `einvoice_profile_set`. اختياري إضافي من عندي: منع التغيير والفوترة سارية — قابل للتخفيف بقرارك.
- **`EInvoiceMasterSwitch.snapshot()`**: قراءة واحدة للشاشة (الحكم + `einvoice_approval_ref` + آخر صف `einvoice_master_on/off` من `activity_logs` بترتيب `id`). لا جدول ولا استعلام خارج هذا الصف.
- **كيف عُرف مدير النظام**: الظهور بـ`authProvider.hasSystemAdminBypass` (دور نظام اسمه «مدير النظام»، نفس تجاوز القائمة)؛ والحراسة الفعلية داخل `EInvoiceMasterSwitch._isSystemAdmin` (أعيد فحصها عند كل كتابة)، فاختبرتُ أن غير المدير لو وصل إلى الزر يُرفض بنص الخدمة. المعرّف الفاعل `authProvider.effectiveUser.id`.
- **كيف عُرف وضع client**: `NetworkService.instance.isBranchScopedDevice` (= `isClient || isMirror`، الهوية لا توجيه الكتابة)؛ أخذتُ المرآة معه احتياطاً لأن كتابتها تُوجَّه إلى المضيف أيضاً. الاختبار يستعمل `debugSetModeForTests(NetworkMode.client)`.
- **عند client**: أزرار التفعيل والإيقاف وحفظ الدولة معطّلة، وسطر `einvoice_client_note` يشرح أن التفعيل من المضيف/الخادم وأن مسار الإعدادات في الخادم يحجب المفاتيح عمداً.
- بعد النجاح يُبطَل `eInvoiceGateProvider` و`activeEInvoicePlatformProvider` فتتبدّل القائمة والبلاطة فوراً.

## 3. الاختبارات

fail-first: كُتبت الاختبارات قبل الشيفرة؛ التشغيل الأول لـ`einvoice_master_switch_profile_test` فشل بخطأ ترجمة (`setProfile` غير معرّفة) ثم نجح بعد الإضافة. (اختبارا الواجهة كُتبا قبل المكوّن ولم يُشغَّلا قبله — لا أدّعي فشلاً مرصوداً لهما.)

| الملف | يغطي | النتيجة |
|---|---|---|
| `test/widget/einvoice_admin_section_test.dart` | (أ) ظهور القسم لمدير النظام والمفتاح مطفأ وغيابه لغيره (عبر `SettingsPicposScreen` الحقيقية) · (ب) سبب فارغ/مرجع فارغ يُرفض بلا استدعاء ولا كتابة · (ج) نجاح التفعيل يستدعي `enable` بالقيم ويعرض النتيجة وتاريخ البدء والمرجع وآخر تغيير، والإيقاف، وحفظ الدولة/نوع المكلف · (د) دولة بلا مزوّد ⇒ نص الرفض كما في الخدمة، وغير المدير ⇒ نص الخدمة · (و) client ⇒ معطَّلة + الشرح، والمضيف غير معطَّل | +12 ناجح |
| `test/widget/einvoice_gate_hides_screens_test.dart` | (هـ) مزوّد المنصّة `null` عند المفتاح المطفأ/غيابه ولو وُجد إعداد مفعَّل و`'eta'` عند التفعيل · الغلاف لا يبني الشاشة عند الإطفاء ويبنيها عند التفعيل · الكتالوج يلفّ الشاشة (فحص مصدر) | +8 ناجح |
| `test/unit/einvoice_master_switch_profile_test.dart` | `setProfile` (مدير فقط، مفتاح مطفأ، رمز فارغ، تدقيق، «غير ذلك» محايد) و`snapshot` | +8 ناجح |

### Mutation (نسخ بايت واسترجاع بتطابق SHA-256 في كل مرة؛ السجلات `D:\qa\logs\einv_ui_mutation_*.txt`، السكربت `D:\qa\tmp_einv_ui_mutation.ps1`)
- A) `activeEInvoicePlatformProvider` بلا فحص الحكم (= سلوك HEAD للمزوّد): `einvoice_gate_hides_screens_test` **+6 -2** (اختباران يفشلان). استرجاع: تطابق.
- B) الغلاف يعرض الشاشة دائماً: **+6 -2**. استرجاع: تطابق.
- C) `app_main_screen_catalog.dart` إلى `HEAD` بنسخة بايت: **+7 -1** (فحص التوصيل). استرجاع: تطابق.
- ملاحظة: استرجاع ملف `e_invoicing_providers.dart` كله إلى HEAD يفشل ترجمةً (المزوّدان الجديدان غائبان) فلم يكن مفيداً؛ استعملتُ استرجاع الفقرة المخفية وحدها.

### التحليل
- `dart analyze lib`: 0 أخطاء (3 info قديمة، نفسها). `dart analyze test`: 0 أخطاء؛ ملفاتي الثلاثة بلا ملاحظات (الإجمالي 336 كما قبل).

### الانحدار (الأمر: `powershell -NoProfile -File tool\qa\run_full_gate.ps1 -Target <ملف>`؛ السجلات `D:\qa\logs\einv_ui_regress*`)
ملفات الاختبار التي تذكر `e_invoicing_picpos` أو `tx_einvoice` أو `einvoice` أو `EInvoiceMasterSwitch` (بحث حساس لحالة الأحرف في `test/**`: 42 ملفاً، منها 7 في `test/structural` غُطّيت بتشغيل المجلد كاملاً، فشُغّل 35 ملفاً منفرداً؛ ولم يظهر في البحث ملف من `test/integration_pg/` ولم أشغّل PostgreSQL أصلاً): **الـ35 كلها ناجحة، exit=0**:
`e_invoicing_dao_enabled_flag` +4 · `einvoice_start_at_and_resubmit` +7 · `receipt_qr_resolver` +11 · `einvoice_end_to_end` +9 · `einvoice_master_off_scenario` +3 (بيع/طباعة/مرتجع/إقفال والمفتاح مطفأ — اختبار «سلوك الإنتاج لا يتغيّر») · `defect_026_service_enforcement` +10 · `domain_entities` +102 · `e_invoicing_usecase` +6 · `effective_item_tax_rate` +15 · `einvoice_buyer_rules` +13 · `einvoice_country_profile` +18 · `einvoice_document_status` +6 · `einvoice_master_switch_profile` +8 · `einvoice_master_switch` +14 · `first_run_profile_roundtrip` +8 · `permission_audit_invariants` +6 · `default_screen_dropdown` +8 · `screen_visibility_parity` +192 · `receipt_qr_decision` +8 · `setup_finish_runner_parity` +7 · `task_6a_einvoice_cancel_permission` +3 · `task_6b_offer_cards_edit_delete_permission` +7 · `task_7_pos_weight_dialog_permission` +3 · `e_invoicing_cancel_document` +6 · `e_invoicing_client_cannot_submit` +3 · `e_invoicing_picpos_config_form` +3 · `e_invoicing_picpos_screen` +6 · `e_invoicing_refresh_all` +6 · `einvoice_admin_section` +12 · `einvoice_gate_hides_screens` +8 · `first_run_currency` +3 · `permission_gate_runtime_harness` +135 · `screens_theme_contrast_round6c` +6 · `task_6a_einvoice_submit_permission_gate` +3 · `task_6b_offers_create_permission_gate` +3.
إضافةً إلى حراس لمسّتُها بنيةً: `presentation_db_import_guard` +2 · `i18n_catalog_quality` +1 · `picpos_settings` +1 · `settings_nav_rail` +13 — ناجحة.
**`test/structural` كاملاً: +1113، 6 متخطّاة، exit=0** (المرّة الأولى فشل `picpos_permission_parity_test` لأن الكتالوج يطلب الحرفي `const EInvoicingPicposScreen(`؛ عُدّل اللفّ إلى `EInvoiceGateScope(child: const EInvoicingPicposScreen())` مع `// ignore: prefer_const_constructors` وأُعيد التشغيل كاملاً فنجح).
`dart analyze lib`: 0 أخطاء، 3 info قديمة بلا إضافة؛ `dart analyze test`: 0 أخطاء، ملفاتي بلا ملاحظات.
`powershell -NoProfile -File D:\qa\coord\verify_delivery.ps1 -Repo D:\PICPOS-ERP -Fix` ⇒ `FAIL=0 WARN=0`، exit=0 (ملفاتي الجديدة LF خام؛ سجل العيوب CRLF).

## 4. ما لم يتحقق / قيود
- **لم أشغّل `test/` كاملاً** (بطلبك) ولا `test/integration_pg/*` (PostgreSQL ممنوع) ولا اختبارات الأجهزة/e2e.
- **اختبارا الواجهة كُتبا قبل المكوّن لكن لم يُرصد لهما فشل قبل الإنجاز** (التشغيل الأول لهما كان بعد بناء المكوّن)؛ دليل قدرتهما على الكشف هو الـmutation أعلاه (A وB وC) لا فشل البداية. فشل البداية المرصود الوحيد: اختبار الخدمة (خطأ ترجمة).
- **لا اختبار بصري/أبعاد** لقسم الإعدادات (RTL/LTR، داكن، 1366×768) ولا لقطات شاشة؛ اختُبر السلوك لا الشكل. نصوص الإنجليزية مُضافة يدوياً ولم يُشغَّل اختبار تبديل لغة للقسم.
- مدخل القائمة لمدير النظام يبقى ظاهراً والمفتاح مطفأ (DEFECT-256) والويب غير ملفوف (DEFECT-257).
- `setProfile` يمنع تغيير الدولة/نوع المكلَّف والمفتاح مفعَّل (قرار تحوّطي مني، غير مطلوب نصاً): إن أردتَ السماح فاحذف فحص `master_on`.
- «غير ذلك» يُخزَّن `OTHER` في `country_code` (يحلّ محايداً). تثبيت يغيّر قيمته من الواجهة يتخلّى عن اشتقاق العملة (JOD⇒الأردن) بعد الحفظ؛ قبل الحفظ يُعرض ما يشتقه ملف الدولة.
- الواجهة تحتاج أن يكون `databaseProvider` الفعلي قابلاً لقراءة `einvoice_master` على الجهاز؛ على جهاز عميل تهبط المفاتيح بالمزامنة (قرار الدفعة «أ») ولم أختبر هبوطها فعلياً.
- صفوف `docs/plans/scale_label_2026-11-03/scale_label_preview.pdf` و`.agents/qa/session_handoff_prompt.md` وغيرها غير الخاصة بي تُركت كما هي. تحرّك HEAD أثناء العمل (التزامان وثائقيان من جلستين أخريين: `d6cd8bcc`، `b3b4eb6d`) دون تعارض مع ملفاتي.
