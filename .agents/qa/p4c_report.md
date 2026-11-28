# تقرير الموجة P4-ج — «سند القبض بشيك» ذرّيّ

الحالة: **منفَّذ ومُختبَر على مستوى DAO وHTTP وويدجت**، و**التحقق الشامل الذي طُلب لم يكتمل** (انظر «ما لم يتحقق»).
المرجع: `.agents/qa/p4_balances_cheques_analysis.md` §5 العيب 8 و§3 صف الموجة «ج».

## 1) ما نُفِّذ (بالملف:سطر)

| البند | الملف:سطر |
|---|---|
| دالة DAO واحدة `createChequeReceipt` (extension على `AppDatabase`) | `lib/services/cheque_receipt_service.dart:140-146` |
| فحص الحمولة المسبق (طرف غائب/صفر، رقم مكرَّر في السند، مبلغ ≤ 0، خزينة غائبة) | `lib/services/cheque_receipt_service.dart:245` |
| مسار مضيف واحد `POST /api/vouchers/cheque-receipt` | `lib/services/api/api_voucher_handler.dart:106` · تسجيله `lib/services/api/routes/api_routes_write.dart` (سطر بعد `/api/vouchers/payment`) · `test/golden/api_routes.txt:90` |
| فرع المستند `documentBranchId` (فرع العمل المرسَل، وإلا فرع الخزينة) | `api_voucher_handler.dart:165` |
| عميل الشبكة: طلب واحد بلا صندوق صادر، رسالة «يتطلب اتصالاً بالخادم» | `lib/services/interceptor/cwi_vouchers.dart:253-` · `lib/services/server_proxy/server_proxy_cash.dart` (`submitChequeReceipt`) |
| بوّابة واحدة للحوار (مضيف/مستقل ⇒ DAO مباشرة، عميل ⇒ المضيف) | `lib/services/cheque_receipt_gateway.dart` · `lib/data/providers/cheque_receipt_provider.dart` |
| الحوار يستدعيها **مرة واحدة** ويعرض الخطأ الحقيقي | `receipt_voucher_dialog_picpos.dart:1099-1140` (المسار) و`:1231` (الخطأ بنوع error دون «نجاح» ولا إغلاق) |

**لماذا ملف في `lib/services` لا `treasury_voucher_dao.dart`:** الملف على سقف `file_size_ratchet` (38847)، ولا ملف `part` جديداً. الدوال المنادَاة كلها عامة فلا حاجة لخاصّ المكتبة. حجم الحوار نزل (57329 → 56100) ولم يُرفع أي سقف.

**ما لم يتغيّر حرفياً:** قيد الاستلام (`createCommercialPaper` بلا تعديل)، أثر الرصيد، حالة الورقة `pending`، `commercial_papers_dao.dart`، قيد الخصم `ChequeReceiptJEs`، أي كلاس جدول/عمود/ترحيل/`*.g.dart`. المسارات القديمة (`/api/vouchers/receipt` + `/api/commercial-papers` + `/api/receipts`) لم تُمَسّ ولا عقدها.

### الصلاحيات
الكودان **معاً**: `treasury_receipts_create` (السند) و`commercial_papers_manage` (الورقة) — هما ما يفرضه المساران القديمان — كلٌّ بفرع المستند. أحدهما وحده ⇒ 403.

### الأخطاء (بعد تراجع كامل)
`422` رفض تجاري (`ChequeReceiptException`: طرف غائب، حساب أوراق القبض غير مربوط…) · `409` تعارض (شيك مكرَّر، فترة/سنة مغلقة) · `400` جسم تالف · `403` صلاحية · 500 للبنية التحتية محجوبة التفاصيل.

## 2) السلوك القديم المُثبَت بالأرقام ثم الجديد

عميل رصيده 1000، شيكان 400 + 350، خصم 50 (الإجمالي 800)، والشيك الثاني مكرَّر:

