# DEL-1: حذف الأصناف من شاشة الأصناف

الفرع `lane/del1` من `de508e5c2`. لا commit ولا push. لا تغيير في المخطط ولا في `database.dart`.

**الحالة:** شغّل القائد `build\verify.ps1`، ثم أُغلقت الإخفاقات الثلاثة (انظر «إغلاق» أدناه).

## إغلاق: ما فشل في تشغيل القائد

1. **«every kind of use refuses the delete…»** (SQLite وPostgreSQL): عيب في الاختبار. `db.deleteProduct(id)` كان يبدأ ثم ينتظر `expectLater` قراءة اسم الصنف، فيصل الرفض ولا ملتقط له. الاسم يُقرأ الآن قبل الحذف. التوقعات نفسها لم تتغير.
2. **«a deleted product is not sold and reports inactive, not missing»** (شاشتا المسح): عيب في المنتج أدخله هذا الفرع. `getProductAnyStatusByBarcode` صارت تستبعد المحذوف فقالت الشاشة «غير موجود». هي تشخيص فقط (لا بيع ولا تفرّد)، فصارت ترى المحذوف أيضاً، ومعه باركوداته البديلة وباركودات وحداته المختومة. الصنف غير المحذوف مقدَّم عليه. توقع اختبار المسح لم يتغير.
   - عُدّل توقعان كتبهما هذا الفرع (`product_deletion_cases.dart` و`barcode_canonical_resolver_test.dart`): التشخيص كان يُنتظر منه `null`. البيع (`getProductByBarcode`) والتفرّد (`barcodeExists`) ما زالا لا يريان المحذوف.
3. **`i18n_runtime_safety_test.dart`**: `_usageSources` كان `final` على المستوى الأعلى وفيه `tr()`، فصار getter.

**ملاحظة للمالك:** رسالة المسح تقول «يرجى تفعيله من شاشة الأصناف»، والمحذوف لا يظهر هناك. هذا سلوك سابق أُبقي كما طُلب؛ رسالة خاصة بالمحذوف تحتاج قراراً.

## ما كان خطأ

1. الفحص القديم يرى فواتير البيع والشراء وحركات المخزون فقط.
2. الحذف الجماعي يعرض «تم الحذف بنجاح» دائماً، ولو لم يُحذف شيء.
3. الحذف الفردي المرفوض يعرض «فشل حذف الصنف» بلا سبب.
4. جهاز العميل بلا اتصال كان يخفي الصنف محلياً ويضع الحذف في الطابور. فإن رفضه الرئيسي لاحقاً بقي الصنف مخفياً على ذلك الجهاز وحده.
5. الحذف على الرئيسي كان يصل بقية الأجهزة بـ`deleted_at` فقط وتبقى `is_active = 1`، فيبقى الصنف معروضاً للبيع والمنتقيات هناك.
6. جهاز جديد (مزامنة كاملة) يرى المحذوف صنفاً «معطَّلاً» في شاشة الأصناف.
7. الباركود المحذوف كان محجوزاً برسالة تطلب «استرجاع الصنف»، ولا توجد وسيلة استرجاع. والكود المحذوف كان يعيد معرّف الصنف المحذوف عند الإضافة من الخادم أو العميل.
8. زر الحذف في اللوحة وفي الشريط الجماعي بلا فحص `products_delete` في الواجهة.

## القاعدة الواحدة

`lib/data/database/product_deletion.dart`: الدالة `findProductUsages` تعيد السبب بالعربية، و`deleteUnusedProduct` تفحص وتحذف في معاملة واحدة. كل المسارات تمر بها. مثال الرسالة:

> لا يمكن حذف الصنف «…» لأنه مستعمل في: عرض سعر رقم Q-1، طلب طاولة «طاولة 7». يمكنك تعطيله بدلاً من حذفه.

### يمنع الحذف (أي حالة، ومنها المسودة والملغى)

