# تقرير الدفعة أ — مسار فوترة مصر (ETA): ما يُبنى بلا بيانات من المالك

> المنفِّذ: Avalon · الشجرة `D:\PICPOS-lanes\eta-a` (فرع `lane/eta-a`، الأساس `20ae676a`) · لا commit (القائد يلتزم) · 8-12

## 0. الخلاصة

- بُني: بنّاء حمولة v1.0 (فاتورة `i` · إشعار دائن `c` · مدين `d`) بعشريّ ثابتٍ بخمس خانات، ومُسلسِل قانونيّ رسميّ، وواجهة `EtaSigner` مجرّدة، وتصحيح بروتوكول الخدمة، وضُبطت `providerServiceConformant=false` لمصر.
- **المُسلسِل يطابق مثال المصلحة بالبايت** (5752 بايت، SHA-256 `d43fae25…2651`)، **والهشُّ نفسُه موجودٌ داخل توقيع CMS الرسميّ** `one-doc-I.json` (سمة messageDigest) — دليلٌ مستقلٌّ عن مُسلسِلنا.
- **لا يُرسَل مستندٌ v1.0 إلا موقَّعاً**؛ بلا مُوقِّع ⇒ `signer_not_configured` قبل أيّ مصادقةٍ أو شبكة. لا توقيع مزيّف في `lib` (الوهميّ في `test/helpers` فقط).
- إنتاج مصر الآن `canTransmit=false` (سببه `serviceNotConformant`) والأردن كما هو والمفتاح مطفأ افتراضياً.
- لم يُلمَس: Drift · `*.g.dart` · `schemaVersion` · الترحيل · `build_runner` · `pubspec.yaml` (`crypto` موجودة أصلاً) · `lib/presentation/**` · `lib/core/permissions/**` · `packages/` · JoFotara · `tool/pg/*` · `raw_columns_expected.txt` · `file_size_baseline.txt`.

## 1. البند (1): `EtaDocumentBuilder`

الملفات الجديدة (كلّها < 30KB، LF): `eta_decimal.dart` (5.9KB) · `eta_json.dart` (5.7KB) · `eta_document_builder.dart` (21.9KB) · `eta_payload_adapter.dart` (6.0KB) في `lib/services/e_invoicing/`.

**المعادلات** من صفحة «document-validation-rules» الرسميّة (قُرئت كاملةً): `salesTotal = quantity × amountEGP` · `netTotal = salesTotal − discount.amount` · `total = net + T1 + T2 + T3 + رسوم T5..T12 + غير الخاضعة − itemsDiscount − ΣT4` (**بعد الضريبة**؛ كودُ اليوم كان `total = salesTotal`) · الفاتورة: `totalAmount = Σ total − extraDiscountAmount` وكلُّ المجاميع = مجاميع السطور **بالضبط** (BigInt مضروبٌ في 10^5، جمعٌ دقيقٌ بلا انجراف).

**قاعدة التقريب (موثّقة في رأس `eta_decimal.dart`):** نصفٌ بعيداً عن الصفر عند الضرب والنسبة والتحويل من `double` (تُمرَّر `double` عبر عشر خانات ثابتةٍ ثمّ خمس، فيسقط ضجيجُ التمثيل). **[لم يُؤكَّد رسمياً]** أنّ البوّابة تستعمل القاعدة نفسها؛ الدليل ينصّ على «خمس خانات» فقط. تُغيَّر في `_roundDiv` وحدَها.

**الخصم مرّةً واحدة (قرارٌ بدليل):** الصفحة تعرّف `discount.amount` خصماً تجارياً يُطرح في `netTotal` و`totalDiscountAmount = Σ discount.amount`، و`itemsDiscount` «خصم أصناف غير خاضعة للضريبة» (`totalItemsDiscountAmount = Σ itemsDiscount`) ويدخل معادلة `total` سالباً. فالخصم التجاري يُكتب في `discount.amount` **فقط** و`itemsDiscount = 0` ما لم يُمرَّر صراحةً. الكود القديم كتبه فيهما فخُصم مرّتين. ومعدّل الخصم يُكتب `0` ما لم يُعطَ معدّلٌ صريح (المعادلة الرسميّة لا تُطبَّق على معدّل صفر؛ والقديم كان يحسب معدّلاً من المبلغ فيخالف المبلغَ بالتقريب).