| | القديم (`cheque_receipt_atomic_test` — «المسار القديم») | الجديد |
|---|---|---|
| صفوف السند | 1 باقٍ | 0 |
| الأوراق | 1 (400) باقية، الثانية (350) غائبة | لا أوراق (ولا الأولى) |
| رصيد العميل | 990 → **540** (خُصم 450 بلا ورقة تقابل 50 منه) | 990 بلا تغيير |
| ما يراه المستخدم | «نجاح» | الخطأ الحقيقي، الحوار مفتوح بإدخاله |

نجاح كامل (أ): صف سند واحد `cheque_voucher`، ورقتان `pending` تحمل كل منهما `sourceVoucherId`، قيد خصم واحد، رصيد العميل 1000 → **200** (= قبل − (400+350+50))، الخزنة 500 بلا تغيير. **بلا خصم:** الرصيد = الأستاذ = الكشف = −750.

الطفرة (ح): جعلتُ الأوراق تُنشأ **خارج** المعاملة مؤقتاً. نتيجة اختبار التراجع بالأرقام الفعلية: صف سند 1 (المتوقع 0) · أوراق 3 (المتوقع 1) · قيود يومية 4 (المتوقع 1) · رصيد العميل **190** (المتوقع 990) ⇒ فشل `cheque_receipt_atomic_test` (ب) وفشل نظيره عبر HTTP في `cheque_receipt_host_test`. استُعيد الملف حرفياً وتحقّقتُ بالتجزئة (SHA256 `FC46FBF5…CD0D` قبل وبعد، ولا أثر لكلمة MUTATION). السجلات: `D:\qa\p4c\mutation_*.log`.
(ملاحظة صريحة: كُتبت الاختبارات بعد التنفيذ، فدليل «يفشل أولاً» هو هذه الطفرة لا فشل قبل الكتابة.)

## 3) الاختبارات الجديدة والمعدَّلة

- `test/unit/cheque_receipt_atomic_test.dart` — **13 اختباراً** على SQLCipher: المسار القديم، (أ) ×3، (ب) ×4 (شيك مكرَّر، حساب غير مربوط، سنة مغلقة، خزينة غائبة)، (ج)، (د) ×4. **نجحت (picpos).**
- `test/integration/cheque_receipt_host_test.dart` — **16 اختباراً** HTTP حقيقي: نجاح (لا صف في `sync_outbox`)، حمولة بمعرّفات محلية مختلفة (الحل بـ globalId)، إعادة إرسال (duplicate)، 403 (بلا صلاحية / أحد الكودين / الكودان ⇒ 200)، فرع المستند لكلا الكودين (محظور في b1 مرفوض ولو كان الجهاز b2، مقبول في b2 ولو كان الجهاز b1، وبلا فرع مرسَل يُؤخذ فرع الخزينة)، تراجع كامل (409 مكرَّر / 422 حساب غير مربوط / 409 فترة / 422 طرف غائب / 400 جسم تالف)، **(و) المسارات القديمة تعمل** (`/api/vouchers/receipt` ثم `/api/commercial-papers`). **نجحت (picpos).**
- `test/widget/receipt_voucher_dialog_cheque_atomic_test.dart` — **5 اختبارات** (ز): فشل ⇒ لا «نجاح» ولا إغلاق ويبقى الإدخال (CH-1، CH-2، 800، 50) · نجاح ⇒ نداء واحد يحمل (375+375، خصم 50، عميل، خزينة)، إغلاق مرة واحدة، «تم حفظ سند القبض بنجاح» · العيب 19 (انظر أدناه) · لقطات. بوّابة مزيَّفة عمداً: القاعدة الحقيقية في ويدجت تُعلّق `pumpAndSettle` (نبّه إليه `voucher_screen_finishes_its_save_test`)، والذرّية نفسها مقيسة في الاختبارين الآخرين. **نجحت (picpos).**
- **تعديل حارس بنيوي (بدليله):** `test/structural/cheque_carries_its_voucher_test.dart` — اختبار «السلسلة كاملة في حواري القبض والصرف» كان يطلب `voucherRowId = await treasuryRepo.createReceiptVoucher(` و`sourceVoucherId: voucherRowId > 0 ? …` **في حوار القبض**؛ أزال القرارُ هذا السلوك صراحةً (الالتقاط صار داخل `createChequeReceipt`). فُصل إلى اختبارين: الصرف **بلا تغيير حرفاً**، والقبض ينقل التثبيت إلى موضعه الجديد ويقوّيه (الخدمة تلتقط `voucherId` وتمرّر `sourceVoucherId: voucherId,`، والأوراق **داخل** `transaction`، ويمنع رجوع `cpRepo.createPaper(`/`ClientWriteInterceptor.createCommercialPaper(`/`?? 0` في الحوار). لم يُحذف حارس ولا أُضعف.