| المجموعة | الجداول |
|---|---|
| مبيعات | `sales_invoice_items`، `quotation_items`، `sales_order_items`، `delivery_note_items`، `held_order_items` |
| مشتريات | `purchase_invoice_items`، `purchase_order_items`، `landed_cost_allocations` |
| مطعم | `table_order_items`، `work_order_items` |
| تصنيع | `bill_of_materials`، `bom_components`، `manufacturing_orders` (عبر الوصفة)، `sale_bom_consumptions`، `butchery_orders`، `butchery_order_lines`، `butchery_templates`، `butchery_template_lines` |
| تسعير | `price_list_items`، `offer_items` |
| مخزون | `stock_movements` (ومنه «رصيد افتتاحي»)، `inventory_bond_items`، `stock_requisition_items`، `stock_audit_items`، `cycle_count_items`، `product_batches`، `wh_mobile_doc_lines` |
| رصيد غير صفري | `inventory_balances`، `location_stock`، `products.current_stock` |
| داخل JSON | `m1_pos_holds.payload_json`، `cloud_sync_documents.payload` (بـ`productGlobalId`)، `sync_outbox.payload` (غير المُرسل)، `supplier_claims.lines_json` (بالاسم فقط، فهو كل ما يُخزَّن) |

الوصفة وقالب التقطيع وسطر قائمة الأسعار تتوقف عن المنع إذا أُزيلت (`deleted_at`). أمر التصنيع يبقى مانعاً.

### تعريف تابع يذهب مع الصنف

- يُختم بـ`deleted_at`: `product_barcodes`، `product_units`، `warehouse_prices`.
- يُهمل: `product_locations`، `product_modifier_groups`، وأرصدة صفرية، والصورة والتصنيف والمستودع (أعمدة على الصنف نفسه).

### فُحص ولا يحتاج منعاً مستقلاً

- `return_drafts.lines_json`: مفاتيحه أسطر الفاتورة الأصلية، وهي تمنع.
- `activity_logs` و`field_audit_logs` و`sync_conflict_log` و`processed_messages` و`e_invoice_submissions`: سجل أو نسخة من مستند مشمول.
- لا يوجد مفتاح في `settings` يخزّن معرّف صنف.

## الجداول الجديدة في مخطط 203

`combo_items` و`product_channels` و`product_stations` ليست في هذا الفرع. بعد الدمج أضف في `product_deletion.dart`:

- `combo_items`: إلى `_usageSources` (الصنف جزء من وجبة، فيمنع). إن كان فيه عمودان للصنف (الأب والمكوّن) فافحصهما معاً.
- `product_channels` و`product_stations`: إلى `kProductDependentTables`.

`test/structural/product_reference_tables_classified_test.dart` يفشل حتى تُصنَّف، بشرط أن يكون اسم العمود `…product_id` أو `raw_material_id`. إن سُمّي غير ذلك فوسّع `_productColumn` في الاختبار.

## سلوك كل مسار

| المسار | السلوك الآن |
|---|---|
| فردي | السبب يظهر داخل نافذة الحذف وتبقى مفتوحة |
| جماعي | لا يتوقف عند الممنوع؛ نافذة «حُذف N، وتعذّر حذف M» مع سبب كل صنف |
| `DELETE /api/products/<id>` | 403 بلا صلاحية، 409 `PRODUCT_IN_USE` بالسبب، 200 عند الحذف (والتكرار 200) |
| `PUT` على صنف محذوف | 409 `PRODUCT_DELETED` |
| العميل | يفحص مستنداته، ثم يسأل الرئيسي، ولا يخفي الصنف إلا بعد موافقته. بلا اتصال: يُرفض برسالة ولا يدخل الطابور |
| إعادة الإضافة | نفس الكود والباركود يعملان من الشاشة والعميل والخادم |
| التزامن | على PostgreSQL يُقفل صف الصنف `FOR UPDATE`، فينتظر الحذف أي مستند يُحفظ الآن ثم يراه |

## قرارات تحتاج علم المالك

- **الحذف من جهاز عميل يتطلب اتصالاً بالرئيسي.** كان يُقبل بلا اتصال.
- **الباركود والكود يتحرران بعد الحذف.** اختبار `barcode_canonical_resolver_test.dart` كان يثبّت العكس فعُدّل.
- **صنف له رصيد بلا حركة (استيراد قديم) لا يُحذف.** `pos_barcode_lookup_at_scale_test.dart` كان يحذف صنفاً رصيده 100، فصُفّر رصيده فيه أولاً.

## ما تحقق فعلاً

بعد إصلاحات الإغلاق (بلا `flutter_serial`، من داخل الشجرة):