**الإشعار الدائن/المدين:** الحقل الرسميّ `references` = مصفوفة نصوص (uuid الفواتير الأصليّة) — من صفحتَي credit-note-v1-0 وdebit-note-v1-0. إلزاميٌّ لـ`c`/`d` (`references_required`) ومحظورٌ للفاتورة (`references_not_allowed`). العامل يضع uuid الأصل في `originalInvoiceId` (الحقل الوحيد الذي ينقله الغلاف) والمحوِّل يحوّله إلى `references`.

**رفضٌ صريحٌ برمزٍ ثابت:** `unsupported_item_type` (GS1/EGS فقط) · `issuer_branch_required` · `issuer_address_incomplete` · `issuer_incomplete` · `receiver_is_issuer` · `activity_code_required` · `quantity_invalid` · `discount_invalid` · `tax_type_duplicate` · `tax_type_invalid` · `tax_fixed_amount_required` · `foreign_currency_incomplete` · `lines_required` · `document_version_unsupported` · `unsupported_document_type` (التصدير `EX` والإيصال `R` كانا يُحوَّلان بصمتٍ إلى فاتورة).

**أسماء الحقول — خلافٌ في المصدر الرسميّ نفسه وقرارٌ بدليل:** جدول صفحة Invoice v1.0 يكتب `internalId` و`branchId` و`type` (للتوقيع)، بينما **الأمثلة الرسميّة** (`one-doc.json` و`one-doc-I.json` ومجموعة Postman R3.0 التي تقول صفحة التسلسل إنها المرجع الأحدث للبنية) تكتب `internalID` و`branchID` و`signatureType`. اعتُمد **تهجئة الأمثلة** (مثبَتةٌ مما تنتجه أدوات المصلحة) — وهي لا تؤثّر في التوقيع لأنّ التسلسل يحوّل الأسماء إلى حروفٍ كبيرة، وتغييرها سطرٌ واحد في البنّاء (`internalID` · `branchID`) و`eta_signer.dart` (`signatureType`). **[يُؤكَّد على preprod في الدفعة ب].** كذلك `documentType` بحروفٍ صغيرة (`i`/`c`/`d`) كما في الصفحات، والأمثلة القديمة تكتبها كبيرةً (`I`).

**رمز الضريبة الفرعي:** جدول `/codes/tax-types/` يقول `V009` = «سلع عامة» (T1) و`V001` = تصدير و`V003` = معفى. فـ`V009` الذي نستعمله هو الصحيح؛ و`V001` في Excel_ERP خطأ (يجيب س-6 جزئياً — يبقى للمحاسب تأكيد رسميّ).

**الدعم:** عدّة ضرائب لكل سطر (T1..T20 بمعادلاتها)، عملة أجنبيّة (`amountSold` + `currencyExchangeRate` ⇒ `amountEGP` بخمس خانات)، `extraDiscount`، مستلم `B`/`P`/`F`. **غير مدعوم عمداً:** `valueDifference` (صفر دائماً) · التصدير · توقيع `S`.

## 2. البند (2): `EtaCanonicalSerializer` والاختبارات الذهبيّة