## 4) العيوب المطلوب تحقّقها

- **العيب 19 (`partyId ?? 0`):** هل يمنع الحوار الحفظ بلا طرف للشيك؟ **جزئياً فقط:** يمنعه لفئة «تحصيل من عميل» (`category == 'customer_payment'`، سطر الفحص قبل الحفظ)، ولا يمنعه لفئتي «مبيعات/أخرى» (الطرف اختياري هناك) — فكان يُحفَظ السند ثم تُرسل الورقة بـ`partyId = 0`. الآن `createChequeReceipt` ترفضه برسالة عربية بلا أثر (اختبار ويدجت + DAO (د) + HTTP 422). سُجّل **DEFECT-142**.
- **العيب 9 (خصم سند القبض بشيك لا يظهر في الكشف):** **أثبتُّه ولم أصلحه.** كشف الحساب يستثني `cheque_voucher` بنوعه فيسقط سطر الخصم: رصيد 1000، شيكان 750، خصم 50 ⇒ الرصيد = الأستاذ = −800 والكشف −750 (يتّفق الثلاثة حين لا خصم). الاختبار يثبّت الفجوة ويُقلَب عند الإصلاح. سُجّل **DEFECT-141**.
- عيب إضافي: نفس الانقسام (سند ثم أوراق بـtry/catch منفصل) باقٍ في الحوار القديم وشاشة القبض/الصرف الأخرى — **DEFECT-143** (لم يُمَسّ).

## 5) سلوك الحوار بلا اتصال (قبل/بعد)

- **قبل (عميل LAN):** `ClientWriteInterceptor.createReceipt` يصف الطلب في الصندوق الصادر عند انقطاع الشبكة ويعيد `null`، فيكتب الحوار السند **محلياً أيضاً**، ثم كل ورقة: طلب إلى الخادم (يُصَفّ منفصلاً) + نسخة محلية. أي نصف مسار قابل للتفرّق: سند محلي مخصوم الرصيد وأوراق مصفوفة، أو العكس. **عميل المرآة:** `MirrorOfflineException` ⇒ «خطأ في الحفظ».
- **بعد (مسار الشيك):** عميل الشبكة بلا اتصال أو بمهلة ⇒ يُرفض الحفظ برسالة «سند القبض بشيك يتطلب اتصالاً بالخادم… لم يُحفَظ شيء» بلا كتابة محلية ولا صف صادر؛ وإعادة المحاولة آمنة (المضيف يعيد السند القائم لنفس `globalId`). المرآة غير المتصلة ما زالت `MirrorOfflineException` من `ensureWritable`. التغيير محصور في مسار الشيك فلم يكن واسعاً. **غير مقيس** بتجربة شبكة فعلية (انظر «ما لم يتحقق»)؛ الاختبار يغطي حمولة العميل ومعالج المضيف لا ناقل `ServerProxy`.
- بوّابة المحاسبة (حسابات/دور) تُفحص الآن **داخل** المعاملة (الفحص المسبق FR-013) فحُذف النداء المنفصل في الحوار؛ على عميل الشبكة تُفحص على المضيف والرسالة العربية نفسها تصل.

