# دراسة تطابق فوترة مصر (ETA) قبل بناء مسارها

> المنفِّذ: Avalon · تحليل قراءة فقط (لم يُعدَّل كود ولم يُشغَّل بناء ولا اختبار ولا قاعدة) · 8-12

## 0. المنهج والمصادر

**الخلاصة في خمسة أسطر:**
1. مسار مصر في نظامنا **لا يوقّع المستندات إطلاقاً**، ويرسل `documentTypeVersion = 0.9` دائماً، وعنوان المُصدِر واسمه فارغان. لن تقبل البوابة مستنداً بصيغة v1.0، ولا يُرجَّح أن يصل مستند v0.9 إلى حالة `valid`.
2. علامة `providerServiceConformant: true` لمصر **ليست دليل اتصال حقيقي**. التعليق بجانبها يقرّ بأن أحداً لم يدقّق الخدمة، وكل الاختبارات تستعمل خادماً وهمياً. **التوصية: `false`** إلى أن يصل مستند واحد إلى حالة `valid` على بيئة preprod.
3. لم أجد في Excel_ERP **أي أثر مادي محفوظ** لإرسال ناجح. توجد قرائن قوية على اتصال حقيقي بـpreprod أعادت فيه البوابة أكواد رفض. والدليل الرسمي يجعل نجاح v0.9 بلا توقيع ممكناً. أما v1.0 فتوقيعها RSA خام فوق JSON مرتَّب، وهذا يخالف CAdES-BES والتسلسل الرسمي، فالأرجح أن «نجاحها» كان استلاماً (`Submitted`) لا قبولاً (`valid`).
4. مواصفة Excel نفسها **مخالفة للدليل الرسمي** في التوقيع والتسلسل. هي مرجع لأسماء الحقول ومسار العمل، ولا تصلح مرجعاً للتوقيع.
5. البناء عند ظهور عميل يتم على ثلاث دفعات (أ، ب، ج) تقديرها **12 إلى 24 جلسة**. الدفعة أ تُبنى اليوم دون أي بيانات من المالك. التوقيع يكون **على المضيف المحلي الذي يشغّل عامل الإرسال**، والشهادة وكلمتها خارج الإعدادات الصريحة.