- `eta_canonical_serializer.dart` (4.8KB): الخوارزميّة حرفيّاً — أسماء الحقول بحروفٍ كبيرة بلا ثقافة، تنصيصٌ للأسماء والقيم البسيطة، القيم كما هي (`10.50` لا `10.5`)، **اسم المصفوفة مرّةً ثمّ قبل كلّ عنصر**، بلا ترتيب، جذرُ المستند لا مصفوفة `documents`، و`signatures` تُستثنى من الجذر. الناتج UTF-8.
- `eta_json.dart` (5.7KB): قارئ/كاتب JSON **يحفظ نصَّ الأرقام الحرفيّ** (`jsonDecode` يفقده). **النصُّ الموقَّع هو النصُّ المُرسَل نفسُه** (شجرةٌ واحدة تُسلسَل وتُكتب).
- المراجع في `test/fixtures/eta/` مع README فيه رابط كلٍّ منها: `one-doc.json` · `one-doc-serialized.json.txt` · `one-doc-I.json` (الـ`.json` طُبِّع CRLF→LF فقط).
- **النتائج (`eta_canonical_serializer_golden_test.dart`: 19 اختباراً ناجحاً):**
  - بايتات المسلسَل = بايتات `one-doc-serialized.json.txt` الرسميّ (5752 بايتاً، `orderedEquals`).
  - SHA-256 = `d43fae25b02b7e466fa5aa39e5fa45c7d92661e5b0a0e7964e04783bff3c2651` (محسوبٌ خارج الكود بـ`Get-FileHash`).
  - `one-doc-I.json` (الموقَّع) يُسلسَل إلى النصّ نفسه ⇒ `signatures` لا تدخل التوقيع.
  - **اكتشاف:** داخل CMS الرسميّ في `one-doc-I.json` سمة `messageDigest` (OID `1.2.840.113549.1.9.4`) بالبايتات `0420 d43fae25…` — أي أنّ المصلحة وقّعت **SHA-256 للنصّ المسلسَل بالضبط**. اختبارٌ بايتيٌّ يثبت ذلك دون مكتبة CMS.
  - قراءة ثمّ كتابة ثمّ قراءة تحفظ التسلسل؛ قواعد المصفوفة/الكائن/UTF-8 العربيّ/رفض `double`.