## 6) اللقطات (`D:\qa\screens\p4c\`)

- `receipt_cheque_form_1366.png` — النموذج معبّأ (1366).
- `receipt_cheque_failure_1366.png` و`receipt_cheque_failure_1920.png` — حوار الفشل: الخطأ الحقيقي ظاهر والإدخال باقٍ (1366 و1920).
- `receipt_cheque_success_1366.png` — بعد النجاح: الحوار مغلق وتوست «تم حفظ سند القبض بنجاح».
تُنتَج بـ`P4C_SNAPSHOTS=1`؛ أيقونات Phosphor Light تظهر مربعات في اللقطة (حدّ أداة الخطوط: Bold/Regular فقط) ولا تخص الكود.

## 7) نتائج البوابات (أرقام)

- `test/structural` **كاملاً**: picpos **966 نجاح** · default **966 نجاح** (exit=0 للاثنين).
- `flutter analyze lib` (بعد آخر تعديل في `lib/`... انظر الملاحظة): 3 معلومات `info` فقط، **كلها في ملفات لم ألمسها** (`purchase_returns_picpos_logic`، `sales_returns_picpos_logic`، `cwi_sync_orders`)، **صفر أخطاء/تحذيرات**. ملاحظة: بعدها عدّلتُ سطراً واحداً في معالج رسالة الخطأ داخل الحوار (إزالة بادئة `Exception:`) ثم حلّلتُ الحوار وملفات الاختبار الخمسة المعدَّلة/الجديدة منفردةً: **بلا مشاكل** (لم أُعد تحليل lib كاملاً)؛ وشُغّل الحوار تحت البوابة بعده فقط في الاختبارات الموضّحة.
- الملفات المفردة (picpos/default): انظر `D:\qa\p4c\batch_results.txt` وجدول الملحق أدناه.

## 8) ما لم يتحقق (بصراحة)

1. **لم تُشغَّل كل ملفات القائمة المطلوبة** (≈99 ملفاً × علامتين): اقتصرتُ على ما يمسّ الملفات المعدَّلة والمسارات (انظر الملحق)، ولم أشغّل بقية treasury*/voucher*/party_balance*/journal*/safe*/consistency_invariants بعد التعديل. السبب: الحد الزمني.
2. **`tool/pg/run_http_e2e.ps1` لم يُشغَّل.**
3. **`dart analyze test` لم يُشغَّل** (حُلّل ملف الويدجت الجديد فقط: بلا مشاكل).
4. **لم يُجرَّب** عميل شبكة حقيقي ولا المرآة ولا انقطاع اتصال فعلي (الحمولة والمعالج مقيسان، لا `ServerProxy.post` ولا `_isNetworkException`).
5. اختبار الحوار بوّابته مزيَّفة (القاعدة الحقيقية تُعلّق الويدجت)؛ الربط الفعلي الحوار↔DAO غير مقيس آلياً (البوّابة نفسها 5 أسطر).
6. لم أغيّر `ChequeReceiptPreflight` ولا استدعاءه في الحوار القديم (`receipt_voucher_dialog.dart`) ولا اختبار التماثل الذي يقرؤه؛ وأزلتُ نداءه من حوار PicPos لأنه صار داخل المعاملة.
7. صف سند الشيك لا يحمل `discount` (يبقى كما كان) — يُعالَج مع DEFECT-141 حين يُقرَّر.
8. ملفات `*.g.dart` وكلاسات الجداول وقاعدة المالك: لم تُلمس. لا commit/push.

## 9) الملحق — نتائج الملفات المفردة

اكتملت الدفعة: 32 تشغيلاً (16 ملفاً × العلامتين)، فشل 0.

