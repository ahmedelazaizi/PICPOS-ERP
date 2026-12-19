# CON-AO — الاعتماد البعيد للمسودة مؤجَّل بلا صرف نقدي (الدفعة 3، البند 8)

الشجرة: `D:\PICPOS-lanes\conAN` (فرع `lane/conAN`، الأساس `606618c4`). لا commit ولا push.

## 1. ما تغيّر
- `lib/domain/models/sales_return_refund_split.dart`: تعداد جديد `ReturnRefundMode { immediate, deferred }`، ومعامل اختياري `refundMode` في `SalesReturnRefundSplit.from` (افتراضه `immediate` فلا يتغيّر أي منادٍ قائم). `deferred` يعيد `arRefund = totalReturn - عكس التقريب` و`cash = bank = 0` و`actualRefundToPay = 0`.
- `lib/data/repositories/returns_repository_impl.dart`: معامل اختياري `refundMode` في `processSalesReturn` يُمرَّر إلى `_refundSplitFor` (معامل موضعي اختياري ثالث). لا تغيير في بقية التنفيذ: لأن `cashRefund = 0` لا يُكتب صف `payment` ولا يلزم وردية (`requiresOpenShift` false)، وتُكتب المذكّرة `sales_return_balance` وتُستدعى `adjustPartyBalance(-x)`، ويُرحَّل القيد بدائن ذمة العميل. وأُضيفت اللاحقة ` [SRET-N]` إلى `notes` حركة مخزون المرتجع (الدفعة 2 نُقلت هنا).
- `lib/services/admin_commands/admin_command_executor.dart`: اعتماد `approve.sales_return_draft` يمرّر `refundMode: ReturnRefundMode.deferred` دائماً. شكل الأمر الموقَّع لم يتغيّر.
- اختبار جديد `test/integration/remote_draft_approval_deferred_refund_test.dart` (5 اختبارات).
- تحديث متوقَّع في `test/integration_devices/con_c_execution_failed_test.dart` (اختباران كانا يثبتان الصرف النقدي عند الاعتماد البعيد): (ب) بلا خزنة نقدية كان `rejected/no_cash_safe` فصار `done` بلا صف `payment`، و(ج) بلا وردية كان `validation_failed` فصار `done` بلا صف `payment`. كلاهما بتعليق يذكر قرار المحاسب. لم يُضعَف أي تأكيد آخر.

## 2. الاختبارات
- الجديد: 5/5 يمر. يغطي: لا صف `payment`، مذكّرة `sales_return_balance` بمبلغ 100، متوقع الوردية دون تغيّر، أرصدة الخزائن دون تغيّر، رصيد العميل ينقص 100، دائن `1121*` = 100 ولا دائن `111*` في القيد، المسودة `posted`؛ الاعتماد بلا وردية يمر؛ اللاحقة `[SRET-N]` في الحركة؛ مسار المكتب الافتراضي يصرف 100 نقداً ويخفض المتوقع 100 بلا مذكّرة؛ وحدة التقسيم (deferred كله ذمة، immediate كما كان).
- «تفشل أولاً»: الطفرة A أدناه تعيد السلوك القديم (تجاهل المعامل) فتفشل 3 اختبارات. لم أُجرِ تشغيلاً على شجرة بلا `ReturnRefundMode` لأن الاختبار لا يُترجَم أصلاً بدونه.
- ثلاث طفرات على `returns_repository_impl.dart` (استُعيد الأصل بعد كل طفرة، وتحقّقت من تطابق SHA-256 للأصل):
  - الأصل: `3EAF6D4E63124FD56E74B795861AF7CB44AADAF294C25FDE1978910B3AF2EF22` (قبل تحويل EOL، انظر §4).
  - A تجاهل `refundMode` (حذف تمريره إلى `from`): SHA `2902E55374974028E9E98E15D8FD2DBD8FC598B2C50F0624E015E1E9C8842A3D` → **قُتلت** (+2 -3).
  - B تطبيقه على مسار الكاشير (الافتراضي في `processSalesReturn` = `deferred`): SHA `B77710D60432FD725E957D18EF0C33C7F7EFEF345A95AF025CAAD44FD779B52D` → **قُتلت** (+4 -1).
  - C مذكّرة بلا قيد ذمّة (`arRefund: 0` في ترحيل القيد): SHA `12284433350CC49AADD9E4DC3AD8E693330F9A8339E4FFAEF472EDEEE30813B7` → **قُتلت** (+2 -3).