- الملفات الفاشلة والجديدة، ثمانية ملفات (`--timeout=2x`): ‏55 ناجحة.
- `test/structural` مع 73 ملفاً اسمها `product|bulk|delete|barcode` (`--timeout=8x`): ‏1740 ناجحة، 16 متخطاة، `exit 0`.
- `product_deletion_pg_test.dart` على `picpos_qa_conam_del1` (`--run-skipped -j 1 --timeout=8x`): ‏9 ناجحة. محاولة سابقة بـ`2x` انقضت مهلتها (4 دقائق للاختبار) والمعالج عند 100% من تشغيلات أخرى.
- `dart analyze lib test`: `exit 2`، ‏441 ملاحظة وتحذيراً، لا أخطاء، ولا شيء منها في ملف غيّره الفرع.

من قبل الإغلاق:

- `verify_delivery.ps1`: `FAIL=0`.
- استعلام الفحص (31 مصدراً) نُفّذ على PostgreSQL فوق نسخة مخطط (بلا بيانات) في `picpos_qa_conam_del1`، وعلى SQLite بجداول لها أعمدة المخطط نفسها. على PostgreSQL بصفوف حقيقية أعاد عرض السعر والعرض الترويجي والافتتاحي والرصيد.
- على PostgreSQL: القفل انتظر معاملة مفتوحة (1.5 ث) ثم رأى سطرها.
- كل الجداول الـ32 ذات المفتاح الأجنبي إلى `products` على PostgreSQL مصنّفة.

## لم يُتحقق

- السويت الكاملة. وملفا PostgreSQL الآخران في `verify.ps1` (`raw_tables_parity`، `sync_delta_watermark`) لم يُعادا؛ لم يظهر لهما فشل مستقل في تشغيل القائد.
- لا دليل أن اختبارات الحذف كانت تفشل قبل تعديل المنتج.
- تطبيقات الهاتف نفسها: الخادم لا يعرض المحذوف لها، لكن لم أفحص إن كانت تمسح ما خزّنته سابقاً.

## حدود باقية

- بيع بدأ قبل الحذف ووصل بعده (سلة مفتوحة أو طابور جهاز آخر) يُسجَّل على صنف محذوف؛ الصف باقٍ فلا يضيع المستند.
- أجهزة سحبت حذفاً قديماً قبل هذا الإصلاح تبقى فيها `is_active = 1` لذلك الصنف حتى مزامنة كاملة.
- طلبات ضيوف QR في ذاكرة الخادم لا يراها الفحص؛ عند الاعتماد يُتخطّى الصنف المحذوف.

## الملفات

**مجمّدة مأذون بها (`lib/presentation/screens/**`):**
- `lib/presentation/screens/products/widgets/product_delete_dialog.dart`
- `lib/presentation/screens/products/widgets/products_bulk_action_bar.dart`

كلاهما ليس في `FROZEN_KEEP.txt`.

**جديدة:** `lib/data/database/product_deletion.dart`، `lib/services/product_delete_service.dart`، `lib/services/api/api_product_deletion.dart`.

**معدّلة:** `assets/i18n/en.json` (34 مفتاحاً)، `barcode_resolver.dart`، `inventory_dao.dart`، `product_barcode_units_dao.dart`، `product_crud_dao.dart`، `database_barrel.dart`، `sale_cost_resolver.dart`، `drift_product_repository.dart`، `products_controller.dart`، `product_detail_panel.dart`، `api_product_extras.dart`، `api_product_handler.dart`، `delta_pull_journal_soft_delete.dart`، `delta_pull_service.dart`، `guest_order_approval.dart`، `cwi_catalog_products.dart`، `soft_delete_flag.dart`، `product_sync_strategy.dart`.

**اختبارات جديدة:** `test/integration/product_deletion_test.dart`، `test/integration/product_deletion_client_test.dart`، `test/integration/_support/product_deletion_cases.dart`، `test/integration_pg/product_deletion_pg_test.dart`، `test/structural/product_reference_tables_classified_test.dart`، `test/widget/product_delete_permission_test.dart`، `test/widget/design_b/product_delete_button_test.dart`.

## التشغيل

```
powershell -NoProfile -File D:\PICPOS-lanes\del1\build\verify.ps1
powershell -NoProfile -File D:\PICPOS-lanes\del1\build\verify.ps1 -Only new
```