- **الحدّ:** مثال المصلحة قديمٌ (v0.9 و`GPC` وضرائب T1..T20 غير متّسقة حسابياً) فلا يمكن تمثيله بمدخلات البنّاء (يرفض GPC عمداً)؛ لذلك اختُبر **المُسلسِل وحده** على المثال، وبُنّاؤنا على مستندات من تأليفي (`eta_document_builder_test.dart`) تثبت البنية والمعادلات وأنّ `serialize(tree) == serialize(parse(encode(tree)))`. **لا أدّعي مطابقة بايتيّةً للبنّاء مع مثال رسميّ**.
- **غير مثبَت:** تسلسل نصٍّ فيه `"` أو `\` أو محارف غير ASCII: الأمثلة الرسميّة ASCII صرف؛ المُسلسِل يأخذ **القيمة المفكوكة** (decoded) — ما تقوله الصفحة «بلا معالجة» مُبهمٌ هنا. يُختبَر على preprod بمستندٍ عربيّ في الدفعة ب (مرجعُه: كاتبُ المصلحة .NET).

## 3. البند (3): `EtaSigner`

- `eta_signer.dart` (4.9KB): `abstract interface class EtaSigner { Future<String> signCanonical(Uint8List canonicalUtf8Bytes); }` → Base64 لـCAdES-BES. تأخذ **بايتات** التسلسل لا الهشّ (الصفحة تنبّه إلى أنّ تنفيذاتٍ كـ`SignedCms` تهشّر وتوقّع معاً، وإثباتُ CMS الرسميّ أنّ messageDigest = SHA-256 للبايتات يوافق هذا التصميم).
- `signEtaDocument(tree, signer)`: يوقّع ويُرجع **نسخةً** فيها `signatures:[{signatureType:'I', value}]`؛ بلا مُوقِّع ⇒ `EtaSigningException('signer_not_configured')`؛ استثناء المُوقِّع ⇒ `signing_failed` **برمز نوع الاستثناء فقط** (نصُّه قد يحمل سراً — مقيس: `PIN=1234` لا يظهر).
- `FakeEtaSigner` في `test/helpers/fake_eta_signer.dart` (لا يُستورَد من `lib`): يحفظ ما وُقِّع ويُرجع Base64 لـ`FAKE-CADES-BES:<sha256>`.
- **التوصيل:** `EtaService(signer:)` · `EInvoiceServiceWrapper.configure(etaSigner:)`. الترتيب: **بناء ⇒ توقيع ⇒ ثمّ المصادقة والشبكة** — فبلا مُوقِّع لا طلبَ HTTP إطلاقاً (مقيس: `requests` فارغة). 1.0 توقيعٌ إلزاميّ؛ 0.9 بلا توقيع (preprod فقط). العامل `forServer` لا يمرّر مُوقِّعاً الآن (الدفعة ب) فمستند 1.0 يفشل بـ`signer_not_configured` ويُسجَّل على صفّ التقديم برسالةٍ تبدأ بالرمز.

## 4. البند (4): تصحيح البروتوكول

| الموضوع | ما تغيّر |
|---|---|
| نسخة المستند | الافتراضيّ `1.0` (`EtaConfig` والبنّاء والـ3 قيم افتراضيّة لـ`saveEInvoiceConfig`: DAO بتغيير حرفٍ بنفس الطول، المستودع، الواجهة المجرّدة). `0.9` خيارٌ صريحٌ لتجارب **preprod** فقط لأنّ الدليل يقول «بنية v1.0 نفسها مع تعطيل التحقّق من التوقيع»؛ **تُرفَض على الإنتاج** (`document_version_not_allowed_in_production`) حتى يحسم س-2. العامل كان **يُسقط** النسخة والفرع والترميز المحفوظة فصار يمرّرها. |
| `itemType` | GS1/EGS فقط: يُرفَض في **البنّاء** (حمولة GPC) وفي **الإعداد** (`EtaConfig.configProblem` ⇒ `unsupported_item_type`). **جرد أماكن GPC:** `e_invoicing_dao.dart:733-735` (يُصدر GPC حين الترميز GPC — تُرك ليفشل بوضوح) · `eta_service.dart` (حُذف) · `e_invoice_service_wrapper.dart` (تعليق/افتراضيّ `EGS`) · `e_invoicing_tables.dart:23` (تعليق عمود Drift — لا يُلمَس) · **واجهة `e_invoicing_picpos_screen.dart:1883-1884` تعرض GPC في قائمة (خارج الدفعة، DEFECT-258)**. |
| الاستجابة | `eta_response_parser.dart` (3.5KB): `submissionUUID` (و`submissionId` القديم للقراءة فقط، والجديد يغلب) · `acceptedDocuments{uuid,longId,internalId}` · `rejectedDocuments{internalId,error{code,message,target,details[]}}` ⇒ سببٌ مقروء (`code: message (target)` + التفاصيل) يصل `errorMessage` للمستخدم (كان يبقى في `rawResponse`). والشكل النصّيّ القديم للخطأ مقبول. |
| حالة الأحرف | `etaStatusIs` (غير حسّاسة) تُستعمل في خطوات التحقّق (كانت `!= 'Valid'` فتُعدّ `valid` الصغيرة خطأً). الغلاف و`canonicalEInvoiceStatus` كانا غير حسّاسَين أصلاً. |
| الإعدادات | المُصدِر: الاسم من `company_name` القائم، والعنوان المنظَّم من **مفاتيح جديدة** `eta_issuer_governate/_region_city/_street/_building_number/_postal_code` (`lib/core/config/eta_issuer_settings.dart`) مسجَّلة في `kEInvoiceControlSettingKeys` بنمط مفاتيح الفوترة (تُكتب محلياً ولا تصعد عبر API)، و`branchId` من `EInvoiceConfigs`. **لا عمود ولا جدول.** لا واجهة لكتابتها بعد: غيابها يُفشل البناء بـ`issuer_address_incomplete`. |
| الإشعار الدائن | العامل يمرّر uuid الأصل. مسار `EInvoiceAutoSubmitter.submitCreditNote` القديم (بلا أصل) صار يفشل صراحةً بـ`references_required` بدل إرسال إشعارٍ بلا مرجع. |

**ما لم يُعالَج ولماذا (سُجِّل في `defects_register.md` 258-260):**
- مسار `/api/v1` تُرك: مجموعة Postman الرسميّة تستعمل `/api/v1/documentsubmissions` أيضاً (الصفحة تذكر `/api/v1.0/`) — لا دليل على خطأ.
- بلا معالجة: إعادة دخول بعد 401 · 429/`Retry-After`/503/422 · مهلة HTTP · `/details` بدل `/raw` · أكواد خطأ الإلغاء · مهلة الإلغاء · إعادة التقاط صفوف `pending` (دراسة §2 بنود 1·10·22·23·25·26) — تحتاج بوّابة حقيقية.
- فجوات الحمولة: مبلغ الضريبة المحفوظ يسقط في `UnifiedLineItem.toMap` (يُعاد حسابه من `net × rate`) · خصم الفاتورة الكلّي `sale.discount` لا يصل (`extraDiscountAmount=0`) · عنوان المستلم نصٌّ واحدٌ يُرسَل شارعاً · الوحدة `EA` ثابتة · الكود البديل `EG-{reg}-{code}` غير مسجَّل · مستلمٌ مجهول (بيع نقديّ بلا رقم) يُحذف `receiver` كلُّه **[لم يُؤكَّد]** أنّ البوّابة تقبله — لا حدّ 150,000 ولا تحقّق من 14 رقماً (علامة **[لم يُؤكَّد رسمياً]** في المحوّل: ذو الـ14 رقماً يُعدّ `P`).
- وقتٌ في المستقبل: لا يُتحقَّق من أنّ `dateTimeIssued` ليس في المستقبل (يتطلّب ساعة محقونة وسياسة انحراف).

## 5. البند (5): `providerServiceConformant`

`kEgyptProfile.providerServiceConformant = false` مع تعليق: لماذا (لا توقيع حقيقيّ ولا اتصال preprod، وكل اختبارات مصر على خادم وهميّ) ومتى تعود `true` (بعد الدفعتين ب وج **و**دليلٍ ماديّ محفوظ بأنّ مستنداً من كلّ نوع بلغ `valid` على preprod).

**كل تعديل على اختبارٍ قائم (سطرٌ وسببه؛ لم يُضعَف تأكيد):**

| الملف | التعديل | السبب |
|---|---|---|
| `test/unit/einvoice_country_profile_test.dart` | ثابت `_egConformantForTest` يُحقَن في اختبارات «الإرسال مسموح» و«بلا تاريخ بدء» و«بلا صفّ إعداد»؛ إضافة تأكيد `kEgyptProfile.providerServiceConformant == false`؛ **اختبارٌ جديدٌ يثبت إنتاج مصر `canTransmit=false` بسبب `serviceNotConformant`** مع المفتاح والإعداد والتاريخ مفعّلةً | هذه الاختبارات تقيس أسباب الحكم بعد عتبة المطابقة |
| `test/unit/einvoice_master_switch_test.dart` | `gate.canTransmit` لتفعيل مصر: `isTrue` ⇒ `isFalse` + السبب `serviceNotConformant` | التفعيل يفتح الشروط لا الإرسال الآن |
| `test/integration/einvoice_end_to_end_test.dart` | `canTransmit` المحقون في المُرسِل = حكمٌ اختباريّ صريح (`testVerdict`: المفتاح مفعَّل + `effective` + تاريخ البدء)، ويُمرَّر `verdictOverride` لحالَتَي قراءة الرمز؛ مُصدِرٌ كاملٌ ومُوقِّعٌ وهميٌّ؛ المحاكي يردّ `submissionUUID`؛ **اختبارٌ جديدٌ** يثبت `canTransmit=false` للإنتاج بنفس الإعدادات | مستند 1.0 يلزمه مُصدِر ومُوقِّع؛ والعلامة صارت false |
| `test/data/services/receipt_qr_resolver_test.dart` | `testVerdict` (= `einvoiceEffective` الحقيقيّ بملف مصر «مطابَق») يُمرَّر `verdictOverride` في `resolve()` و`resolveProforma()`؛ اختبارٌ جديدٌ لحكم الإنتاج: كل شيء مفعَّل ولا رمز ضريبيّ (يطبع الرمز البديل الموسوم) | القارئ يحكم من الإعدادات فقط، ولا بديل غير الحقن |
| `lib/data/services/receipt_qr_resolver.dart` | معامل اختياريّ `@visibleForTesting verdictOverride` (الافتراضيّ `null` = حكم الإنتاج؛ لا يتغيّر المنادون) | لازمٌ لما سبق |
| `test/unit/einvoice_transmit_gate_test.dart` | `EtaConfig` بمُصدِرٍ كامل + `etaSigner` وهميّ؛ فاتورة الغلاف بسطرٍ واحد (كانت `items: []`) | v1.0 ترفض مستنداً بلا سطر/مُصدِر/توقيع |
| `test/integration/tax_exempt_item_b3_test.dart` | `EtaConfig` بمُصدِرٍ ونشاط وفرع + مُوقِّع وهميّ | المقصود (V003 لا صفريّ النسبة) كما هو |
| `test/unit/eta_content_length_utf8_test.dart` | مُصدِر ومُوقِّع وهميّ وبنودٌ كاملة | المقصود (Content-Length بالبايت العربيّ) كما هو |

## 6. البند (6): الاختبارات والتحقّق

**جديدة:** `test/unit/eta_canonical_serializer_golden_test.dart` (19) · `eta_document_builder_test.dart` · `eta_service_protocol_test.dart` (الاثنان معاً 47 عند آخر تشغيل) · `test/helpers/fake_eta_signer.dart` · `test/fixtures/eta/` (3 مراجع + README).

**الأوامر ونتائجها الفعليّة** (من `D:\PICPOS-lanes\eta-a`):

| الأمر | النتيجة |
|---|---|
| `dart analyze lib` | 0 أخطاء (3 info قديمة، لا شيء في ملفاتي) |
| `dart analyze test` | 0 أخطاء (336 info/warning قديمة؛ لا شيء في ملفاتي) |
| 48 ملف اختبار يذكر `einvoice`/`eta_`/`e_invoic`/`country_profile`/`EInvoiceGate`/`EtaService`/`EtaConfig`/`kEgyptProfile`/`readEInvoiceGate`/`EInvoiceSubmissionWorker`/`EInvoiceServiceWrapper` أو `receipt_qr`/`edition_config` (القائمة في `D:\qa\logs\eta_a_testlist.txt`): `flutter_serial.ps1 → with_sqlcipher.ps1 flutter test <48 ملفاً> --no-pub --timeout=3m` | **487 ناجحاً، exit 0** (الجولة الأولى كشفت 10 فاشلة بسبب العلامة/المُصدِر وعُدّلت كما في §5) |
| `tool\qa\run_full_gate.ps1 -Target test/structural` | **+1110 ~7 exit 0** (يشمل سقف الحجم) |
| بعد آخر تعديل (اختبار الذهبي): `flutter test test/unit/eta_canonical_serializer_golden_test.dart` | 19 ناجحاً |
| `verify_delivery.ps1 -Fix` (آخر تشغيل بعد كل التعديلات) | `FAIL=0 WARN=0` exit 0 |

**Mutation** (نسخة بايت من الملف المُصلَح، تعديلٌ مؤقّت، تشغيل، استرجاع، **تطابق SHA-256 مؤكَّد بعد كلٍّ**؛ السجلات `D:\qa\logs\eta_a_mut_*.log`):

| # | التعديل | النتيجة |
|---|---|---|
| M1 | `country_profile.dart` إلى HEAD (`conformant=true`) | 3 فاشلة (country_profile + master_switch) |
| M2 | البنّاء: `total: sales` (كود اليوم) | 8 فاشلة |
| M3 | البنّاء: السماح بـGPC | 2 فاشلة |
| M4 | المُسلسِل: حذف بادئة عناصر المصفوفة | 6 فاشلة (الذهبيّ) |
| M5 | المحلّل: قراءة `submissionId` فقط | 3 فاشلة |
| M6 | الخدمة: تجاوز التوقيع | 4 فاشلة |
| M7 | مقارنة الحالة حسّاسة لحالة الأحرف | 2 فاشلة |

**لم يُشغَّل:** `test/integration_pg/pg_einvoice_sweeper_pg_test.dart` (تحتاج PG — حسب التعليمات) · `test/` كاملاً (القائد) · أيّ اختبار على بوّابة ETA حقيقية (لا اتصال).

**ملاحظة تشغيليّة صادقة:** (1) انتظرتُ القفل المشترك **4,970 ثانية** (بوّابة جلسةٍ أخرى) قبل أوّل تشغيل. (2) شجرتي بلا `build\windows\...\sqlite3.dll` ففشل `run_full_gate.ps1` أوّل مرّة بـ«SQLCipher DLL not found»؛ ضبطتُ `PICPOS_SQLCIPHER_DLL` على DLL **قراءةً فقط** من شجرة `D:\PICPOS-lanes\einv-profile` (لم أدخل `D:\PICPOS-ERP` ولم أكتب في أيّ شجرة غير شجرتي). (3) ملفات الاختبار الـ48 شُغِّلت **في أمرٍ واحدٍ** عبر `flutter_serial.ps1` + `with_sqlcipher.ps1` (نفس آلية البوّابة وبنفس القفل) لا بنداءِ `run_full_gate.ps1 -Target` لكلّ ملف على حدة؛ و`test/structural` فقط عبر `run_full_gate.ps1`. (4) تعديلُ نهايات الأسطر اللاحق لـ3 ملفات (`verify_delivery -Fix`) جرى بعد تشغيلها — LF فقط، بلا أثر دلاليّ.

## 7. توصية الدفعة ب: التوقيع بـUSB token على المضيف المحلّيّ

**ما يطلبه الدليل بالبايت** (من `parsed-cades-bes.txt` الرسميّ وتحليل CMS داخل `one-doc-I.json`):
- `ContentInfo{signedData}` · `SignedData` **version 3** · digestAlgorithms = SHA-256 · **encapContentInfo بنوع `digestedData` (1.2.840.113549.1.7.5) وبلا محتوى** (توقيعٌ منفصل).
- شهادة المُوقِّع مضمَّنة (X.509 · RSA 2048 · `sha256WithRSAEncryption`) وموضوعها يحمل **`2.5.4.97` = `VATEG-<رقم التسجيل>`** (organizationIdentifier) — فتطابق الشهادة رقمَ تسجيل المُصدِر (قاعدة التحقّق الرسميّة).
- `signerInfo` version 1 · `issuerAndSerialNumber` · digest SHA-256 · **signedAttrs بالأربع**: `contentType` (= digestedData) و`signingTime` (UTCTime) و`messageDigest` (= **SHA-256 لبايتات التسلسل القانوني** — أثبتُّه بالبايت) و`signingCertificateV2` (1.2.840.113549.1.9.16.2.47: SHA-256 للشهادة + issuerSerial) · خوارزمية التوقيع `rsaEncryption` · ثمّ التوقيع (256 بايتاً).
- فالمطلوب CAdES-BES حقيقيّ بسمات موقَّعة؛ **لا يكفي RSA خام ولا CMS بلا `signingCertificateV2`**.

**الخيار الموصى به: PKCS#11 عبر `dart:ffi` على المكتبة التي يوفّرها مُصنّع الـtoken** (مثلاً `eTPKCS11.dll` لـSafeNet/Thales eToken أو `idprimepkcs11.dll` لـIDPrime — **يجب تأكيد طراز الـtoken والجهة المُصدِرة (س-3)** لأنّ الشهادات المصريّة الشائعة (مثل Egypt Trust) تُسلَّم على tokens متعدّدة). الأسباب: (أ) مستقلٌّ عن مخزن شهادات ويندوز ولا يطلب نافذة PIN من الـCSP (وهي مشكلةٌ في عاملٍ بلا واجهة)، (ب) يعمل على ويندوز ولينكس إن انتقل المضيف، (ج) PIN يُمرَّر لـ`C_Login` بايتاتٍ في الذاكرة. **بديلٌ احتياطيّ: CNG/CAPI** (`NCryptOpenStorageProvider` للـminidriver + `NCryptSignHash`، أو `CryptSignMessage` مع `rgAuthAttr`) إن لم يتوفّر PKCS#11 لطراز الـtoken، وعيبه ويندوز فقط واعتماده على تسجيل الـminidriver وعلى سلوك نافذة PIN (يُعالَج بـ`NCRYPT_PIN_PROPERTY`/`PP_SIGNATURE_PIN` في الذاكرة).

**التصميم (`Pkcs11TokenSigner implements EtaSigner`):**
1. مكتبة PKCS#11 تُحمَّل مسارها من إعدادٍ (مسارٌ لا سرّ)؛ استدعاءات `C_Initialize` · `C_GetSlotList(tokenPresent)` · `C_OpenSession(CKF_SERIAL_SESSION)` · `C_Login(CKU_USER, pin)` · `C_FindObjects` (الشهادة `CKA_CLASS=CKO_CERTIFICATE` ثمّ المفتاح الخاصّ بنفس `CKA_ID`) · `C_GetAttributeValue(CKA_VALUE)` للشهادة · **`C_SignInit(CKM_SHA256_RSA_PKCS)`+`C_Sign`** على DER للـsignedAttrs (الـtoken يهشّر ويوقّع؛ لا نحتاج DigestInfo يدويّاً).
2. **بناء CMS بـDER يدويّاً في Dart** (≈300 سطراً، بلا اعتمادية native): ترميز `signedAttrs` ثمّ **توقيع نسخةٍ بوسم SET (`0x31`) وإدراجها بوسم `[0]` (`0xA0`)** — الفخّ التقليديّ الوحيد — ثمّ `SignerInfo` و`SignedData` و`ContentInfo`. اقتراح اعتماديّة `asn1lib` (Dart خالص) إن قرّرتم؛ وإلّا مرمِّز DER صغيرٌ مكتوبٌ يدوياً. **لا أيّ اعتمادية native**.
3. التحقّق الذاتيّ قبل الإرسال: فكّ بنية الـCMS الناتج ومطابقتها للمثال الرسميّ (نفس الحقول والترتيب) + `messageDigest == sha256(canonical)` + شهادة المُوقِّع تحمل `VATEG-<registrationNumber>` + صالحة الآن + أنّ التوقيع يُتحقَّق بمفتاح الشهادة العموميّ (RSA-PKCS1v15 على DER الـsignedAttrs).
4. **الرقم السريّ في الذاكرة فقط:** يُدخَل عند إقلاع الخادم (موجِّه محلّيّ لمدير النظام أو نافذة على المضيف) ويُحفَظ **`Uint8List` لا `String`** ويُصفَّر فور `C_Login`؛ ليس في `settings` ولا `e_invoice_configs` ولا متغيّرات البيئة ولا السجلات ولا رسائل الخطأ (القاعدة مفروضة بالفعل: `signing_failed` لا يحمل نصّ الاستثناء). الجلسة تبقى مفتوحة (تسجيل الدخول يدوم بدوامها)؛ عند `CKR_DEVICE_REMOVED`/`CKR_SESSION_HANDLE_INVALID`/`CKR_USER_NOT_LOGGED_IN` تُغلَق الجلسة ويُصبح المُوقِّع في حالة `signer_unavailable` (لا انهيار)، وتُطلَب إعادة الإدخال. **لا إعادة محاولة آليّة للـPIN** (تُقفل البطاقة بعد 3-15 خطأً بحسب الطراز).
5. وصف الشهادة فقط في الإعدادات (البصمة · المُصدِر · الانتهاء · مسار المكتبة) + تنبيه قبل الانتهاء؛ لا مفتاحٌ ولا PIN.
6. التزامن: `C_Sign` على session واحدة **تسلسليّاً** (قفل داخل المُوقِّع)؛ العامل يرسل 25 مستنداً بالدورة فالتوقيعُ ~25 عمليّة token (كلّ ~0.1-0.5 ث).
7. خطّة اختبار الدفعة ب: مستند تجريبيّ يُوقَّع بشهادةٍ تجريبيّة ويُرسَل لـpreprod حتى `valid`؛ ومعه تُحسَم نقاط **[يُؤكَّد]**: تهجئة `signatureType` و`internalID`/`branchID` والتسلسل مع النصوص العربيّة/الاقتباس، وحجم الدفعة، وسلوك الأرقام `0` مقابل `0.0`.

## 8. ما لم يتحقّق

- لا توقيعَ CAdES-BES حقيقيّ (الدفعة ب) ولا اتصال preprod: **لا أدّعي أنّ أيّ مستندٍ مقبولٌ من المصلحة**.
- مطابقة البنّاء بايتيّاً مع مثال رسميّ غير ممكنة (المثال قديم) — المثبَت: المُسلسِل بالبايت، والبنية والمعادلات بالاختبار.
- ملاحظاتُ **[لم يُؤكَّد]**: قاعدة التقريب، تهجئة الحقول، تسلسل النصوص ذات `"`/غير-ASCII، حدّ 150,000 والرقم القوميّ 14 خانة وبادئة `EG-`، قبول مستلمٍ مجهول.
- واجهة GPC (DEFECT-258) وفجوات الحمولة (259) وبروتوكولٌ لاحقٌ (260) مفتوحة.