- دفعة المرتجعات/الاستبدال/الأوامر البعيدة (130 ملفاً بالاسم المحدّد دون `edit_reversal_live_path` ودون ملفات `pg`/`integration_pg`/`http_e2e`، مع أربعة ملفات `con_c`/`cond_grant` للأوامر البعيدة): الفاشل الوحيد كان `con_c_execution_failed_test` (اختباران متوقَّعان) وبعد تحديثهما 8/8 يمر. المجموع قبل التحديث: +1034 ~22 -2 (22 تخطٍّ مصدره الاختبارات نفسها).
- `test/security` و`test/structural` (تشغيل واحد): الفشل كله في `test/security` (ستة ملفات: `first_user_credentials_delivery`، `host_password_endpoint`، `offline_login_credential_binding`، `older_client_201_voucher_header_compat`، `pos_device_pairing`، `user_sync_preserves_argon2_credentials`)، ولا فشل في `test/structural`. لا علاقة لها بالمرتجعات. أعدت تشغيل الملفات الستة نفسها مرتين: على شجرة بلا تعديلاتي (بـ`git stash` ثم استعادة) ومعها، والنتيجة متطابقة `+43 -1` (الفاشل `pos_device_pairing_test`: «role-aware login»)، أي فشل سابق على عملي. أما الفشل الأكبر (10) في التشغيل الأول فلم يتكرر في الإعادة المنفردة، فهو تأثير تشغيل الحزمة كاملة (حمل/ترتيب) لا تعديلي.
- `dart analyze lib`: 0 أخطاء (6 ملاحظات info لا تخص ملفاتي). ملاحظة: `dart analyze` لا يقبل `--no-pub` فشُغّل بدونه.
- `dart run tool/gen_assistant_kb.dart --check`: خروج 0 (شُغّل بدون `--no-pub`؛ لم يتغيّر `pubspec` ولا شيء في `git status` غير ملفاتي).
- `verify_delivery.ps1 -Repo D:\PICPOS-lanes\conAN -Base 606618c4 -FrozenFile D:\qa\wave3_map\FROZEN_KEEP.txt` بلا `-Fix`: FAIL=0 WARN=1 (التحذير: عمليات flutter/dart لعاملين آخرين). في أول تشغيل كان EOL فاشلاً (انظر §4) فصُحّح.

## 3. سقف الحجم
- `returns_repository_impl.dart`: 47012 بايت (LF) مقابل سقف 47048 في `file_size_baseline.txt`. اقتُصر التعليق في الملف لهذا السبب (التوثيق في التعداد).
- `admin_command_executor.dart` دون 30KB. الملف الجديد 250 سطراً أو أقل.

## 4. نهايات الأسطر
الشجرة كانت CRLF في نسخة العمل بينما الفهرس LF، وفشل `verify_delivery` بذلك. حوّلت الملفات الأربعة التي أملكها إلى LF بإزالة CR فقط (دون `-Fix` ودون `dart format`). الاختبار الجديد LF.

## 5. ما لم يتحقق / مخاطر
- **عميل بلا ذمّة**: في `deferred` على فاتورة بلا `customerId` تبقى ساق الذمّة في القيد (دائن 1121 العام) بلا `adjustPartyBalance` ولا مذكّرة (الشرط `customerId != null` قائم). لم يظهر في الاختبارات لأن `createSalesInvoice` بلا عميل يربط العميل النقدي (1121-CASH). لم أختبر فاتورة بـ`customerId = null` حرفياً. القرار المحاسبي لهذا الشكل خارج نطاقي.
- المذكّرة تُكتب على `resolveRefundSafe(userId)`؛ إن لم توجد خزنة نقدية نشطة تُترك المذكّرة (القائم) لكن رصيد الذمة والقيد يُرحَّلان (الاختبار (ب) المحدَّث). لم أغيّر هذا السلوك.
- وضع العميل (`isClientMode`) ومرجع الخادم: التمرير `paid = actualRefundToPay = 0` يتحقق بالتصميم، **لم أشغّل** مساراً بخادم ولا PostgreSQL، ولم أتحقق من `loyaltyReturnRefund` مع التقسيم المؤجَّل (عجز النقاط يُخصَم من ساق الذمّة) بتشغيل مخصص.
- لم أضف زرّ/حوار المكتب («اعتماد كمستحق») ولا «صرف المستحق» (الدفعتان 4 و5).
- في `git stash list` عنصر قديم ليس لي (`SaleBatchConsumptions...`)؛ لم ألمسه.
- لم أُشغّل `tool\qa\run_full_gate.ps1` ولا ملفات `pg`/`integration_pg`/`http_e2e` ولا `edit_reversal_live_path` (حسب الطلب).