السجلات: `build\del1_new.log`، `del1_affected.log`، `del1_structural.log`، `del1_pg.log`. قسم PostgreSQL يعيد إنشاء مخطط `public` في `picpos_qa_conam_del1`.

---

<!-- ما يلي تقرير سابق لمهمة أخرى حملت الرمز نفسه (الالتزام 14d20f9be)، محفوظ بنصّه. -->

# DEL-1 — «حذف المحددة» في المشتريات

الأساس `05ad592ac`، فرع `lane/pay1`. لا commit ولا push. لا تغيير مخطط. لم يُعدَّل شيء تحت `lib/presentation/screens/**`.

## العيب (أُثبت قبل الإصلاح)

- حامل صلاحية `void_paid_invoice` كان يُرفض بـ`PermissionDeniedException` عند حذف فاتورة مدفوعة.
- الاستثناء يخرج من حلقة الشاشة دون التقاط، فلا رسالة.
- `DELETE /api/purchases/<id>` كان يعيد 403 لحامل الصلاحية (`Expected: <200> Actual: <403>`).

## الإصلاح

- `purchases_repository_impl.dart`: وسيط اختياري يعطي هوية المستخدم، ويُمرَّر `deletedBy` محلياً و`userId` إلى `submitVoidPurchase` على جهاز العميل.
- `repository_providers.dart`: الحقن من `authProvider`. يشمل الشاشة القديمة لأنها تستعمل المزود نفسه.
- `api_purchase_handler.dart`: `deletePurchase` يمرر مستخدم الجلسة. أما `postVoidPurchase` فكان صحيحاً.
- `purchases_picpos_screen.dart`: كل فاتورة تُحاول وحدها. عند أي رفض تظهر رسالة بعدد المحذوف وعدد المرفوض وسبب أول ثلاث، ولا يُعلن النجاح.
- `assets/i18n/en.json`: مفتاحان جديدان.
- البوابة نفسها لم تتغير.

## الاختبار

`test/integration/del1_purchase_batch_delete_test.dart` (4 حالات، شاشة ومستودع وقاعدة حقيقية):

- حامل الصلاحية يحذف فاتورة سُدِّدت بسند: رصيد المورد = حسابه في الأستاذ = `-1000`، والخزنة لا تتحرك بعد السند.
- بلا الصلاحية: المدفوعة تبقى `paid`، غير المدفوعة تُحذف، رسالة «حُذف 1 ورُفض حذف 1» بلا إعلان نجاح.
- `DELETE` من الخادم: 200 للحامل و403 لغيره.

## الفحوص

- ملف DEL-1: 4 ناجحة.
- ملف DEL-1 مع `purchase_void_reversal_gid_test` وثلاثة اختبارات للشاشة نفسها و`fix40_settled_invoice_test` و`purchase_cost_permission_test` و`test/structural`: ‏1281 ناجحة، 6 متخطاة، exit=0.
- `dart analyze lib`: ‏10 ملاحظات `info`، ليست في ملفاتي. ملف الاختبار: لا مشاكل.
- `verify_delivery.ps1`: ‏FAIL=0 بعد `-Fix` لملفين كانا CRLF على القرص وLF في الأساس. WARN واحد: 6 عمليات dart/flutter تعمل على الجهاز.
- لم تُشغَّل: السويت الكاملة، واختبارات PostgreSQL.

## المبيعات (بالقراءة فقط)

لا تحتاج تغييراً: `deleteInvoice` يمرر `userId` إلى `cancelInvoice`، و`sales_batch_action_bar.dart` يلتقط الرفض لكل فاتورة ويعدّه.

## ملاحظات لم أعالجها

- مسار الحذف المحلي لا يفحص `purchases_delete` (يُفحص في مسارات الخادم فقط)، فمن يصل إلى الشاشة يستطيع حذف فاتورة غير مدفوعة بالكامل. سلوك سابق.
- جهاز العميل (ليس المرآة): إن انقطع الخادم أو تأخر رده أكثر من 3 ثوانٍ تُعلَّم الفاتورة `voided` محلياً ويُعلن النجاح، وقد يرفضها الخادم لاحقاً. سلوك سابق. لا اختبار لمسار العميل هنا؛ تحققتُ منه بالقراءة.
- سبب الرفض يأتي من طبقة البيانات بالعربية حتى في الواجهة الإنجليزية.
