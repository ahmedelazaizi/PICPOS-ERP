# تقرير تطبيق تصحيحات تدقيق الدقة التقنية على بطاقات المساعد

الفرع `lane/card-fix` (من `fe61743d`). لا commit. المصدر: `D:\qa\card_audit\` (`audit_report.md` و`card_verdicts.csv` و`card_audit.csv`).

## 1. الخلاصة

- 41 بطاقة يدوية عُدّلت (الجسم/الخطوات، وأحياناً `requiresPermission`/`screenRef`/مراسٍ)، و3 بطاقات مولَّدة صُحّحت عبر المولِّد.
- العدد الفعلي للبطاقات اليدوية ذات `proposed_rewrite` هو **41 لا 46**: من الـ49 بطاقة ذات اقتراح، 8 مولَّدة بلا ملف في `cards/` (`msg.journal_unbalanced` و`msg.period_close_sequence` و`msg.period_reopen_year_closed` و`msg.reopen_permission_denied` و`msg.year_close_open_periods` و`perm.delete_fiscal_year` و`perm.delete_posted_journal` و`perm.modify_locked_invoice`).
- لم يُمسّ `lib/**` ولا `server/**` ولا `mobile*/**` ولا `packages/picpos_permissions/**` ولا المحرك ولا المعجم ولا العتبات ولا الأسئلة الذهبية. معرّفات البطاقات وعددها (594) كما هي؛ `kb.json` يطابق المولِّد (`--check` خرج 0).
- الاقتراحات لم تُنقل آلياً: فتحتُ الأدلة المشكوك فيها وفحص قرّاؤها (للقراءة فقط) كل ادعاء جديد في الصياغات المقترحة؛ وما ثبت مبالغاً فيه عُدّل (الجدول).

## 2. البطاقات اليدوية المعدّلة

| id | ما غُيّر | حكم التدقيق |
|---|---|---|
| concept.close_sequence_rule | أول نشاط: المخزون بتاريخ الإنشاء، ولا نشاط = لا منع | partial |
| limit.branch_close_not_built | «الشركة كلها/كل الفروع» بدل «كل التطبيقات»؛ حُذف ادعاء «إغلاق الوردية منفصل» (غير قابل للتحقق) | unverifiable ×2 |
| msg.period_locked_save | إزالة «افتح السنة أولاً»؛ لا إعادة فتح لسنة مقفلة؛ إعادة الفتح لفترة في سنة مفتوحة فقط (**حرجة 4**) | partial/overclaim |
| proc.close_year | القيد فقط إن وُجدت أرصدة؛ استثناء السنة قبل أول نشاط؛ لا أرصدة افتتاحية تلقائية؛ لا إعادة فتح سنة | partial |
| proc.reopen_period | الأيقونة للجميع والإذن عند الضغط؛ لا إعادة فتح لسنة مقفلة؛ الشرط «أي فترة لاحقة مقفلة» (**حرجة 4**) | partial/conflict |
| proc.c_create_fiscal_year | رسالة الدعم الفني تظهر بعد «تأكيد» لا عند فتح الحوار | partial |
| proc.late_document | أُعيدت كتابتها: حُذفت الادعاءات الثلاثة غير القابلة للتحقق (لا ترحيل تلقائي، قرار المحاسب، استشر المحاسب) وادعاء الفاتورة المعاد إرسالها؛ مستندات المندوب السحابية «حركات…معلّقة برمز period_closed» | unverifiable ×3 + partial + conflict |
| msg.purchase_return_period_closed | معيار تاريخ فاتورة الشراء الأصلية؛ رسالة تعديل المرتجع مختلفة الصيغة في الشاشة | partial |
| concept.critical_permissions | «حذف سنة مالية» محجوزة غير مبنية؛ أسماء الرسائل مختصرة؛ فحص «تعديل فاتورة مقفلة» لفاتورة مقفلة فقط؛ الأيقونة تظهر للجميع | partial/conflict |
| proc.reverse_journal | لا حذف للقيد المرحَّل؛ نص «القيد معكوس بالفعل أو تعذّر العكس»؛ زر العكس أيقونة؛ فحص «إنشاء قيود يومية» في الشاشة فقط | partial ×3 |
| concept.manager_approval | حُذفت الخطوة 3 الخاطئة «أعد تنفيذ الإجراء» (يُنفَّذ تلقائياً)؛ المدير يوافق على غير الحرجة؛ الحرجة تُرفض في طبقة التنفيذ | wrong + partial ×3 |
| msg.credit_limit_exceeded | الحامل يتجاوز بنفسه (لا إذن طرف آخر)؛ السياسات منع/تحذير/إيقاف؛ حد صفر لا يُفحص؛ سبب التجاوز إلزامي في الواجهة | partial/conflict |
| concept.einvoice_buyer_rules | `screenRef: null` فقط (لا شاشة تعرض القواعد) | screen no |
| concept.tax_inclusive_prices | المفتاح داخل «إعدادات البيع السريع»؛ القسمة على إجمالي السطر بعد الخصومات | partial ×2 |
| concept.vat_reconciliation | `requiresPermission: reports_taxes` | perm no |
| proc.c_company_default_tax (not_ready) | الحقل داخل «الإعدادات ← البيع السريع ← إعدادات البيع السريع الرئيسية»؛ الدخول `settings_pos_edit` والتغيير `settings_tax` أو موافقة مدير؛ الخطوات الثلاث؛ مرساة جديدة؛ `requiresPermission: settings_pos_edit` | wrong ×2 + partial |
| proc.c_einvoice_send_cancel | الإرسال من لوحة التفاصيل؛ «إلغاء المستند» للمعتمد؛ `requiresPermission: einvoice_view` (كان `einvoice_submit`) | perm no |
| proc.einvoice_activation | أسباب «غير مفعّلة»: المفتاح/المنصة/الترخيص/نوع المكلَّف (لا بيانات الاتصال ولا تاريخ البدء)؛ دولة ثالثة «غير ذلك» | wrong + partial |
| proc.line_tax_override | النقرة العادية تُطفئ الضريبة بلا صلاحية؛ الاختيار بالضغط المطوّل؛ صلاحيتا `pos_price_edit` و`purchases_cost_edit` | partial/overclaim |
| concept.cheque_lifecycle | لا زر إلغاء للشيك الصادر ولا «سحب» (**حرجة**)؛ التجديد غير موجود في الشاشة الحالية؛ «صادر» ليست حالة | wrong + partial ×2 |
| proc.bounced_cheque | «إعادة إيداع» تنقلها إلى «مودع» لمن يملك `commercial_papers_manage`؛ القيد بلا عمولة ومشروط بربط الحسابين؛ حُذف قرار المحاسب؛ `requiresPermission: commercial_papers_manage` | perm no + unverifiable |
| proc.endorse_cheque | زر «تجيير» للكمبيالة الواردة بالخزنة أو بالحافظة فقط | partial ×2 |
| proc.issue_cheque | الإصدار من «سند صرف» والدفاتر من «إدارة الشيكات»؛ `screenRef: paymentVoucher` (كان `chequeBooks`) | screen no |
| proc.card_settlement | لا تسوية بطاقة؛ حُذف «استشر المحاسب» | unverifiable |
| proc.customer_refund | النوع «استرداد عميل» داخل «الخزينة» فقط؛ `screenRef: treasury` (كان `paymentVoucher`) | screen no |
| proc.correct_payment_method | فحص الفترة بتاريخ اليوم لا بتاريخ الفاتورة؛ شروط المنع | overclaim + partial |
| proc.edit_sales_invoice | الفاتورة المصدَرة لا تُعدَّل؛ تصحيح الدفع من البيع السريع فقط؛ حُذفت «ثم فاتورة جديدة» | unverifiable + partial |
| proc.void_sales_invoice | زر الحذف مخفي في الصف ومعطَّل في الشريط الجماعي | partial |
| proc.sales_return (not_ready) | الخطوة 3: التسوية محسوبة (الذمة أولاً ثم طريقة القبض الأصلية) وللقراءة فقط؛ الصلاحيات مفصولة: الترحيل `sales_return_approve`، المرتجع السريع `sales_return_create` + الموافقة، و`pos_return` في المستودع للمسارين | wrong + partial ×4 |
| proc.opening_balances | حقل الرصيد الافتتاحي عند الإضافة فقط؛ القيد مقابل الأرباح المحتجزة ويُتخطى بصمت إن لم تُربط؛ حُذف «راجع محاسبك» | unverifiable |
| msg.account_not_linked | الحل ليس واحداً (حساب الطرف في فرق الصرف)؛ حُذف «بعد الحفظ» | overclaim + unverifiable |
| concept.cost_recalc | حالات المتوسط الحدّية؛ التكاليف المحمّلة؛ استبدال القيد؛ `requiresPermission: purchases_edit` | perm no |
| proc.stock_count | الفارق يُعاد حسابه عند الاعتماد؛ ربط المخزون دائماً والعجز/الفائض عند وجوده؛ `requiresPermission: reports_view` | perm no + partial |
| proc.landed_cost | **حُذف «لا يُتراجع إلا بإلغائه»** (لا دالة لإلغاء التطبيق)؛ المدخل «المشتريات الخارجية»؛ `screenRef: importPurchases`؛ مرساة الكتالوج انتقلت إليها | wrong + screen no |
| proc.negative_stock_setting | واجهتان لإعداد عام واحد وعلم لكل صنف | partial |
| concept.admin_dev_passwords | الإصدار من «اقتران جهاز جديد» وحقل «رمز الإقران»؛ التجزئة منسوبة لنص الشاشة | partial ×2 |
| concept.db_recovery_code | الكتلة لا تظهر على الويب ولا مع PostgreSQL؛ الحوار يُغلق بالتأكيد أو بالإجابة «نعم» | partial ×2 |
| concept.sync_mark_all | الصفوف تبقى بحالة مزامَنة يدوية ولا تُحذف؛ مكان فتح الحوار | partial ×3 |
| msg.backup_failed | **أُزيل شريط «آخر نسخة ناجحة»**؛ رسائل الإشعار بعد «نسخ»؛ رسالة الترقية الإلزامية؛ حُذفت مرساة الشريط | wrong ×2 + partial |
| proc.restore_backup | الاستعادة تُجدول وتكتمل عند إعادة التشغيل؛ نسخة الأمان قبل الفحص | partial |
| proc.unlink_device | المسح لهاتف المخازن؛ تطبيق المندوب يُبقي الطابور ويرسله ثم يمسح (قرأتُ `mobile/lib/state/revoked_device.dart`)؛ أجهزة الشبكة المحلية تتوقف فقط | partial ×2 |

بطاقات يدوية من الـ64 بلا اقتراح (جاهزة كما هي) لم تُمس.

## 3. ما لم أطبّقه كما اقترح التدقيق، ولماذا

- **صياغات عُدّلت بعد فحص الكود**: `proc.late_document` (إرسال الفاتورة دون اتصال لم أجد مساره في الكود)، `concept.cheque_lifecycle` (يوجد «إعادة إيداع» للصادر المرتجع فلا يصح «تسجيل خصم فقط»؛ والحالة القديمة `partial_collected` تُعرض)، `proc.bounced_cheque` (القيد مشروط بربط حسابين)، `concept.critical_permissions` (حذف السنة محجوز)، `proc.unlink_device` (المندوب يُبقي الطابور)، `msg.credit_limit_exceeded` (صندوق النموذج لا يعرض الرصيد والمبلغ الآجل)، `proc.landed_cost` (التوزيع بالتساوي على أسطر فاتورة الشراء لا على بنود الورقة)، `concept.sync_mark_all` و`msg.purchase_return_period_closed` و`proc.reopen_period` و`msg.period_locked_save` و`proc.c_create_fiscal_year` و`proc.reverse_journal` و`proc.einvoice_activation` و`proc.c_einvoice_send_cancel` و`concept.manager_approval` (تدقيقات طفيفة).
- **حُذف ما لا يمكن التحقق منه**: ادعاء الوردية في `limit.branch_close_not_built`، والادعاءات الثلاثة في `proc.late_document`، وعبارات «استشر المحاسب/قرار للمحاسب» في `proc.card_settlement` و`proc.edit_sales_invoice`، و«وأصدر فاتورة جديدة»، وعبارة «الجرد الدوري مخفية من القائمة» في `proc.stock_count`.
- **علامات `«…»` → `“…”`**: اختبار المراسي يرفض `«»` إلا على تسمية واجهة موثّقة أو عنوان بطاقة مولَّدة؛ فنصوص الرسائل وعناوين البطاقات اليدوية بـ`“…”`.
- **لم أغيّر `requiresPermission`/`screenRef` لأحكام `unclear`** (التدقيق لم يحسمها): `concept.critical_permissions` و`proc.einvoice_activation` و`proc.line_tax_override` و`proc.sales_return` و`proc.landed_cost` (الصلاحية) و`msg.credit_limit_exceeded` و`proc.late_document` و`proc.reopen_period`… وهي قرارات لاحقة.
- **اختياراتي حيث ذكر التدقيق أكثر من رمز صحيح**: `proc.c_company_default_tax` ← `settings_pos_edit` (بوابة الدخول التي لا بديل عنها؛ وتغيير الحقل `settings_tax` له بديل موافقة مدير، وهو مذكور في المتن)؛ `proc.c_einvoice_send_cancel` ← `einvoice_view` (القاسم المشترك للإرسال والإلغاء)؛ `proc.bounced_cheque` ← `commercial_papers_manage` (الإجراء الوحيد المتاح للمستخدم).
- **بطاقات مولَّدة لم تتغيّر بياناتها**: `perm.modify_locked_invoice` (إضافة «لا تُعدَّل فاتورة المبيعات بعد إصدارها» تحتاج حقلاً جديداً لا يوفّره المولِّد دون تغيير منطقه). وستّ بطاقات `msg.*` المقفَلة بقيت `screenRef: null` (انظر القسم 4).
- لم أتحقق من الأسماء الإنجليزية في `perm.*` (يعرضها السجل المركزي كما هي).

## 4. المولِّد (`tool/gen_assistant_kb.dart`)

- **ملاحظات المطوّر بالعامية** لـ`nonToggleableReason`: خريطة `_neutralNonToggleable` تستبدل الجملة كاملة بصياغة فصحى محايدة: «هذه الصلاحية محجوزة ولا أثر لها حالياً لأن الميزة غير مبنية بعد؛ ولا يمكن تبديلها.» (7 بطاقات `perm.*` بنص «الخاصية ما اتبنتش»)، وثلاث ملاحظات أخرى بعامية («كارت»، «مش»، «جوه»): `dashboard_sales_today` والمرتجع (`editPurchaseReturn`) و`delete_posted_journal`. الأخيرة كانت **خاطئة** (تنسب أثراً لـ`_reverseOldXJournalEntry`) فاستُبدلت بـ«لا يفحصها أي إجراء… والتصحيح يكون بعكس القيد». وأُضيف حارس يرمي خطأً عند ظهور علامة عامية جديدة (`اتبنتش`، `مش`، `جوه`، `كارت`) بلا بديل. لم يتغيّر مرساة ولا معرّف ولا عدد؛ بحث `kb.json` عن هذه العلامات يعطي 0 (ما عدا تطابقاً واحداً لكلمة «كارت» لم أفحص موضعه ولم أمسّه).
- **متن رسائل الرفض المسمّاة (`_MsgSpec.meaning`)** صُحّح نصه فقط (القالب والمراسي كما هي): `msg.period_reopen_year_closed` (النص يطلب فتح السنة ولا إجراء لذلك — **حرجة 4**)، و`msg.period_close_sequence` (تفاصيل أول نشاط)، و`msg.year_close_open_periods` (فحص بالسنة التقويمية)، و`msg.reopen_permission_denied` (لا موافقة مدير بديلة)، و`msg.journal_unbalanced` (الشرط «أو» لا «و»).
- **منطق ملء `requiresPermission` و`screenRef` لم يُغيَّر.** ما رأيته في الـ14 بطاقة مولَّدة عالية المخاطرة: الحقلان `null` دائماً حتى حين يكون الإجراء محروساً وشاشته معروفة: رسائل الإقفال الست (`msg.period_close_sequence` و`msg.period_reopen_sequence` و`msg.period_reopen_year_closed` و`msg.reopen_permission_denied` و`msg.year_close_open_periods` و`msg.year_close_sequence`) شاشتها الصحيحة `fiscalYear`، وصلاحياتها `fiscal_period_close` أو `modify_closed_period` أو `fiscal_year_close`. ولم أطبّق أيّاً من الحقلين (قرار لاحق). وبطاقات `perm.*` يُرجَّح أنها كذلك (`pos_view_cost` و`pos_view_profit` و`sales_return_edit`) ولم أفحصها.

## 5. الأخطاء الحرجة في المنتج (النقطة 4)

- «إعادة فتح السنة المالية»: صُحّحت `msg.period_locked_save` و`proc.reopen_period` (يدوية) و`msg.period_reopen_year_closed` (مولَّدة، متنها من المولِّد) لتصف أن لا إعادة فتح لسنة مقفلة ولا تتعارض مع `proc.close_year`. لم يُعدَّل الكود (`accounting_fiscal_dao.dart:425`).
- زر «إلغاء» للشيك الصادر: أُزيل من `concept.cheque_lifecycle`.
- إلغاء تطبيق التكاليف المحمّلة: أُزيل من `proc.landed_cost`.
- شريط «آخر نسخة ناجحة»: أُزيل من `msg.backup_failed`.

## 6. الذهبية (قبل/بعد)

| المقياس | قبل | بعد |
|---|---|---|
| الأسئلة المعدودة | 640 | 640 |
| top1/top3/outcome (الإجمالي) | 100%/100%/100% | 100%/100%/100% |
| سلبيات مجابة | 0 | 0 |
| حجب الصلاحية | 22/22 | 22/22 |
| تسرّب | 0 | 0 |
| unknown / out-of-scope | 43/43 و20/20 | 43/43 و20/20 |
| أقرب هامش لسلبي | 0.545 | 0.543 |
| النتيجة | PASS | PASS |

أسئلة تأثرت أثناء العمل (وعولجت بتعديل نصّ بطاقتين لا بالكلمات المفتاحية ولا العتبات):
- `G-X07-iq` («شلون أربط النظام ويه بوابة دفع غير موجودة؟») صار «يُقترح» `msg.account_not_linked` بعد أن أضفتُ عبارة «غير موجود» في متنها؛ أُعيدت صياغتها («لم يُربط… ولا حساب بالرمز الافتراضي») فعاد 0 سلبي مجاب.
- سلبي «كيف أصدر شهادة خصم من المنبع للمورد؟» (أعلى بطاقة `proc.issue_cheque`) ارتفعت ثقته إلى 0.547 فخرق «هامش الأمان» (يلزم ≤ 0.546) بسبب إزالتي فعل «أصدر» من `proc.edit_sales_invoice` (انخفض عدد الوثائق الحاملة له فارتفع وزنه). أُعيدت العبارة بصيغة صحيحة («الفاتورة التي أصدرها المستخدم لا تُعدَّل») فصار 0.543. لم تُمسّ الكلمات المفتاحية ولا العتبات ولا الأسئلة الذهبية.

## 7. التحقق (ما شغّلته فعلاً)

- `dart run tool/gen_assistant_kb.dart --check`: خرج 0. لقطة المعرّفات لم تتغيّر (لا معرّف جديد).
- `run_full_gate.ps1 -Target`: `assistant_kb_anchors_test` (مرّ بعد إصلاح علامات `«»`) و`assistant_screenrefs_reachable_test` (مرّ؛ unified 79/79) و`assistant_eval_gate_test` (مرّ) و`identity_scrub_guard_test` (مرّ) و`test/structural` كاملاً (1143 مرّ، 7 تخطّاها الاختبار نفسه، 0 فشل).
- `dart test` في `packages/picpos_assistant`: 172 مرّ.
- `dart analyze lib` و`dart analyze test`: 0 أخطاء (تنبيهات info سابقة فقط).
- `verify_delivery.ps1` بلا `-Fix`: أظهر 43 ملفاً من ملفاتي فقط بنهايات CRLF (نسخة العمل)؛ حوّلتها يدوياً إلى LF فصار `FAIL=0 WARN=0`.
- نسخت `sqlite3.dll` (قراءة فقط من `D:\PICPOS-ERP\build\...`) إلى `build\` في شجرتي؛ المجلد `build\` غير متتبَّع.

## 8. عيوب وملاحظات على الكود (لم أُدخلها في السجل ولم أصلحها)

- `accounting_fiscal_dao.dart:425` يطلب «إعادة فتح السنة المالية» ولا إجراء لذلك.
- `delete_posted_journal` معرَّفة ولا تُفحص في أي مكان؛ و`modify_locked_invoice` بلا أثر لأن `InvoiceEditPolicy` يمنع تعديل كل فاتورة مصدَرة؛ و`delete_fiscal_year` محجوزة.
- حوار الكود «إلغاء التطبيق» في `landed_cost_picpos_screen.dart:1199` مضلِّل (لا دالة إلغاء).
- فحص الفترات المفتوحة عند إقفال السنة بالسنة التقويمية لا بـ`fiscalYearId` ولا يستثني المحذوفة (`accounting_fiscal_dao.dart:153-161`)، و«أول نشاط» للمخزون بتاريخ الإنشاء (`:403-408`).
- «مطابقة الكل» تُسقط عمليات من طابور الإرسال بلا صلاحية (`sync_management_dialog.dart:142-171`).
- اعتماد الجرد بلا فحص صلاحية سوى `reports_view`.
- `BackupStatusStrip` داخل `BackupSettingsWidget` غير المستعمل.
- تعليق `offline_sync_worker_drain.dart:385` يذكر تسامح 0.01 والقيمة الفعلية صفر.
- تباين في الأدلة: التدقيق قال إن تطبيق المندوب غير موجود في المستودع، وهو موجود في `mobile/`.

## 9. ما لم يتحقق

- لم يُشغَّل التطبيق: كل التحقق قراءة كود واختبارات بنيوية؛ لم أُجرِ تجربة واجهة.
- قرّاء القراءة فقط لم يتتبّعوا كل مسار حفظ: ادعاءات «لا يستثني أحداً حتى المدير» (`msg.period_locked_save`) و«لمرة واحدة» و«8 أحرف» (`concept.admin_dev_passwords`) و«كلمات المرور مجزّأة» (من نص الشاشة فقط) لم تُتتبَّع بالكامل.
- لم أفحص الـ`perm.*` المولَّدة الأخرى للملاحظات العامية؛ اعتمدتُ على الحارس الذي يرمي خطأً عند التوليد.
- لم أعدّل الأسئلة الذهبية ولا الكلمات المفتاحية.