| العلامة | الملف | exit | النتيجة |
|---|---|---|---|
| picpos | `test/unit/cheque_receipt_atomic_test.dart` | exit=0 | 00:25 +13: All tests passed! |
| picpos | `test/integration/cheque_receipt_host_test.dart` | exit=0 | 00:32 +16: All tests passed! |
| picpos | `test/widget/receipt_voucher_dialog_cheque_atomic_test.dart` | exit=0 | 00:11 +5: All tests passed! |
| picpos | `test/unit/cheque_receipt_leaves_a_voucher_test.dart` | exit=0 | 00:24 +12: All tests passed! |
| picpos | `test/unit/cheque_receipt_symmetry_test.dart` | exit=0 | 00:04 +6: All tests passed! |
| picpos | `test/unit/cheque_receipt_drift_repair_test.dart` | exit=0 | 00:42 +13: All tests passed! |
| picpos | `test/unit/api_routes_golden_test.dart` | exit=0 | 00:08 +3: All tests passed! |
| picpos | `test/unit/sync_strategy_endpoints_exist_test.dart` | exit=0 | 00:04 +2: All tests passed! |
| picpos | `test/integration/api_permission_guards_test.dart` | exit=0 | 00:58 +22: All tests passed! |
| picpos | `test/integration/client_voucher_server_endpoint_test.dart` | exit=0 | 00:38 +7: All tests passed! |
| picpos | `test/unit/commercial_paper_p4b1a_test.dart` | exit=0 | 00:31 +17: All tests passed! |
| picpos | `test/integration/commercial_papers_lifecycle_test.dart` | exit=0 | 00:21 +8: All tests passed! |
| picpos | `test/widget/voucher_screen_finishes_its_save_test.dart` | exit=0 | 00:10 +7: All tests passed! |
| picpos | `test/widget/screens_theme_contrast_round7b_test.dart` | exit=0 | 00:08 +8: All tests passed! |
| picpos | `test/unit/party_statement_reaches_paper_test.dart` | exit=0 | 00:08 +16: All tests passed! |
| picpos | `test/unit/voucher_numbering_grep_guard_test.dart` | exit=0 | 00:06 +1: All tests passed! |
| default | `test/unit/cheque_receipt_atomic_test.dart` | exit=0 | 00:26 +13: All tests passed! |
| default | `test/integration/cheque_receipt_host_test.dart` | exit=0 | 00:41 +16: All tests passed! |
| default | `test/widget/receipt_voucher_dialog_cheque_atomic_test.dart` | exit=0 | 00:13 +5: All tests passed! |
| default | `test/unit/cheque_receipt_leaves_a_voucher_test.dart` | exit=0 | 00:27 +12: All tests passed! |
| default | `test/unit/cheque_receipt_symmetry_test.dart` | exit=0 | 00:05 +6: All tests passed! |
| default | `test/unit/cheque_receipt_drift_repair_test.dart` | exit=0 | 00:56 +13: All tests passed! |
| default | `test/unit/api_routes_golden_test.dart` | exit=0 | 00:08 +3: All tests passed! |
| default | `test/unit/sync_strategy_endpoints_exist_test.dart` | exit=0 | 00:06 +2: All tests passed! |
| default | `test/integration/api_permission_guards_test.dart` | exit=0 | 01:42 +22: All tests passed! |
| default | `test/integration/client_voucher_server_endpoint_test.dart` | exit=0 | 00:38 +7: All tests passed! |
| default | `test/unit/commercial_paper_p4b1a_test.dart` | exit=0 | 00:31 +17: All tests passed! |
| default | `test/integration/commercial_papers_lifecycle_test.dart` | exit=0 | 00:21 +8: All tests passed! |
| default | `test/widget/voucher_screen_finishes_its_save_test.dart` | exit=0 | 00:11 +7: All tests passed! |
| default | `test/widget/screens_theme_contrast_round7b_test.dart` | exit=0 | 00:08 +8: All tests passed! |
| default | `test/unit/party_statement_reaches_paper_test.dart` | exit=0 | 00:07 +16: All tests passed! |
| default | `test/unit/voucher_numbering_grep_guard_test.dart` | exit=0 | 00:07 +1: All tests passed! |