**المصادر ومراتبها:**
- **الدليل الرسمي:** موقع المصلحة `sdk.invoicing.eta.gov.eg`. قرأت صفحاته في 8-12 بوصفها بيانات خارجية: [Invoice v1.0](https://sdk.invoicing.eta.gov.eg/documents/invoice-v1-0/)، [Types](https://sdk.invoicing.eta.gov.eg/types/)، [Signature Creation](https://sdk.invoicing.eta.gov.eg/signature-creation/)، [Serialization](https://sdk.invoicing.eta.gov.eg/document-serialization-approach/)، [Getting started](https://sdk.invoicing.eta.gov.eg/start/)، [Login](https://sdk.invoicing.eta.gov.eg/api/01-login-as-taxpayer-system/)، [Submit Documents](https://sdk.invoicing.eta.gov.eg/einvoicingapi/01-submit-documents/)، [Get Document Details](https://sdk.invoicing.eta.gov.eg/einvoicingapi/11-get-document-details/)، [Cancel Document](https://sdk.invoicing.eta.gov.eg/einvoicingapi/02-cancel-document/)، [API Governance](https://sdk.invoicing.eta.gov.eg/apigovernance/)، [eReceipt API](https://sdk.invoicing.eta.gov.eg/ereceiptapi/)، [Authenticate POS](https://sdk.invoicing.eta.gov.eg/ereceiptapi/01-authenticate-pos/)، [Submit Receipt](https://sdk.invoicing.eta.gov.eg/ereceiptapi/02-submit-receipt/)، [Receipt v1.2](https://sdk.invoicing.eta.gov.eg/documents/receipt-v1-2/)، [Toolkit](https://sdk.invoicing.eta.gov.eg/toolkit/home/). **حين يختلف الدليل الرسمي ومواصفة Excel يُقدَّم الدليل الرسمي.**
- **مواصفة Excel_ERP:** المجلد `D:\Excel_ERP\specs\010-eta-integration\`. حالتها **Draft** بتاريخ 2026-05-08 ([spec.md:4-5](<D:/Excel_ERP/specs/010-eta-integration/spec.md#L4-L5>)) لا «مجمّدة»، وكل مهامها معلَّمة منجزة.
- **كود Excel_ERP:** [eta_service.py](<D:/Excel_ERP/app/services/eta_service.py>) و[eta_certificate_service.py](<D:/Excel_ERP/app/services/eta_certificate_service.py>) و[diagnose_eta.py](<D:/Excel_ERP/scripts/diagnose_eta.py>) وسجل git النصي [.git/logs/HEAD](<D:/Excel_ERP/.git/logs/HEAD>).
- **كودنا:** [eta_service.dart](lib/services/e_invoicing/eta_service.dart)، [e_invoicing_dao.dart](lib/data/database/daos/e_invoicing_dao.dart)، [e_invoice_service_wrapper.dart](lib/services/e_invoicing/e_invoice_service_wrapper.dart)، [e_invoice_submission_worker.dart](lib/services/e_invoicing/e_invoice_submission_worker.dart)، [e_invoice_auto_submitter.dart](lib/services/e_invoicing/e_invoice_auto_submitter.dart)، [country_profile.dart](lib/core/config/country_profile.dart)، [einvoice_exempt_codes.dart](lib/core/tax/einvoice_exempt_codes.dart)، [einvoice_end_to_end_test.dart](test/integration/einvoice_end_to_end_test.dart)، [eta_content_length_utf8_test.dart](test/unit/eta_content_length_utf8_test.dart).
- **الخطة السابقة:** [eta-integration-plan.md](<D:/qa/inv-lib-head-5258cc89/docs/integration/eta-integration-plan.md>). تحققت من ادعاءاتها ولم أعتمدها.
- **قرارات ملزمة:** [README_owner_clarification.md](<D:/qa/restaurant_design/README_owner_clarification.md>)، ومنها قسم «فحص جاهزية مسار مصر/ETA (8-12)» في الأسطر :179-188. ملفات `.txt` في `D:\qa\replies_06_12\` و`D:\qa\replies_08_12\` لا تحوي أي قرار يخص ETA أو الشهادة.
- **مدخلات القائد 8-12 بلسان المالك:** نجح الإرسال من Excel_ERP بالنسختين v0.9 وv1.0، والعميل المتوقع **تجزئة وشركات معاً**، فالإيصال الإلكتروني داخل النطاق.

**الوسوم:** [قرأت] = فتحت الملف أو الصفحة بنفسي. [استنتاج] = حكم مبني على أدلة مذكورة. [افتراض] = معرفة عامة غير موثقة هنا. [لم أتحقق] = مذكور في القسم 7.

## 1. ما الذي نجح فعلاً مع ETA في Excel_ERP؟

### 1-أ. الأثر المادي: لا يوجد

| ما بحثت عنه | النتيجة |
|---|---|
| سجلات التشغيل | السجل الوحيد هو `D:\Excel_ERP\logs\app.log`، ولا يذكر eta ولا submission ولا `acceptedDocuments` ولا `longId`. |
| استجابات محفوظة (`submissionId`، `submissionUUID`، `longId`) | كل ما وُجد قيم وهمية في المواصفة، مثل [research.md:286-287](<D:/Excel_ERP/specs/010-eta-integration/research.md#L286-L287>) (`sub-123`)، أو في مُحاكي الاختبارات [conftest.py:383-425](<D:/Excel_ERP/tests/conftest.py#L383-L425>). |
| شهادة PFX مضافة | مجلد التطوير `.local\certs` غير موجود، وكذلك `C:\Users\Dell\AppData\Local\DafaterERP`. المساران معرَّفان في `app/core/paths.py:50,58`. |
| لقطات شاشة | لا صورة يدل اسمها على ETA. الصورتان الوحيدتان في `uploads\` تصميمان تسويقيان لا أثر للبوابة فيهما. |
| قاعدة البيانات | Excel_ERP يستعمل PostgreSQL `dafater_dev` (`.env:2`). **لم أستعلمها**، فالتشغيل ممنوع. هي **المكان الوحيد** الذي يحسم السؤال (السؤال س-1 في القسم 6). |
| الاختبارات | كلها تمر عبر مكتبة المحاكاة `responses`، فلا يخرج أي طلب شبكي حقيقي ([conftest.py:384-389](<D:/Excel_ERP/tests/conftest.py#L384-L389>)). المواصفة تشترط ذلك صراحة: SC-008 «0 network calls فعلية» ([spec.md:170](<D:/Excel_ERP/specs/010-eta-integration/spec.md#L170>)). |
| أداة التشخيص | [diagnose_eta.py](<D:/Excel_ERP/scripts/diagnose_eta.py>) تفحص DNS وTLS وتطلب رمز الدخول من preprod فقط. **لا ترسل مستنداً ولا تحفظ شيئاً.** |

### 1-ب. القرائن: اتصال حقيقي بـpreprod وأكواد رفض حقيقية [استنتاج]

- **ستة commits متتالية** في 2026-05-08 بين 16:49 و17:38، بعد دمج الميزة بساعات، يبدو كل منها استجابة لرفض محدد من البوابة ([.git/logs/HEAD:104-109](<D:/Excel_ERP/.git/logs/HEAD#L104-L109>)):
  - «better failure diagnostics + Decimal-clean payload»
  - «standalone connectivity diagnostic script»
  - «structured issuer address + ETA-conformant timestamp»
  - «strip dashes from issuer.id + add branchId»
  - «map unit symbols to GS1 Measure Codes»
- **الكود يستشهد بأكواد رفض لا يعرفها إلا من تلقّاها:**
  - CF342: البوابة ترفض رقم التسجيل إذا احتوى شرطات ([eta_service.py:409](<D:/Excel_ERP/app/services/eta_service.py#L409>)).
  - CF317/CF330: البوابة تطلب رمز الفرع ([:428](<D:/Excel_ERP/app/services/eta_service.py#L428>)).
  - CV302: البوابة ترفض وحدة قياس خارج قائمة GS1 ([:193](<D:/Excel_ERP/app/services/eta_service.py#L193>)).
- **ماذا تعني هذه القرائن:** رمز الدخول صدر فعلاً، والمستندات بلغت التحقق الآلي في البوابة وعادت بأخطاء بنية، وأُصلحت. **لا قرينة على أن مستنداً وصل بعدها إلى `valid`.** كل ما سبق يقع على preprod: البيئة الافتراضية preprod ([eta_service.py:871](<D:/Excel_ERP/app/services/eta_service.py#L871>))، وأي قيمة غير معروفة تعود إليها ([:339](<D:/Excel_ERP/app/services/eta_service.py#L339>)). **لا قرينة على الإنتاج.**

### 1-ج. أي نسخة وُقِّعت وأيها لا [قرأت]

| النسخة | ما يفعله كود Excel | ما يقوله الدليل الرسمي | الحكم على «النجاح» |
|---|---|---|---|
| **v0.9** | لا يوقّع ([eta_service.py:583-586](<D:/Excel_ERP/app/services/eta_service.py#L583-L586)، [:808](<D:/Excel_ERP/app/services/eta_service.py#L808>)). | بنيتها مطابقة لـv1.0، و«**الفرق الوحيد أن التحقق من التوقيع معطّل**» ([Types](https://sdk.invoicing.eta.gov.eg/types/)). | **نجاح ممكن ومعقول** إذا صحّت البنية بعد إصلاحات 1-ب. لا دليل مادياً. |
| **v1.0** | يوقّع ([:796-806](<D:/Excel_ERP/app/services/eta_service.py#L796-L806>)): يحوّل الحمولة بلا `signatures` إلى `json.dumps(sort_keys=True)` ([:599-605](<D:/Excel_ERP/app/services/eta_service.py#L599-L605>))، ثم يوقّعها **RSA PKCS#1 v1.5 + SHA-256 خاماً** ([:632-637](<D:/Excel_ERP/app/services/eta_service.py#L632-L637>)). التعليق يقرّ بذلك: «returns the raw RSA signature … A future iteration may upgrade to a full CMS SignedData» ([:613-618](<D:/Excel_ERP/app/services/eta_service.py#L613-L618>)). | يجب أن تكون القيمة بنية **CADES-BES** تحوي شهادة المُوقِّع والبصمة والتوقيع، والشهادة صادرة لرقم تسجيل المُصدِر ([Invoice v1.0 › Signature Validation](https://sdk.invoicing.eta.gov.eg/documents/invoice-v1-0/)). التسلسل الرسمي يحوّل **أسماء الحقول إلى حروف كبيرة ويحيطها بعلامات تنصيص ويصل القيم كما هي**، ولا يرتّب المفاتيح ([Serialization](https://sdk.invoicing.eta.gov.eg/document-serialization-approach/)). | **الأرجح أن «النجاح» كان استلاماً لا قبولاً** [استنتاج]، للأسباب الثلاثة أدناه. |

**لماذا يبدو إرسال v1.0 ناجحاً وهو ليس كذلك:**
1. واجهة الإرسال تُجري «الحد الأدنى من التحقق» بشكل متزامن، ثم تعيد `202` مع `acceptedDocuments` وأرقام `uuid`، وتؤجّل التحقق الكامل، ومنه التوقيع ([Submit Documents](https://sdk.invoicing.eta.gov.eg/einvoicingapi/01-submit-documents/)).
2. Excel يسجّل الحالة `Submitted` أو حالة المستند المقبول فور الاستلام، ويحفظ الـuuid على الفاتورة ([eta_service.py:1072-1096](<D:/Excel_ERP/app/services/eta_service.py#L1072-L1096>)). المستخدم يرى الـuuid فيظنه قبولاً.
3. الاستعلام اليدوي عن الحالة لا يحدّث الحالة إلا إذا ساوت `"Valid"`/`"Invalid"`/`"Rejected"` بحروف كبيرة ([:1133-1139](<D:/Excel_ERP/app/services/eta_service.py#L1133-L1139>)). الدليل الرسمي يعيد في `status` القيم `submitted`/`valid`/`invalid` بحروف صغيرة ([Get Document Details](https://sdk.invoicing.eta.gov.eg/einvoicingapi/11-get-document-details/)). **فالأرجح أن السجل يبقى `Submitted` إلى الأبد، حتى لو أبطلت البوابة المستند** [استنتاج؛ يحسمه س-1].

### 1-د. ما لا دليل عليه

- أن مستنداً واحداً بلغ `valid` على أي بيئة.
- أي إرسال على **الإنتاج**.
- أي توقيع CAdES-BES. الدالة `_build_cms_signed_data` التي تفترضها المواصفة ([research.md:198-209](<D:/Excel_ERP/specs/010-eta-integration/research.md#L198-L209>)) **غير موجودة في الكود**.
- إشعار دائن أو مدين، فهما خارج نطاق Excel ([spec.md:180-182](<D:/Excel_ERP/specs/010-eta-integration/spec.md#L180-L182>)).
- إيصال إلكتروني.
- **ما يصلح للاقتباس من Excel:** أسماء حقول الحمولة، وإصلاحات الرفض الحقيقية (رقم التسجيل بلا شرطات، و`branchId`، وعنوان منظَّم، ووقت بصيغة مقبولة، ووحدات GS1)، ومسار العمل. **لا يُقتبس:** التوقيع، والتسلسل.
- **ادعاءات الخطة السابقة التي ثبتت بعد التحقق:** ثغرة «CAdES في المواصفة مقابل RSA خام في الكود» ([eta-integration-plan.md:15,31,86](<D:/qa/inv-lib-head-5258cc89/docs/integration/eta-integration-plan.md#L15>))، وعدم حسم مكان التوقيع (:36، :63، :72). ويضاف إليها ما لم تذكره الخطة: v0.9 لا يُتحقَّق من توقيعها رسمياً، ومقارنة الحالة الحساسة لحالة الأحرف في Excel.

## 2. جدول التطابق عنصراً عنصراً

**مفاتيح الحكم:**
- **مطابق:** يوافق الدليل الرسمي.
- **مخالف:** يخالفه بما يمنع القبول أو يرجَّح أن يمنعه.
- **ناقص:** جزء مما يطلبه الدليل غائب.
- **غائب:** لا يوجد شيء.
- **لم يُتحقق:** لا يحسمه نص بين يديّ.

الحكم الأساس **على كودنا مقابل الدليل الرسمي**. عمود Excel يُذكر للمرجع، ويُنبَّه حين يخالف الدليل.

| # | العنصر | مواصفة Excel أو كوده | الدليل الرسمي | كودنا | الحكم |
|---|---|---|---|---|---|
| 1 | المصادقة | client credentials، والاعتماد في جسم الطلب، و`scope=InvoicingAPI`، ومدة التخزين `expires_in-600`، ومحاولة واحدة بعد 401 ([research.md:155-169](<D:/Excel_ERP/specs/010-eta-integration/research.md#L155-L169>)، [spec.md:96,112-113](<D:/Excel_ERP/specs/010-eta-integration/spec.md#L96>)). | `POST /connect/token` على خادم الهوية، وclient credentials، والاعتماد **في ترويسة Basic** حسب RFC 2617، و`scope` اختياري، ومدة الرمز ساعة ([Login](https://sdk.invoicing.eta.gov.eg/api/01-login-as-taxpayer-system/)). | الاعتماد في جسم الطلب، و`scope: InvoicingAPI`، ومدة التخزين `expires_in-60` ([eta_service.dart:117-148](lib/services/e_invoicing/eta_service.dart#L117-L148)). عند 401 يمسح الرمز ويرمي استثناءً دون إعادة محاولة ([:250-253](lib/services/e_invoicing/eta_service.dart#L250-L253)). | **مطابق غالباً، وناقص:** لا إعادة دخول تلقائية بعد 401. وضع الاعتماد في الجسم يخالف صياغة الدليل، لكن Excel وضعه في الجسم وبلغ مرحلة أكواد الرفض، فهو مقبول عملياً على preprod [استنتاج]. |
| 2 | العناوين والمسارات | `.../api/v1.0/documentsubmissions` على preprod والإنتاج ([research.md:128-131](<D:/Excel_ERP/specs/010-eta-integration/research.md#L128-L131>)). | `POST /api/v1.0/documentsubmissions/` ([Submit](https://sdk.invoicing.eta.gov.eg/einvoicingapi/01-submit-documents/)). | خادم الهوية صحيح. القاعدة `.../api/v1` بدل `v1.0` ([eta_service.dart:33-40](lib/services/e_invoicing/eta_service.dart#L33-L40)). | **مخالف شكلاً، ولم يُتحقق أثره:** هل تقبل البوابة `v1` بديلاً؟ يُصحَّح إلى `v1.0`. |
| 3 | المُصدِر | النوع `B`، و`id` مأخوذ من `eta.client_id` ⚠ ([research.md:22-31](<D:/Excel_ERP/specs/010-eta-integration/research.md#L22-L31>)). المواصفة تخلط هنا بين معرّف الدخول ورقم التسجيل. الكود يصحّح ذلك: رقم التسجيل بلا شرطات، وعنوان منظَّم، و`branchId` ([eta_service.py:402-435](<D:/Excel_ERP/app/services/eta_service.py#L402-L435>)). | `type` (B فقط اليوم)، و`id` = رقم التسجيل، و`name`، والعنوان: `branchId` **إلزامي لنوع B**، و`country=EG`، و`governate`، و`regionCity`، و`street`، و`buildingNumber` ([Invoice v1.0](https://sdk.invoicing.eta.gov.eg/documents/invoice-v1-0/)). | `name` فارغ دائماً، لأن الـDAO لا يمرر الاسم ([e_invoicing_dao.dart:780-784](lib/data/database/daos/e_invoicing_dao.dart#L780-L784)). العنوان كله فارغ. المفتاح مكتوب `branchID` وقيمته الافتراضية `'0'` ([eta_service.dart:449-460](lib/services/e_invoicing/eta_service.dart#L449-L460)). | **مخالف، يمنع القبول.** Excel تلقّى رفض CF317/CF330 على الفرع ذاته. |
| 4 | المستلم | `B` أو `P` فقط، بلا `F`، ولا حد ([research.md:34-37](<D:/Excel_ERP/specs/010-eta-integration/research.md#L34-L37>)). | الأنواع `B`/`P`/`F`. الـ`id` رقم تسجيل للشركة، ورقم قومي للمقيم، ورقم VAT للأجنبي. `id` و`name` والعنوان **اختيارية للفرد تحت حد** لا تذكر الصفحة قيمته. يمنع أن يكون المستلم هو المُصدِر. صفحة الإيصال تذكر الحد **150,000 جنيه** للفرد ([Receipt v1.2](https://sdk.invoicing.eta.gov.eg/documents/receipt-v1-2/)). | المستلم يُضاف فقط حين يوجد رقم ضريبي، ونوعه `B` دائماً، والعنوان فيه الشارع وحده ([eta_service.dart:480-495](lib/services/e_invoicing/eta_service.dart#L480-L495)). | **مخالف وناقص:** لا `P` ولا `F`، ولا رقم قومي، ولا حد، ولا تحقق من أن المستلم غير المُصدِر. |
| 5 | نوع المستند | `I` فقط. الإشعار الدائن والمدين خارج النطاق ([spec.md:131,180-182](<D:/Excel_ERP/specs/010-eta-integration/spec.md#L131>)). | `i` للفاتورة. وتوجد أنواع للإشعار الدائن والمدين وللتصدير، وقيمة الإشعار الدائن لا تتجاوز الفاتورة المرجعية ([Types](https://sdk.invoicing.eta.gov.eg/types/)، [Submit](https://sdk.invoicing.eta.gov.eg/einvoicingapi/01-submit-documents/)). | التحويل `I`/`C`/`D`/`EX`/`R` ([eta_service.dart:522-535](lib/services/e_invoicing/eta_service.dart#L522-L535)). مسار الإشعار الدائن يضع `references` في الحمولة الداخلية ([e_invoicing_dao.dart:845-851](lib/data/database/daos/e_invoicing_dao.dart#L845-L851))، لكن الغلاف لا ينقلها ([e_invoice_service_wrapper.dart:203-216](lib/services/e_invoicing/e_invoice_service_wrapper.dart#L203-L216))، ولا يكتبها بنّاء المستند. | **الفاتورة: مطابق شكلاً.** **الإشعار الدائن: مخالف**، لأنه يُرسَل بلا مرجع إلى الفاتورة الأصلية. القيمة `R` ليست نوع فاتورة أصلاً، فالإيصال له واجهة مستقلة (البند 17). |
| 6 | نسخة المستند | `0.9` أو `1.0` بحسب الإعداد، والافتراضي `1.0`. وتدّعي المواصفة أن «ETA توقّع نيابة عن الممول» في v0.9 ⚠ ([spec.md:6,28,38,108](<D:/Excel_ERP/specs/010-eta-integration/spec.md#L6>)). | v0.9 بنية v1.0 نفسها مع **تعطيل التحقق من التوقيع**، ولا ذكر لتوقيع نيابي ([Types](https://sdk.invoicing.eta.gov.eg/types/)). v1.0 تشترط `documentTypeVersion=1.0`. | `0.9` دائماً ([eta_service.dart:27,463](lib/services/e_invoicing/eta_service.dart#L27)). العامل لا يمرر النسخة المحفوظة ([e_invoice_submission_worker.dart:110-116](lib/services/e_invoicing/e_invoice_submission_worker.dart#L110-L116)). | **ناقص.** ادعاء Excel بالتوقيع النيابي **مخالف للدليل**. وهل تُقبل v0.9 على الإنتاج اليوم؟ **لم يُتحقق** (س-2). |
| 7 | وقت الإصدار | تاريخ الفاتورة مع وقت UTC الحالي بلاحقة `Z`، وصُحِّح بعد الرفض ([eta_service.py:520-533](<D:/Excel_ERP/app/services/eta_service.py#L520-L533>)). | UTC، ولا يجوز أن يكون في المستقبل. المثال `2015-02-13T13:15:00Z` بلا أجزاء من الثانية. | `toUtc().toIso8601String()` يضيف أجزاء الثانية ([e_invoice_service_wrapper.dart:207](lib/services/e_invoicing/e_invoice_service_wrapper.dart#L207)). مصدره في الـDAO وقت محلي بلا منطقة زمنية ([e_invoicing_dao.dart:779](lib/data/database/daos/e_invoicing_dao.dart#L779)). | **مخالف محتمل.** هل تُرفض أجزاء الثانية؟ لم يُتحقق، لكن Excel احتاج إصلاحاً هنا. |
| 8 | رمز النشاط | `taxpayer_activity_code` من الإعدادات ([research.md:42](<D:/Excel_ERP/specs/010-eta-integration/research.md#L42>)). | يجب أن يكون رمزاً صالحاً من جدول الأنشطة. | يرجع إلى `''` حين لا يوجد ([eta_service.dart:466-467](lib/services/e_invoicing/eta_service.dart#L466-L467)). | **ناقص:** لا تحقق قبل الإرسال. |
| 9 | المرجع الداخلي والتسلسل | `internalID` = رقم الفاتورة ([research.md:43](<D:/Excel_ERP/specs/010-eta-integration/research.md#L43>)). خطأ مطابقة في الدفعات بين `INV-` و`inv-` ([eta_service.py:543,1627](<D:/Excel_ERP/app/services/eta_service.py#L543>)). | `internalId` يحدده المُرسِل للربط بالـERP. | `internalID` = `sale.invoiceNumber` ([e_invoicing_dao.dart:778](lib/data/database/daos/e_invoicing_dao.dart#L778)، [eta_service.dart:468](lib/services/e_invoicing/eta_service.dart#L468)). | **مطابق في المعنى.** اختلاف حالة الأحرف (`internalID` مقابل `internalId`) لم يُتحقق أثره على التحقق، ويؤثر حتماً على التسلسل الموقَّع، فيُكتب كما في الدليل. |
| 10 | التكرار (idempotency) | محلي فقط: يُرفض الإعادة إذا وُجد `eta_uuid` ([spec.md:22,133](<D:/Excel_ERP/specs/010-eta-integration/spec.md#L22>)). | **422 `DuplicateSubmission`** لحمولة مطابقة خلال 10 دقائق، مع ترويسة `Retry-After` ([Submit](https://sdk.invoicing.eta.gov.eg/einvoicingapi/01-submit-documents/)). | المِكنسة تختار ما ليس له صف إرسال ([e_invoicing_dao.dart:153-172](lib/data/database/daos/e_invoicing_dao.dart#L153-L172)). `createSubmission` يمنع الإعادة إلا بعد `invalid` أو `rejected` ([:319-323](lib/data/database/daos/e_invoicing_dao.dart#L319-L323)). | **ناقص:** لا معالجة لـ422. والصف الذي فشل شبكياً لا تلتقطه المِكنسة ثانية. |
| 11 | البنود والترميز | النوع EGS أو GS1 مع تحقق، ويُرفض الصنف بلا كود ([data-model.md:140-158](<D:/Excel_ERP/specs/010-eta-integration/data-model.md#L140-L158>)). الوحدات تُحوَّل إلى رموز GS1 بعد رفض CV302 ([eta_service.py:193-280](<D:/Excel_ERP/app/services/eta_service.py#L193-L280>)). | `itemType` = **`GS1` أو `EGS` فقط**، و`unitType` من جدول الوحدات، و`quantity > 0`. | الأنواع EGS أو **GPC** ([e_invoicing_dao.dart:733-735](lib/data/database/daos/e_invoicing_dao.dart#L733-L735)). كود بديل مولَّد محلياً `EG-{reg}-{code}` غير مسجَّل ([:740](lib/data/database/daos/e_invoicing_dao.dart#L740)). الوحدة `EA` ثابتة ([:748](lib/data/database/daos/e_invoicing_dao.dart#L748)). | **مخالف:** القيمة `GPC` مرفوضة، والكود المولَّد غير مسجَّل، والوحدة ثابتة. قاعدة الصيغة `EG-...` لم تؤكَّد رسمياً. |
| 12 | سعر الوحدة والعملة | `{currencySold:"EGP", amountEGP}` ([research.md:70-72](<D:/Excel_ERP/specs/010-eta-integration/research.md#L70-L72>)). | `currencySold`، و`amountEGP` بخمس خانات حداً أقصى، و`amountSold` و`currencyExchangeRate` **إلزاميان عند غير الجنيه**. | `{currencySold:'EGP', amountEGP}` ([eta_service.dart:394](lib/services/e_invoicing/eta_service.dart#L394)). | **مطابق للجنيه، وناقص لغيره.** |
| 13 | مجاميع البند | تعريفات `salesTotal`/`netTotal`/`total` ([research.md:56-72](<D:/Excel_ERP/specs/010-eta-integration/research.md#L56-L72>)). | `total` = **بعد الضرائب وطرح الخصومات**، و`netTotal` = بعد الخصم. | `total` = `salesTotal`، أي قبل الضريبة والخصم ([eta_service.dart:388-389](lib/services/e_invoicing/eta_service.dart#L388-L389)). | **مخالف، يمنع القبول** [استنتاج من معادلات التحقق؛ نص المعادلات لم أقرأه]. |
| 14 | الخصومات | خصم البند في `discount{rate,amount}`، و`itemsDiscount` و`extraDiscountAmount` صفر ([research.md:53-76](<D:/Excel_ERP/specs/010-eta-integration/research.md#L53-L76>)). | `discount.amount` خصم تجاري. `itemsDiscount` = **خصم أصناف غير خاضع للضريبة**، وهو مفهوم مختلف. `totalDiscountAmount` = مجموع `discount.amount`، و`totalItemsDiscountAmount` = مجموع `itemsDiscount`، و`extraDiscountAmount` خصم على مستوى المستند. | **القيمة نفسها** تُكتب في `discount.amount` وفي `itemsDiscount` ([eta_service.dart:393-398](lib/services/e_invoicing/eta_service.dart#L393-L398)). `totalDiscountAmount` يجمع `itemsDiscount` ([:420-425](lib/services/e_invoicing/eta_service.dart#L420-L425)). خصم الفاتورة الكلي `sale.discount` مهمَل ([e_invoicing_dao.dart:788](lib/data/database/daos/e_invoicing_dao.dart#L788)). | **مخالف:** الخصم محسوب مرتين، ونوعه خاطئ، وخصم الفاتورة مفقود. |
| 15 | الضرائب | `T1/V001` فقط بنسبة 14%. لا ضرائب جدول ولا خصم من المنبع ولا إعفاء ([research.md:79-89](<D:/Excel_ERP/specs/010-eta-integration/research.md#L79-L89>)). | `taxableItems` قائمة بعدد غير محدد من أنواع الضرائب: القيمة المضافة والخصم من المنبع والجدول والرسوم. **كل نوع مرة واحدة في البند.** النسبة من 0 إلى 999. و`taxTotals` مجاميع لكل نوع. | بند ضريبي **واحد** لكل سطر. الافتراضي `T1`/`V009` ([e_invoice_service_wrapper.dart:91-92](lib/services/e_invoicing/e_invoice_service_wrapper.dart#L91-L92)). المعفى `V003` ([einvoice_exempt_codes.dart:12](lib/core/tax/einvoice_exempt_codes.dart#L12)، [eta_service.dart:403-405](lib/services/e_invoicing/eta_service.dart#L403-L405)). المبلغ المحفوظ يسقط في الغلاف ([e_invoice_service_wrapper.dart:101-113](lib/services/e_invoicing/e_invoice_service_wrapper.dart#L101-L113))، فيُعاد حسابه من `netTotal` ([eta_service.dart:378-379](lib/services/e_invoicing/eta_service.dart#L378-L379)). | **ناقص:** لا T2/T3 ولا T4 (الخصم من المنبع وإشارته). وإعادة الحساب تخالف لقطة البيع. ⚠ **تعارض الرمز الفرعي:** Excel `V001` ونحن `V009` للنسبة القياسية. يحسمه جدول الرموز الرسمي والمحاسب (س-6). |
| 16 | الأرقام والتقريب | خمس خانات بالتقريب المصرفي (`Decimal`) ([eta_service.py:388-400](<D:/Excel_ERP/app/services/eta_service.py#L388-L400>)). المواصفة صامتة. | **خمس خانات عشرية مسموحة** للمبالغ والأسعار وأسعار الصرف. قيمة الحقل تدخل التسلسل الموقَّع **حرفياً**، فـ`0.0` ليست `0`. | `double` مع `toStringAsFixed(5)` ([eta_service.dart:538](lib/services/e_invoicing/eta_service.dart#L538)). ملف البلد يعلن `decimals: 2` ([country_profile.dart:202](lib/core/config/country_profile.dart#L202)). | **مطابق في عدد الخانات، وفيه خطر:** `double` يتراكم فيه الخطأ. والتسلسل الموقَّع يجب أن يُبنى من **النص المرسَل نفسه**. و`decimals: 2` في ملف البلد يعني دقة العرض والقيد لا البوابة، ويُوثَّق ذلك. |
| 17 | الإيصال الإلكتروني (B2C) | خارج النطاق ([spec.md:182](<D:/Excel_ERP/specs/010-eta-integration/spec.md#L182>)). | واجهة **مستقلة**: دخول نقطة البيع بترويسات `posserial`/`pososversion`/`posmodelframework`/`presharedkey` ([Authenticate POS](https://sdk.invoicing.eta.gov.eg/ereceiptapi/01-authenticate-pos/)). الإرسال `POST /api/v1/receiptsubmissions` بدفعة `receipts[]` ([Submit Receipt](https://sdk.invoicing.eta.gov.eg/ereceiptapi/02-submit-receipt/)). Receipt v1.2 فيه: `uuid` يُحسب SHA256 من المحتوى، و**`previousUUID` يسلسل إيصالات كل جهاز**، و`deviceSerialNumber`، و`receiptType`/`typeVersion=1.2`. **اسم المشتري الفرد ورقمه إلزاميان عند ≥150,000 جنيه** ([Receipt v1.2](https://sdk.invoicing.eta.gov.eg/documents/receipt-v1-2/)). لا يرسل إلا ممول يحمل وسم B2C. التوقيع على مستوى الدفعة، و«**لن تُنشر وظيفة التحقق من التوقيع حالياً**». أداة المصلحة اختيارية و«التوقيع غير مطلوب» فيها ([Toolkit](https://sdk.invoicing.eta.gov.eg/toolkit/home/)). نسخ الإيصال 1.0 و1.1 متقاعدة. يوجد نوع خاص للمقاهي والمطاعم v1.2 ([Types](https://sdk.invoicing.eta.gov.eg/types/)). | تحويل `'receipt' → 'R'` إلى واجهة الفواتير فقط ([eta_service.dart:530-531](lib/services/e_invoicing/eta_service.dart#L530-L531)). | **غائب كلياً.** |
| 18 | التوقيع: الصيغة | CAdES-BES مع SHA-256 ([spec.md:6,118](<D:/Excel_ERP/specs/010-eta-integration/spec.md#L6)، [research.md:189-209](<D:/Excel_ERP/specs/010-eta-integration/research.md#L189-L209>)). **الكود** RSA خام (1-ج). | قيمة Base64 لبنية **CADES-BES** تحوي شهادة المُوقِّع والبصمة والتوقيع. نوع التوقيع `I` للمُصدِر وهو إلزامي، و`S` لمزود الخدمة وهو اختياري ويوقّع البنية مع توقيع `I` ([Invoice v1.0](https://sdk.invoicing.eta.gov.eg/documents/invoice-v1-0/)). | **لا شيء:** المستند يُبنى بلا `signatures` ([eta_service.dart:448-518](lib/services/e_invoicing/eta_service.dart#L448-L518))، والجسم `{'documents': …}` فقط ([:192](lib/services/e_invoicing/eta_service.dart#L192)). | **غائب. يمنع قبول v1.0.** وكود Excel نفسه **مخالف** للدليل. ⚠ اسم الحقل في جدول الدليل `type`، وفي واجهة الإيصال `signatureType`. يُحسم من مجموعة Postman الرسمية [لم أتحقق]. |
| 19 | التوقيع: النص الموقَّع | JSON بمفاتيح مرتبة دون مسافات (`sort_keys`)، ويُدّعى أنه «يطابق JCS تقريباً» ([research.md:230-252](<D:/Excel_ERP/specs/010-eta-integration/research.md#L230-L252>)). وتعارض داخلي: هل يُوقَّع وفيه `signatures: []` أم بدونه؟ ([tasks.md:152](<D:/Excel_ERP/specs/010-eta-integration/tasks.md#L152>) مقابل [research.md:192](<D:/Excel_ERP/specs/010-eta-integration/research.md#L192>)). | مستند **واحد** لا الدفعة. يُبنى بلا عنصر التوقيع، ثم التسلسل الرسمي: الأسماء بحروف كبيرة ومحاطة بعلامات تنصيص، والقيم كما هي، و**كل عنصر مصفوفة يُسبق باسم المصفوفة**، و**دون ترتيب** المفاتيح. ثم UTF-8، ثم SHA256، ثم CADES-BES، ثم Base64 ([Signature Creation](https://sdk.invoicing.eta.gov.eg/signature-creation/)، [Serialization](https://sdk.invoicing.eta.gov.eg/document-serialization-approach/)). في الإيصال: **التسلسل على الدفعة كاملة**. | لا شيء. | **غائب.** منهج Excel **مخالف** للدليل، فلا يُنسخ. الأمثلة الذهبية الرسمية (`one-doc.json` و`one-doc-serialized.json.txt` و`parsed-cades-bes.txt` و`one-doc-I.json`) منشورة في صفحة Signature Creation. |
| 20 | التوقيع: الشهادة ومكانه | ملف PFX محلي فقط، بلا USB token ولا HSM. كلمة المرور تُطلب عند كل إرسال ولا تُخزَّن ([research.md:220,315-317](<D:/Excel_ERP/specs/010-eta-integration/research.md#L220>)). التوقيع داخل الخدمة على الجهاز نفسه ([plan.md:20](<D:/Excel_ERP/specs/010-eta-integration/plan.md#L20>)). | شهادة **eSeal X.509** صادرة للممول برقم تسجيله، أو لممثل نشط عنه، وصالحة وقت الإرسال، ومن الشهادات المعتمدة في مصر. تُضبط في نظام الـERP أو نقطة البيع ([Getting started](https://sdk.invoicing.eta.gov.eg/start/)، [Invoice v1.0](https://sdk.invoicing.eta.gov.eg/documents/invoice-v1-0/)). | لا شهادة ولا مكان. **قرار المالك 2026-09-02: الخادم وحده يحمل السر ويرسل** ([e_invoice_submission_worker.dart:16-19](lib/services/e_invoicing/e_invoice_submission_worker.dart#L16-L19)). | **غائب، ويلزمه قرار معماري** (القسم 4-د). |
| 21 | الإرسال واستجابته | تُقرأ `acceptedDocuments[0]`، و**`submissionId` لا يُقرأ** ([eta_service.py:1052-1076](<D:/Excel_ERP/app/services/eta_service.py#L1052-L1076>)). | `202` مع **`submissionUUID`**، و`acceptedDocuments{uuid,longId,internalId}`، و`rejectedDocuments{internalId,error{code,message,target,details}}`. أخطاء محددة: 400 `BadStructure`/`MaximumSizeExceeded`، و403 `IncorrectSubmitter`/`Forbidden`، و422. | يقرأ **`submissionId`** ([eta_service.dart:210](lib/services/e_invoicing/eta_service.dart#L210))، فالقيمة `null` دائماً مع البوابة الحقيقية [استنتاج]. يقرأ `hashKey` وهو غير مذكور في الدليل. **سبب الرفض لا يُستخرج**، ويبقى في `rawResponse` فقط ([:224-239](lib/services/e_invoicing/eta_service.dart#L224-L239)). | **مخالف:** اسم الحقل خاطئ، وتفاصيل الرفض غائبة. |
| 22 | الاستعلام عن الحالة | يدوي فقط عبر `GET …/documents/{uuid}/details` ([spec.md:21](<D:/Excel_ERP/specs/010-eta-integration/spec.md#L21>)). عيب حالة الأحرف موصوف في 1-ج. | `GET /api/v1.0/documents/{uuid}/details` يعيد `status` (`submitted`/`valid`/`invalid`/`rejected`/`cancelled`) و`validationResults{status, validationSteps[]}`. حده **طلبان في الثانية**، ومثله «Get Document» ([Details](https://sdk.invoicing.eta.gov.eg/einvoicingapi/11-get-document-details/)، [Governance](https://sdk.invoicing.eta.gov.eg/apigovernance/)). | `GET …/documents/{uuid}/raw` يقرأ `status` وخطوات التحقق ([eta_service.dart:303-335](lib/services/e_invoicing/eta_service.dart#L303-L335)). الغلاف يقارن بلا حساسية لحالة الأحرف ([e_invoice_service_wrapper.dart:57-62](lib/services/e_invoicing/e_invoice_service_wrapper.dart#L57-L62)). العامل يستعلم كل 10 دقائق ([e_invoice_submission_worker.dart:172](lib/services/e_invoicing/e_invoice_submission_worker.dart#L172)). `checkSubmissionStatus` يقرأ `overallStatus` ([eta_service.dart:283-300](lib/services/e_invoicing/eta_service.dart#L283-L300)). | **لم يُتحقق:** هل يعيد `/raw` حقلي `status` و`validationResults`؟ لم أقرأ صفحته. التوصية الانتقال إلى `/details` الموثَّق. **الاستعلام الدوري ميزة على Excel.** |
| 23 | الإلغاء | لا يوجد، ويُصحَّح بإشعار دائن خارج النطاق ([spec.md:98,180](<D:/Excel_ERP/specs/010-eta-integration/spec.md#L98>)). | `PUT /api/v1.0/documents/state/{UUID}/state` بجسم `{status:"cancelled", reason}`. المهلة **تحددها المصلحة** وتُقرأ من واجهة نوع المستند. أخطاء محددة: `OperationPeriodOver`، `IncorrectState`، `ActiveReferencingDocuments`، `TryingToCancelFreezedDocument` ([Cancel](https://sdk.invoicing.eta.gov.eg/einvoicingapi/02-cancel-document/)). | المسار والجسم مطابقان ([eta_service.dart:342-355](lib/services/e_invoicing/eta_service.dart#L342-L355)). النجاح = `200` فقط بلا تمييز الأخطاء. التعليق «72 ساعة» ثابت ([:338-341](lib/services/e_invoicing/eta_service.dart#L338-L341)). | **مطابق شكلاً، وناقص:** لا قراءة لأكواد الخطأ، والمهلة مكتوبة يدوياً. |
| 24 | الرفض وسببه | ملخص عربي لأول خمسة أخطاء، والاستجابة كاملة محفوظة ([eta_service.py:662-688](<D:/Excel_ERP/app/services/eta_service.py#L662-L688>)). | المستلم يرفض المستند (Reject)، والمُصدِر يعترض على الرفض (Decline Rejection) ([eInvoicing API](https://sdk.invoicing.eta.gov.eg/einvoicingapi/)). أسباب الإبطال في `validationSteps[].error`. | تُجمع خطوات التحقق غير الصالحة ([eta_service.dart:318-329](lib/services/e_invoicing/eta_service.dart#L318-L329)). لا رفض ولا اعتراض عليه. | **ناقص:** الاعتراض على الرفض أولوية منخفضة لبائع تجزئة. عرض سبب الإبطال للمستخدم لم أتحقق من واجهته. |
| 25 | حدود الدفعة والحجم | 50 مستنداً في الطلب و200 في الجلسة ([eta_service.py:146-147](<D:/Excel_ERP/app/services/eta_service.py#L146-L147>)). نحو 4MB للمستند في المواصفة ([spec.md:101](<D:/Excel_ERP/specs/010-eta-integration/spec.md#L101>)) ولا تحقق منه في الكود. | الخطأ `MaximumSizeExceeded` يحمل الحد في تفاصيله. **لا رقم منشوراً** في الصفحة. يوصي الدليل بالدفعات وعدم الإكثار من النداءات. | مستند واحد لكل نداء ([eta_service.dart:164-169](lib/services/e_invoicing/eta_service.dart#L164-L169)). العامل يعالج 25 في الدورة ([e_invoice_submission_worker.dart:71](lib/services/e_invoicing/e_invoice_submission_worker.dart#L71)). التعليق «حتى 200» ([eta_service.dart:171](lib/services/e_invoicing/eta_service.dart#L171)) غير مسنود. | **لم يُتحقق** (الرقم غير منشور). الإرسال المفرد آمن من حد الحجم، لكنه يستهلك حد الطلبات. |
| 26 | المهلات وتقييد المعدل | 30 ثانية لكل طلب، ولا إعادة تلقائية بعد مهلة أو 5xx ([spec.md:77,114](<D:/Excel_ERP/specs/010-eta-integration/spec.md#L77>)). | 429 مع `Retry-After`، و503 يُعاد بعد 1 إلى 3 ثوانٍ ([Governance](https://sdk.invoicing.eta.gov.eg/apigovernance/)). صلاحية الرمز ساعة. | **لا مهلة HTTP**. ثلاث محاولات عند 5xx أو استثناء، بفاصل `attempt*2` ثانية ([eta_service.dart:195-268](lib/services/e_invoicing/eta_service.dart#L195-L268)). لا معالجة لـ429. | **ناقص.** ⚠ إعادة الإرسال بعد مهلة قد تُنتج مستنداً مكرراً بعد مضي نافذة 422. يلزم الاستعلام بالمرجع الداخلي قبل الإعادة [افتراض]. |
| 27 | حفظ الأسرار | `client_secret` نص صريح في جدول الإعدادات ([settings_service.py:262](<D:/Excel_ERP/app/services/settings_service.py#L262>)). | لا نص في الدليل. | في التخزين الآمن، ويُكتب في القاعدة `'********'` ([drift_e_invoice_repository.dart:68-77](lib/data/repositories/drift_e_invoice_repository.dart#L68-L77)). جدول الإعدادات خارج المزامنة. | **أفضل من Excel.** ثغرة: الحفظ المباشر عبر `db.saveEInvoiceConfig` يكتب نصاً صريحاً، كما تفعل الاختبارات ([einvoice_end_to_end_test.dart:119-125](test/integration/einvoice_end_to_end_test.dart#L119-L125)). |
| 28 | الاختبارات | كلها بمحاكاة ([conftest.py:384-389](<D:/Excel_ERP/tests/conftest.py#L384-L389>)). | — | خادم وهمي `MockClient` ([einvoice_end_to_end_test.dart:55-99](test/integration/einvoice_end_to_end_test.dart#L55-L99)). يتحقق من المسارات والحالات وحفظ الـuuid، ومن الحمولة **الداخلية** لا JSON البوابة (:282-295). اختبار آخر لطول المحتوى بترميز UTF-8 فقط ([eta_content_length_utf8_test.dart:20-25](test/unit/eta_content_length_utf8_test.dart#L20-L25)). | **لا يثبت التطابق:** لا JSON ذهبياً، ولا مخطط، ولا مجاميع، ولا توقيع. |

## 3. الحكم على `providerServiceConformant: true` لمصر

**الحكم: لا يصحّ. العلامة ليست دليل اتصال حقيقي، بل افتراض وضعه مسار سابق دون تدقيق.**

**الأدلة:**
- **التعليق بجانب العلامة يقرّ بذلك:** «الخدمةُ القائمةُ لم يُحكَم بعدم مطابقتها (الدراسةُ لم تدقّقها)» ([country_profile.dart:196-200](lib/core/config/country_profile.dart#L196-L200)). هذا عكس تعريف الحقل نفسه، فهو سؤال «هل خدمة الإرسال في الكود **تطابق** دليل الربط الرسمي؟» ([:119-125](lib/core/config/country_profile.dart#L119-L125)). غياب الحكم بالمخالفة ليس حكماً بالمطابقة.
- **كل اختبارات مصر تعمل على خادم وهمي** (البند 28)، فلا اختبار يلمس البوابة.
- **اختبار ملف البلد لا يتحقق من قيمة العلامة لمصر** ([einvoice_country_profile_test.dart:56-65](test/unit/einvoice_country_profile_test.dart#L56-L65))، بينما يتحقق من `false` للأردن (:52).
- **القرار الملزم 8-12 يقول الشيء نفسه:** «علامة providerServiceConformant=true لمصر ليست دليل اتصال حقيقي» ([README_owner_clarification.md:185](<D:/qa/restaurant_design/README_owner_clarification.md#L185>)).
- **جدول القسم 2** فيه ثلاثة عناصر «غائب» وتسعة «مخالف»، منها ما يمنع القبول حتماً: لا توقيع، والمُصدِر فارغ، ونوع البند `GPC`، و`total` خاطئ.

**الأثر العملي اليوم:**
- العلامة وحدها تفتح `canTransmit` ([einvoice_gate.dart:138,167-169](lib/core/config/einvoice_gate.dart#L138-L169)). العامل والمُرسِل التلقائي والغلاف يقرؤونها ([e_invoice_submission_worker.dart:133-140](lib/services/e_invoicing/e_invoice_submission_worker.dart#L133-L140)).
- لو فعّلت منشأة مصرية المفتاح الرئيسي وأدخلت بيانات دخول، فسيرسل الخادم مستندات v0.9 بلا توقيع ومُصدِرها فارغ. ترسَل إلى preprod افتراضياً، **وإلى الإنتاج إن ضُبط `isProduction`**، وتتكرر كل دورة دون أن يصل منها شيء إلى `valid`.
- لا ضرر اليوم، لأنه لا عميل مصرياً. لكنه **مصيدة لأول عميل.**

**التوصية:**
- تُضبط العلامة على **`false`** بالقياس على قرار الأردن (4).
- يُضاف إلى اختبار ملف البلد تحقق صريح من `EG.providerServiceConformant == false`.
- هذا تغيير من سطرين خارج نطاق هذه الدراسة، **لم أُجرِه** لأن النطاق قراءة فقط. ويُعرض على القائد.

**ما يلزم لإعادتها إلى `true`، مجتمعاً:**
1. اختبارات ذهبية تطابق حمولة الفاتورة والإشعار الدائن مع أمثلة الدليل الرسمي، وتطابق التسلسل الرسمي مع `one-doc-serialized.json.txt` حرفاً بحرف.
2. مُوقِّع CAdES-BES يتحقق محلياً من بنيته: شهادة المُوقِّع، والسمات الموقَّعة، والبصمة.
3. **دليل مادي محفوظ في المستودع** يثبت وصول مستند واحد على الأقل من كل نوع مطلوب إلى `status = valid` على preprod، عبر `GET …/details`. يتضمن `submissionUUID` و`uuid` واستجابة التفاصيل مع حجب الأسرار.
4. [توصية] **فصل العلامة لكل نوع مستند:** فاتورة وإشعار دائن، وإيصال. فالإيصال مسار مستقل قد يكتمل في وقت مختلف. يمكن ذلك ببقاء العلامة الحالية للفواتير وإضافة علامة للإيصال لاحقاً، دون تغيير في المخطط.

## 4. ما يلزم لبناء المسار عند ظهور عميل مصري

### 4-أ. الدفعة أ: تُبنى اليوم دون أي بيانات من المالك (3 إلى 6 جلسات)

**1. بنّاء حمولة خالص (`EtaDocumentBuilder`)** بأرقام عشرية لا `double`، يطابق [Invoice v1.0](https://sdk.invoicing.eta.gov.eg/documents/invoice-v1-0/) ويصحّح البنود 3 إلى 16 كلها:
- المُصدِر كاملاً مع `branchId`.
- المستلم بأنواعه `B`/`P`/`F` والحد.
- `itemType` من `GS1|EGS` فقط، فتتحول `GPC` إلى `GS1` إذا أكّد المحاسب أن أكواد GPC المخزنة هي أكواد GS1 المقصودة [افتراض].
- وحدات القياس من جدول الوحدات.
- `total` بعد الضريبة.
- فصل الخصم التجاري عن خصم الأصناف، وخصم المستند في `extraDiscountAmount`.
- مبلغ الضريبة من لقطة البيع.
- عدة ضرائب لكل بند.
- `references` للإشعار الدائن والمدين.
- `dateTimeIssued` بصيغة UTC بلا أجزاء ثانية.
- `internalId` بحالة الأحرف الرسمية.

**2. مُسَلسِل رسمي (`EtaCanonicalSerializer`)** للخوارزمية الموصوفة في [Serialization](https://sdk.invoicing.eta.gov.eg/document-serialization-approach/)، مع اختبار ذهبي مقابل الملفين الرسميين `one-doc.json` و`one-doc-serialized.json.txt`. الشرط الحرج: **القيم تدخل كما تُرسَل حرفياً**، فيُبنى المستند نصاً واحداً يُسلسَل ويُرسَل بلا إعادة ترميز.

**3. واجهة مُوقِّع مجرَّدة `EtaSigner`** بالتوقيع `Future<String> signCadesBes(Uint8List canonicalUtf8)`، ومعها:
- تنفيذ وهمي للاختبار.
- حارس: **رفض إرسال v1.0 حين لا مُوقِّع**، و**رفض v0.9 على الإنتاج** حتى يحسم س-2.

**4. تصحيح البروتوكول:**
- قراءة `submissionUUID`.
- استخراج `rejectedDocuments[].error.details`.
- الاستعلام عبر `/details`.
- قاعدة `/api/v1.0`.
- مهلة HTTP.
- معالجة 429/`Retry-After` و503 و422.
- إعادة الدخول مرة واحدة بعد 401.
- أكواد أخطاء الإلغاء.
- إعادة التقاط الصفوف العالقة في `pending`.

**5. اختبارات ذهبية** من أمثلة الدليل الرسمي، **ومن مواصفة Excel** لأسماء الحقول التي ثبت مرورها: رقم التسجيل بلا شرطات، و`branchId`، والعنوان المنظَّم.

**6. ضبط العلامة على `false`** (القسم 3).

### 4-ب. الدفعة ب: تحتاج بيانات المالك وبيئة ETA الحقيقية (4 إلى 8 جلسات وزمن خارجي)

**المدخلات:**
- `Client ID` و`Secret` لبيئة preprod لنظام ERP مسجَّل.
- **شهادة eSeal X.509 تجريبية** وصيغتها: ملف PFX أم USB token.
- رقم تسجيل حقيقي، ورمز فرع، ورمز نشاط.
- أكواد أصناف EGS أو GS1 مسجَّلة.
- قرارات المحاسب.

**العمل:**
1. **تنفيذ CAdES-BES:** بنية CMS SignedData تحمل شهادة المُوقِّع، والسمات الموقَّعة (نوع المحتوى، والبصمة، ووقت التوقيع، وشهادة التوقيع v2)، ثم Base64. توجد أداة جاهزة لذلك في منصات أخرى، ومن أمثلتها `SignedCms` التي تذكرها صفحة [Signature Creation](https://sdk.invoicing.eta.gov.eg/signature-creation/). في Dart لا توجد مكتبة CMS ناضجة معروفة [افتراض]، فالخيارات:
   - (1) بناء ASN.1 يدوياً فوق مكتبة تشفير خالصة.
   - (2) مساعد أصلي صغير على المضيف يوقّع، يُستدعى عبر عملية أو FFI.
   - (3) **PKCS#11** إن كانت الشهادة على USB token، وهذا الشائع في مصر [افتراض].

   يُحسم الخيار بعد معرفة صيغة الشهادة (س-3).
2. **إعدادات الشهادة والواجهة:** الاستيراد، والصلاحية، والانتهاء، والبصمة.
3. **تشغيل حقيقي على preprod** حتى يصل أول مستند إلى `valid` لكل نوع: فاتورة، ثم إشعار دائن، ثم مدين. وجمع الدليل المادي.
4. معالجة أكواد الإبطال الحقيقية التي ستظهر، كما حدث في Excel.

### 4-ج. الدفعة ج: الإيصال الإلكتروني للتجزئة والمطاعم (5 إلى 10 جلسات)

هذه الدفعة داخل النطاق بإفادة المالك. **المدخلات:** وسم B2C على ملف الممول، و**تسجيل كل نقطة بيع** (الرقم التسلسلي ومفتاح `presharedkey`)، ونوع الإيصال: تجزئة عام، أو **مقاهي ومطاعم** وله نوع مستقل.

**العمل:**
1. دخول نقطة البيع بترويسات الجهاز.
2. بنّاء Receipt v1.2 ونوع المطاعم إن لزم.
3. **حساب `uuid` بخوارزمية المصلحة** المنشورة في Receipt Issuance FAQ ([لم أتحقق] من نصها).
4. **سلسلة `previousUUID` لكل جهاز.**
5. إرسال بالدفعات إلى `receiptsubmissions`.
6. طابور يعمل دون اتصال.
7. إيصالات المرتجع، بمرجع وبدون مرجع.
8. رمز QR على الإيصال المطبوع.

**حدود لا تحتاج تأكيداً:**
- التوقيع **غير مُتحقَّق منه حالياً في الإيصال**، فلا تنتظر هذه الدفعة المُوقِّع، لكن يُصمَّم موضعه.
- أداة المصلحة الرسمية **اختيارية** وتعمل على .NET وDocker. لا أوصي بها مكوناً إلزامياً لتطبيق Flutter متعدد المنصات، وتبقى مرجعاً للتحقق [استنتاج].

**قيد معماري يحتاج تأكيداً:** السلسلة لكل جهاز. إذا أرسل الخادم نيابة عن الأجهزة، فعليه حفظ الترتيب لكل رقم تسلسلي بدقة. وإذا تولّد الإيصال على الجهاز دون اتصال، فـ`uuid` و`previousUUID` يُحسبان **على الجهاز** وقت البيع، ثم يرسلهما الخادم كما هما [استنتاج].

**المجموع: 12 إلى 24 جلسة.** يقارب تقدير «15 إلى 30 غير مقيس» ([README_owner_clarification.md:186](<D:/qa/restaurant_design/README_owner_clarification.md#L186>)) وساعات الخطة السابقة ([eta-integration-plan.md:43-55](<D:/qa/inv-lib-head-5258cc89/docs/integration/eta-integration-plan.md#L43-L55>)). الحد الأعلى إن كانت الشهادة على USB token وكان العميل مطعماً بأجهزة متعددة. **الترتيب:** أ، ثم ب، ثم ج. يمكن أن تبدأ ج بالتوازي مع ب بعد أ، لأنها لا تحتاج المُوقِّع.

### 4-د. القرار المعماري: أين يحدث التوقيع، وكيف تُحفظ الشهادة

**المعطيات الملزمة:**
- الخادم وحده يحمل السر ويرسل، والأجهزة لا تبلغ البوابة ([e_invoice_submission_worker.dart:16-19](lib/services/e_invoicing/e_invoice_submission_worker.dart#L16-L19)).
- العامل يُقلع على المضيف في وضع الشبكة ([network_service.dart:973](lib/services/network_service.dart#L973)).
- جدول إعدادات الفوترة خارج المزامنة لأنه يحمل السر.

| الخيار | المزايا | المخاطر |
|---|---|---|
| **(1) على المضيف المحلي الذي يشغّل العامل** | يوافق القرار الملزم. المفتاح في موضع واحد يملكه العميل. لا مسؤولية حفظ على المورّد. | سرقة المضيف أو اختراقه. يلزم وجود الـtoken موصولاً بالمضيف وإدخال الرقم السري. تعطّل المضيف يوقف الإرسال، لكنه يوقفه أصلاً اليوم. |
| (2) على كل جهاز نقطة بيع | يعمل دون خادم. | ينشر المفتاح الخاص على كل جهاز، ويخالف القرار الملزم. **مرفوض.** |
| (3) خادم سحابي مركزي للمورّد بعدة مستأجرين | توقيع واحد مُدار. | المورّد يحفظ ختم المنشأة القانوني، وهذه مسؤولية قانونية ويلزمها HSM، وهو ليس متاحاً اليوم. يحتاج قراراً قانونياً من المالك. |
| (4) مزود خدمة توقيع (نوع `S`) أو وسيط | يُخرج المفتاح من النظام. | يحتاج عقداً مع جهة معتمدة، ولا يُغني عن توقيع المُصدِر `I` الإلزامي. |

**توصيتي: الخيار (1).** التوقيع على المضيف المحلي، داخل عامل الإرسال نفسه، خلف واجهة `EtaSigner` بتنفيذين:
- **`PfxFileSigner`:**
  - ملف PFX يُنسخ إلى مجلد بيانات التطبيق بصلاحيات المستخدم فقط.
  - **كلمته في التخزين الآمن للنظام** (DPAPI أو Credential Manager على ويندوز، عبر خدمة التخزين الآمن القائمة)، كما يُحفظ `clientSecret` اليوم.
  - تُطلب كلمة المرور مرة عند الاستيراد، ويُخيَّر المدير بين حفظها أو إدخالها عند كل إقلاع.
- **`Pkcs11TokenSigner`:** الـtoken موصول بالمضيف، و**الرقم السري في الذاكرة فقط** يُدخل عند إقلاع الخادم، ولا يُحفظ أبداً.

**قواعد لا استثناء منها:**
- لا كلمة مرور ولا رقم سري ولا مفتاح خاص في `e_invoice_configs` ولا في `settings` ولا في أي جدول مزامَن أو سجل أو رسالة خطأ.
- يُحفظ في القاعدة **وصف الشهادة فقط**: البصمة، والمُصدِر، وتاريخ الانتهاء، ومسار الملف.
- **لا توقيع على العميل الويب أو الجوال.**
- تنبيه قبل انتهاء الشهادة.

**المخاطر المتبقية:** اختراق المضيف يكشف الكلمة المحفوظة في الوضع الأول، والتخفيف خيار «الإدخال عند الإقلاع». ويبقى نقل المسار لاحقاً إلى خادم سحابي قراراً مستقلاً (س-4).

## 5. الأثر على بقية المشروع

### 5-أ. الأثر على المخطط: صفر على 202 المولَّد

**الهدف:** لا عمود Drift جديد ولا جدول Drift جديد. أي إضافة تكون عموداً خاماً عبر `ALTER … ADD COLUMN` مع فحص الوجود، أو جدولاً خاماً. وتُسجَّل في [raw_columns_expected.txt](tool/data/raw_columns_expected.txt) بقرار مراجَع ([:21](tool/data/raw_columns_expected.txt#L21)).

⚠ **قيد الحارس:** الحارس [pre_gen_raw_columns_guard_test.dart](test/structural/pre_gen_raw_columns_guard_test.dart) يثبّت العدد **11 بالضبط** لنوع `raw-planned` و**23** لنوع `raw-table` (:135-146). فكل سطر جديد يعني تعديل السجل **وثابت العدد في الحارس** في commit واحد مراجَع.

**ما يكفيه الموجود، فلا إضافة:**
- **أكواد الأصناف:** `Products.egsCode` و`gpcCode` و`itemTaxType` و`itemTaxSubtype` أعمدة Drift قائمة ([product_tables.dart:148-152](lib/data/database/tables/product_tables.dart#L148-L152)). يلزم فقط تحويل `GPC` إلى `itemType = GS1` في البنّاء (س-7).
- **هوية المستلم وعنوانه:** الأعمدة `parties.national_id` و`postal_code` و`governorate_code` و`vat_registration` مسجلة أصلاً من نوع `raw-planned` لمسار الأردن ([raw_columns_expected.txt:40-50](tool/data/raw_columns_expected.txt#L40-L50)). **تُشترك ولا تُكرَّر.** أما نوع المستلم `B`/`P`/`F` فيُشتق من وجود رقم التسجيل أو الرقم القومي ومن الدولة، دون عمود.
- **نوع المستند الإلكتروني:** العمود `sales_invoices.einvoice_kind` المخطط يكفي لتمييز الفاتورة من الإيصال (:44).
- **بيانات المُصدِر** (الاسم، والعنوان المنظَّم، ورمز الفرع، ورمز النشاط): إما في `EInvoiceConfigs` القائم، وفيه `branchId` و`activityCode` و`documentVersion` و`codingSystem` ([e_invoicing_tables.dart:9-27](lib/data/database/tables/e_invoicing_tables.dart#L9-L27))، وإما في **مفاتيح جدول الإعدادات** بصيغة مفتاح وقيمة. كلاهما بلا تغيير في المخطط.
- **رقم الإرسال:** العمود `EInvoiceSubmissions.submissionId` يحمل `submissionUUID` بعد تصحيح القراءة. **نسخة المستند والحمولة الموقَّعة** تُحفظان في `rawRequest`.
- **وصف الشهادة** (البصمة، والانتهاء، والمسار): مفاتيح في جدول الإعدادات. **السر نفسه في التخزين الآمن لا في القاعدة.**

**المرشحات الخام، وكلها تنتظر قرار الدفعة لا الآن:**

| النوع | الجدول.العمود | لماذا | متى |
|---|---|---|---|
| `raw-planned` | `units.eta_unit_code` | رمز وحدة GS1 لكل وحدة. Excel تلقّى رفض CV302 بسببها. جدول `Units` بلا عمود رمز ([product_tables.dart:7-19](lib/data/database/tables/product_tables.dart#L7-L19)). البديل: جدول تحويل في الإعدادات من رمز الوحدة إلى رمز ETA، **بلا عمود**، وهو المفضَّل. | الدفعة أ |
| `raw-planned` | `sales_invoices.eta_receipt_uuid` و`eta_previous_uuid` | سلسلة الإيصال تُحسب **على الجهاز** وقت البيع، فيجب أن ترافق الفاتورة في المزامنة. | الدفعة ج |
| `raw-table` | `eta_pos_devices(serial, os_version, model_framework, last_uuid, …)` | سجل نقاط البيع المسجلة لدى المصلحة وآخر `uuid` لكل جهاز. **المفتاح `presharedkey` يُحفظ في التخزين الآمن** لا هنا. | الدفعة ج |

**الحد الأقصى المتوقع:** عمودان أو ثلاثة من نوع `raw-planned` وجدول خام واحد، و**صفر** على Drift.

### 5-ب. رموز الصلاحيات (قائمة تدخل مصفوفة التوحيد، ولا يُقترح إضافتها الآن)

**الموجود:** `einvoice_view` و`einvoice_submit` و`einvoice_cancel` ([permission_codes.dart:691-697](lib/core/permissions/permission_codes.dart#L691-L697)).

**المطلوب للمصفوفة** بالقياس على قرار [README_owner_clarification.md:114](<D:/qa/restaurant_design/README_owner_clarification.md#L114>):
- إدارة شهادة التوقيع (استيراد واستبدال وحذف).
- تعديل بيانات اتصال البوابة وبيئتها (preprod أو إنتاج).
- تسجيل نقاط البيع لدى المصلحة.
- إعادة إرسال مستند مُبطَل يدوياً.
- الاعتراض على رفض المستلم (Decline Rejection).
- تشغيل المفتاح الرئيسي، والمقترح القائم له `einvoice_master_toggle`.

### 5-ج. الواجهات

| الواجهة | ما يلزمها |
|---|---|
| إعدادات مصر | بيانات المُصدِر الكاملة، والنسخة **بحارس**: v1.0 لا تُتاح بلا مُوقِّع، وv0.9 لا تُتاح على الإنتاج. نموذج الإعدادات اليوم بلا حقل نسخة ولا شهادة ([eta-integration-plan.md:37](<D:/qa/inv-lib-head-5258cc89/docs/integration/eta-integration-plan.md#L37>)). |
| شاشة الشهادة | الحالة والانتهاء والبصمة واختبار التوقيع. |
| بطاقة الصنف | حقل الكود ونوعه. |
| بطاقة العميل | النوع والرقم القومي والعنوان المنظَّم، وهي مشتركة مع مسار الأردن. |
| سجل الإرسال | عرض **أسباب الإبطال** من `validationSteps`. |
| الإيصال المطبوع | رمز QR. الصيغة الحالية للرابط ([eta_service.dart:551](lib/services/e_invoicing/eta_service.dart#L551)) لم أتحقق منها رسمياً. |

**لا أثر على المحاسبة ولا المخزون:** المسار قارئ لبيانات البيع فقط.

## 6. أسئلة للمالك والمحاسب المصري

| # | لمن | السؤال | توصيتي | يحجب البناء؟ |
|---|---|---|---|---|
| س-1 | المالك | هل يمكن تشغيل استعلام قراءة على قاعدة Excel_ERP `dafater_dev`: الحالة والنسخة والـuuid واستجابة كل صف في `eta_submissions`؟ أو الدخول إلى بوابة المصلحة على preprod ومعرفة حالة المستندات المرسلة: `valid` أم `invalid`؟ | نعم، الآن. يحسم القسم 1 بدليل مادي في دقائق. | **لا** يحجب الدفعة أ. ويحجب الحكم النهائي على «ما نجح». |
| س-2 | المالك أو المصلحة | هل تقبل المصلحة اليوم **v0.9 بلا توقيع على الإنتاج** لهذا الممول، أم v1.0 الموقَّعة إلزامية؟ | الافتراض العملي: v1.0 الموقَّعة إلزامية على الإنتاج، وv0.9 للتجربة فقط. | **يحجب الإنتاج** لا البناء. |
| س-3 | المالك | ما صيغة شهادة eSeal: ملف PFX أم USB token؟ ومن الجهة المُصدِرة؟ | توقُّع USB token؛ نطلب شهادة تجريبية. | **يحجب الدفعة ب**، ومنه اختيار تنفيذ المُوقِّع. |
| س-4 | المالك | هل يوافق على أن يحدث التوقيع **على المضيف المحلي** عند العميل، وألا يحفظ المورّد ختم أي عميل على خادم مركزي؟ | نعم (4-د). | **يحجب الدفعة ب** (القرار المعماري). |
| س-5 | المالك | العميل المتوقع: تجزئة عامة أم **مطعم أو مقهى** (نوع إيصال مستقل)؟ وكم نقطة بيع؟ وهل يعمل دون اتصال؟ | ابدأ بالفاتورة B2B، ثم نوع الإيصال المطابق لنشاط أول عميل. | **يحجب الدفعة ج.** |
| س-6 | المحاسب | الرمز الفرعي للقيمة المضافة 14% القياسية: `V009` (نحن) أم `V001` (Excel)؟ ورمز المعفى `V003`؟ | حسمه من جدول رموز المصلحة الرسمي ومن المحاسب. | يحجب الاختبارات الذهبية للضريبة. |
| س-7 | المحاسب | هل الأصناف مسجلة بأكواد GS1 أم EGS لدى المصلحة؟ ومن يسجل EGS؟ وهل الكود المولَّد `EG-{reg}-{code}` مقبول قبل تسجيله؟ | لا إرسال لصنف بلا كود مسجَّل. | **يحجب الدفعة ب** (أكواد حقيقية). |
| س-8 | المحاسب | حد المستلم الفرد في **الفاتورة**: هل هو 150,000 جنيه كما في الإيصال؟ والرقم القومي 14 رقماً؟ | اعتمد 150,000 مؤقتاً قابلاً للضبط. | لا (قيمة قابلة للضبط). |
| س-9 | المحاسب | هل يحتاج العميل ضرائب الجدول T2/T3 أو **الخصم من المنبع T4**؟ وكيف يُعامَل خصم الفاتورة الكلي: `extraDiscountAmount` أم توزيع على البنود؟ | ابدأ بالقيمة المضافة وحدها، مع بنية تسمح بعدة ضرائب. | لا للدفعة أ. |
| س-10 | المالك | ما مهلة الإلغاء النافذة، وسياسة الإلغاء مقابل الإشعار الدائن؟ | تُقرأ المهلة من واجهة نوع المستند، ولا تُكتب يدوياً. | لا. |
| س-11 | القائد | هل يُضبط `providerServiceConformant` لمصر على `false` الآن (القسم 3)؟ | نعم، تغيير من سطرين مع اختبار. | لا. **يوصى به قبل أي عميل.** |

**ما يحجب البناء بالاسم:**
- الدفعة أ: **لا شيء**.
- الدفعة ب: **س-3 وس-4 وس-7**، مع بيانات الدخول والشهادة التجريبية.
- الدفعة ج: **س-5**، مع وسم B2C وتسجيل الأجهزة.
- الإنتاج: **س-2**.

## 7. [لم أتحقق]

1. **قاعدة Excel_ERP `dafater_dev`:** لم أستعلمها، فالتشغيل ممنوع. حكم «ما نجح» استنتاج من الكود والقرائن، والفصل فيه بـس-1.
2. **صفحات الدليل الرسمي التي لم أقرأها:**
   - Credit Note v1.0 وDebit Note v1.0: هل `references` إلزامي وما شكله؟
   - Get Document (`/raw`): هل يعيد `status` و`validationResults`؟
   - Get Submission: اسم حقل الحالة.
   - Document Validation Rules: معادلات المجاميع.
   - جدول الرموز: أنواع الضرائب والرموز الفرعية والوحدات والأنشطة.
   - Receipt Issuance FAQ: خوارزمية `uuid` الإيصال.
   - Coffee & Restaurant Receipt v1.2.
   - Standard Error Response.
   - Release Notes: هل أُعلن إيقاف v0.9.
   - ملفات الأمثلة (`one-doc.json` وغيرها) ومجموعة Postman: ومنها اسم حقل نوع التوقيع، `type` أم `signatureType`.
3. **سلوك البوابة الفعلي** في حالات لا يحسمها نص: هل تقبل الاعتماد في جسم الطلب بدل ترويسة Basic، والقاعدة `/api/v1` بدل `/api/v1.0`، و`internalID`/`branchID` بحالة أحرف مختلفة، وأجزاء الثانية في `dateTimeIssued`، وv0.9 على الإنتاج.
4. **حد حجم الدفعة** الرقمي، فهو غير منشور. و**حد المستلم الفرد في الفاتورة**: 150,000 مذكور رسمياً في الإيصال فقط. ورقم الـ14 خانة للرقم القومي من إفادة المالك.
5. **قاعدة كود الصنف `EG-…`** لم تظهر في الصفحات المقروءة.
6. **توافر مكتبة CMS/CAdES ناضجة في Dart** وتوافر PKCS#11 على منصات المضيف: معرفة عامة لم تُفحص.
7. **مراجع من كود Excel لم أُعِد فتحها سطراً بسطر:** `settings_service.py:262` (حفظ السر صريحاً)، و`paths.py:50,58`، و`sales_invoice_card_page.py:725-734` (طلب كلمة المرور)، و`main_window.py:317`، و`conftest.py:383-425`، ونماذج Excel وترحيلاته 010 إلى 012، و`test_eta_certificate_service.py`.
8. **مراجع من كودنا لم أُعِد فتحها سطراً بسطر:**
   - `einvoice_gate.dart:138,167-169`
   - `drift_e_invoice_repository.dart:16-77`
   - `e_invoicing_dao.dart:153-172,319-323,845-851`
   - `e_invoice_service_wrapper.dart:91-113,203-216`
   - `permission_codes.dart:691-697`
   - `einvoice_country_profile_test.dart:52-65`
   - أسطر الحارس `pre_gen_raw_columns_guard_test.dart:135-146`
   - `e_invoicing_tables.dart:9-27`
   - `e_invoice_submission_worker.dart:172`

   أما الأسطر التي أعدت فتحها بنفسي فهي: `eta_service.dart:160-539`، و`country_profile.dart:115-209`، و`e_invoice_submission_worker.dart:1-145`، و`e_invoicing_dao.dart:725-793`، و`product_tables.dart:7-19`، و`raw_columns_expected.txt:1-60`، و`eta_service.py:580-639,760-849,1015-1144`، و`.git/logs/HEAD`.
9. **واجهة عرض أسباب الإبطال** في شاشات الفوترة عندنا: لم أفحصها.
10. **صحة رابط QR** `invoicing.eta.gov.eg/documents/{uuid}/share/{longId}` رسمياً.
11. ~~لقطتا WhatsApp في `D:\Excel_ERP\uploads\`~~: فتحتهما. الأولى تصميم للوحة رئيسية لنظام «دفاترك»، والثانية أيقونات وحدات منها «الفاتورة الإلكترونية». **لا أثر لإرسال فيهما.**
