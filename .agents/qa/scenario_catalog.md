# كتالوج سيناريوهات الاختبار — PicPos ERP

> **الأساس:** `HEAD = da347c86` + جرد الأقسام في [module_inventory.md](<module_inventory.md>). كل سيناريو هنا يجب أن يُنفَّذ داخلياً قبل أي تسليم للمختبِر.
> **الرموز:**
> - **الأولوية:** P0 = عملية جوهرية يومية أو مالية (لا تسليم بفشلها) · P1 = مهمة غير يومية · P2 = تحسين/حالة نادرة.
> - **الوضع:** S مستقل · H خادم · C عميل/مرآة · W متصفح · P هاتف. (يُنفَّذ P0 على S وعلى زوج H+C على الأقل.)
> - **الآثار:** Δمخزون · قيد (مدين/دائن بأكواد `accountPurposes`) · خزنة/وردية · رصيد طرف · تقارير · صلاحية · سجل نشاط/تدقيق.
> - **الآلي:** مسار ملف الاختبار القائم إن وُجد؛ «جزئي:» إن غطّى جزءاً؛ **GAP** إن لم يوجد.
> - **قاعدة ثابتة لكل سيناريو مالي (تُفحص دائماً ولا تُكرر في كل سطر):** كل قيد متوازن (`ScenarioWorld.unbalancedEntries()` فارغة)، ومجموع ميزان المراجعة مدين = دائن، ورصيد بطاقة الطرف = رصيده في الأستاذ = آخر سطر في كشف حسابه، ورصيد الخزنة = صافي حركاتها = رصيد حسابها في الأستاذ.
> - الأرقام في الأمثلة: صنف A سعر 100 تكلفة 60 رصيد 50؛ صنف B سعر 80 تكلفة 50 رصيد 30؛ بلا ضريبة ما لم يُذكر.

---

## M. السيناريو الرئيسي — سلسلة التجزئة الكاملة (من رسالة المختبِر)

**MST-000 · P0 · الأوضاع: S، ثم H+C، ثم P (كاشير الهاتف للخطوات 4–8)** · الآلي: **GAP** (أجزاء متفرقة في `test/scenarios/sc_a_*`، `sc_c_*`، `sc_h_*`، `picpos_quick_return_cart_test.dart`، `exchange_settlement_test.dart` — لا سلسلة واحدة)

| خطوة | الإجراء | المتوقع والآثار الواجب التحقق منها |
|---|---|---|
| MST-001 | إنشاء مستودع «فرع 1/رئيسي» وموقع داخله | يظهر في `warehousesLocations` و`warehouseCard`؛ سجل نشاط |
| MST-002 | إنشاء صنف A (باركود، وحدة، سعر 100، تكلفة 60) وصنف B | يظهر في الأصناف والبحث في POS بالباركود والاسم |
| MST-003 | سند إدخال افتتاحي: A=50 و B=30 في المستودع | Δمخزون A+50 B+30؛ قيد مدين `1136` 4,500 / دائن `313` 4,500؛ بطاقة الصنف تعرض الحركة؛ تقرير المخزون بالقيمة 4,500 |
| MST-004 | إنشاء مستخدم بدور `كاشير` (من الأدوار الافتراضية) وربطه بالفرع | يدخل ويرى POS والفواتير وعروض الأسعار فقط حسب `RoleGrantMatrix['كاشير']`؛ لا يرى المحاسبة ولا الإعدادات ولا التكلفة |
| MST-005 | الكاشير يفتح وردية برصيد افتتاحي 500 | وردية مفتوحة مرتبطة بالفرع والمستخدم؛ الخزنة لم تتغير محاسبياً (الافتتاحي عهدة)؛ سجل فتح وردية |
| MST-006 | بيع نقدي 3×A + 2×B = 460 | Δمخزون A47 B28؛ قيد مدين خزنة 460 / دائن `4121` 460، ومدين `5211` 280 / دائن `1136` 280؛ متوقع الوردية +460؛ رقم فاتورة تسلسلي بلا فجوة؛ طباعة إيصال |
| MST-007 | بيع آجل لعميل «ع1» 2×A = 200 (حد ائتمان 1,000) | رصيد ع1 = 200؛ قيد مدين `1121` / دائن `4121`؛ لا أثر على النقدية |
| MST-008 | مرتجع جزئي من فاتورة MST-006: 1×A نقداً | Δمخزون A+1 (بالتكلفة 60 — التكلفة المتوسطة لا تتغير)؛ قيد مدين `4211` 100 / دائن خزنة 100، ومدين `1136` 60 / دائن `5211` 60؛ متوقع الوردية −100 ويظهر تحت «مرتجعات» **لا** «مصروفات»؛ لا يمكن إرجاع أكثر من المتبقي (2×A) |
| MST-009 | مرتجع كامل لفاتورة MST-007 الآجلة | رصيد ع1 = 0؛ Δمخزون A+2؛ قيد عكسي كامل؛ الفاتورة الأصلية لا تُلغى بعد المرتجع (الإلغاء مرفوض) |
| MST-010 | استبدال: إرجاع 1×B من MST-006 (معيب) وأخذ 1×A بدلاً منه، دفع الفرق 20 | الكاشير الأساسي يُطلب منه اعتماد مدير (`pos_exchange` غير ممنوحة)؛ Δمخزون B+1 (أو سند تالف إن عُلِّم معيباً) و A−1؛ قيدا مرتجع وبيع متوازنان؛ الخزنة +20 صافياً؛ مستندان مرتبطان |
| MST-011 | عمليات ممنوعة للكاشير: خصم يتجاوز المسموح، تعديل سعر، إلغاء فاتورة مدفوعة، فتح شاشة التقارير، بيع آجل فوق الحد، بيع بلا وردية بعد الإغلاق | كل منها يُرفض (أو يطلب اعتماد مدير) **بلا أي أثر** على المخزون/القيود/الخزنة؛ تُسجَّل المحاولة حيث ينطبق |
| MST-012 | إغلاق الوردية بعدّ نقدي فعلي = المتوقع (500+460−100+20 = 880) | فرق صفر بلا قيد فروقات؛ ملخص: مبيعات نقدية 560 (460 + 100 بديل الاستبدال)، مرتجعات نقدية 180 (100 + 80 المستبدَل)، مصروفات 0، آجل 200 ومرتجع آجل 200 خارج النقدية؛ ترحيل للخزنة المركزية إن كان مفعلاً |
| MST-013 | تكرار الإغلاق بعجز 20 (في نسخة ثانية من السيناريو) | قيد مدين `6217` 20 / دائن الخزنة؛ فوق حد 20 يُطلب اعتماد مدير (سياسة الفرق) |
| MST-014 | التحقق من التقارير | تقرير المبيعات اليومي: إجمالي 760 (460 + 200 + 100)، مرتجعات 380 (100 + 200 + 80)، صافي 380؛ تقرير الأرباح من الأستاذ متطابق؛ تقرير الورديات = ملخص الإغلاق؛ تقرير المخزون A=47 و B=29 (أو B=28 قابل للبيع + 1 تالف إن عُلِّم معيباً) بقيمة صحيحة؛ كشف ع1 (200 ثم 0) |
| MST-015 | التحقق المحاسبي | ميزان المراجعة متوازن؛ رصيد `4211` = 380؛ رصيد الخزنة في الشاشة = الأستاذ؛ لا قيود يتيمة |
| MST-016 | التحقق من الصلاحيات والتدقيق | سجل النشاط يعرض كل عملية باسم الكاشير والمدير المعتمِد؛ مسار التدقيق سليم (`audit_log_integrity_service`) |
| MST-017 | إعادة السيناريو كاملاً في وضع H+C (الكاشير على جهاز عميل) ثم على كاشير الهاتف | نفس الأرقام تماماً على الخادم؛ لا تكرار عند انقطاع الشبكة وإعادة الإرسال (globalId)؛ العميل يرى نفس الأرصدة بعد المزامنة |

---

## X. سيناريوهات التكامل بين الأقسام

| ID | P | الوضع | السلسلة والخطوات | المتوقع والآثار | الآلي |
|---|---|---|---|---|---|
| INT-001 | P0 | S,H+C | بيع ← مرتجع ← استبدال ← إغلاق وردية ← تقارير ← مطابقة حسابات (MST مختصر بأرقام مختلفة وضريبة 14%) | ضريبة المرتجع تُعكس من `2121`؛ صافي الضريبة في تقرير الضرائب = رصيد `2121`؛ الوردية والتقارير والأستاذ متطابقة | **GAP** |
| INT-002 | P0 | S,H+C | شراء آجل 10×A بتكلفة 72 ← تكلفة متوسطة ← بيع 5×A ← تقرير الهامش | مثال برصيد سابق 48×60: WAC = (48×60+10×72)/58 = 62.07؛ تكلفة البيع 5×62.07؛ تقرير الأرباح = مبيعات − تكلفة من الأستاذ؛ بطاقة الصنف تعرض التكلفة الجديدة | جزئي: `test/scenarios/sc_d_purchase_cycle_test.dart`، `test/integration/landed_cost_wac_e2e_test.dart` |
| INT-003 | P0 | S,H+C,P(مخازن) | تحويل مرحلي: طلب ← اعتماد مشرف ← إرسال ← استلام كامل/ناقص/تالف ← إغلاق | قبل الإرسال لا أثر؛ الإرسال: مصدر −، مدين `1138` / دائن `1136`؛ الاستلام: وجهة +، عكس `1138`؛ الناقص يبقى بالطريق حتى التسوية (عجز `6216`)؛ التالف سند تالف معلق؛ المستخدم بلا صلاحية اعتماد يُرفض | `test/integration/inventory_transfer_e2e_test.dart`، `staged_transfer_accounts_test.dart`، `wh_transfer_damaged_receive_test.dart` (واجهة سطح المكتب: جزئي `test/widget/picpos_stock_transfer_test.dart`) |
| INT-004 | P0 | S,H+C,P | سلسلة حد الائتمان: عميل حد 1,000 ← آجل 800 ← آجل 300 (يُرفض) ← سند قبض 200 ← آجل 300 (يُقبل) ← مرتجع 100 ← آجل 400 (حدّي = 1,000 يُقبل) ← مدير بـ`override_credit_limit` يتجاوز | الرفض بلا أي أثر؛ التجاوز يُسجَّل `CREDIT-OVERRIDE`؛ يُختبر من POS وفاتورة A4 وطلب البيع والطاولة وكاشير الهاتف والكاش فان | جزئي: `test/unit/critical_financial_ops_gate_test.dart:215` (فاتورة A4 فقط) |
| INT-005 | P0 | S,H+C | طاولة: فتح طاولتين ← طلبات للمطبخ ← دمج (مع خصم المصدر) ← إضافة صنف بعد الدمج ← تقسيم بالأشخاص ← دفع | KDS يستقبل الفروق فقط؛ الخصم ينتقل؛ مجموع الفواتير المقسمة = الإجمالي؛ مخزون/قيود كبيع عادي؛ الطاولات تتحرر | جزئي: `test/integration/table_merge_checkout_flow_test.dart`، `table_bill_split_persons_flow_test.dart`، `test/unit/table_merge_discount_test.dart` |
| INT-006 | P1 | S,H+C | تصنيع: BOM لمنتج P (2×خامة R) ← أمر ← بدء (صرف) ← إكمال مع تكلفة إضافية ← بيع P ← إلغاء أمر آخر في `in_progress` | R − عند البدء (مدين `1133` / دائن `1131`)؛ P + عند الإكمال بتكلفة = خامات + إضافي (مدين `1136` / دائن `1133` + `5138`)؛ تكلفة بيع P = WAC؛ الإلغاء يعكس | جزئي: `test/integration/manufacturing_production_e2e_test.dart`، `picpos_bom_sale_endtoend_cogs_test.dart` |
| INT-007 | P1 | S,H+C | ولاء: برنامج (نقطة لكل 10) ← بيع 460 لعميل ← مرتجع 100 ← استبدال نقاط في بيع لاحق ← إلغاء فاتورة | منح 46 نقطة؛ **المتوقع المطلوب:** خصم 10 عند المرتجع، والاستبدال يخفض الإجمالي وينقص الرصيد، والإلغاء يعكس (السلوك الحالي: منح فقط — يُسجَّل عيباً حتى قرار المالك) | **GAP** |
| INT-008 | P0 | S,H+C | إقفال فترة: بيع وشراء ومرتجع في الشهر ← إقفال الفترة ← محاولات بيع/إلغاء/شراء/سند بتاريخ داخلها ← إعادة فتح بصلاحية ← إقفال سنة وقيد إقفال | كل محاولة داخل الفترة المقفلة تُرفض بلا أثر؛ إعادة الفتح تُسجَّل في التدقيق؛ قيد الإقفال يصفّر الإيرادات والمصروفات إلى `313` مرة واحدة | جزئي: `test/scenarios/sc_j_fiscal_period_test.dart`، `test/integration/fiscal_year_close_e2e_test.dart`، `fiscal_close_no_double_balance_test.dart` |
| INT-009 | P0 | S,H+C | عرض سعر ← تعديل أصنافه ← تحويل لفاتورة آجلة ← نقرة تحويل مكررة ← مرتجع جزئي | فاتورة واحدة فقط مرتبطة؛ العرض «محوَّل» ولا يُحوَّل ثانية؛ الأسعار والخصم والضريبة منقولة؛ رصيد العميل صحيح | جزئي (غير ملتزم): `test/scenarios/qa_quotation_conversion_test.dart` |
| INT-010 | P0 | S,H+C | شراء ← مرتجع مشتريات نقدي (وردية مفتوحة) ← إلغاء المرتجع ← تقرير المورد | مخزون −/+؛ المورد والخزنة والقيود تعود كما كانت؛ الإلغاء الثاني مرفوض؛ يظهر في السجل بحالة ملغى | جزئي (غير ملتزم): `test/integration/purchase_return_cancel_test.dart`؛ `purchase_return_cash_refund_owner_scenario_test.dart` |
| INT-011 | P1 | S,H+C | حجز بعربون 100 ← حضور ← فوترة الحجز بأصناف ← خصم العربون | العربون: مدين خزنة / دائن `2134`؛ الفوترة تحوّل العربون من `2134` إلى العميل/الإيراد؛ المخزون ينقص لما هو صنف مخزني | جزئي: `test/unit/booking_deposit_money_test.dart`، `audit_b_acc004_booking_deposit_test.dart` |
| INT-012 | P0 | H+C,P | انقطاع الشبكة أثناء بيع من العميل/الهاتف ← إعادة المحاولة ← عودة الاتصال | لا تكرار للفاتورة ولا للمخزون ولا للخزنة (globalId)؛ outbox يُفرَّغ؛ الفاتورة تظهر على الخادم مرة واحدة | جزئي: `test/scenarios/sc_n_api_sale_test.dart` (تكرار globalId)، `test/integration/websocket_outbox_drain_test.dart`، `mobile_pos/test/pos_offline_sale_test.dart` |
| INT-013 | P1 | S | صلاحيات عبر الأقسام: سحب `sales_return_view` من دور ← محاولة الوصول للشاشة وللمسار المباشر والـAPI | الشاشة مخفية؛ الفهرس المباشر مرفوض؛ الـAPI يرد 403؛ لا أثر | جزئي: `test/scenarios/sc_l_permissions_test.dart`، `test/unit/permissions/screen_access_resolver_test.dart` |
| INT-014 | P1 | S,H+C | فاتورة إلكترونية: بيع ← إرسال ← مرتجع ← إشعار دائن ← إلغاء | الحالات تتتابع؛ الإشعار الدائن يشير للأصل؛ لا إرسال مكرر | جزئي: `test/integration/einvoice_end_to_end_test.dart`، `einvoice_creditnote_sweeper_test.dart` |
| INT-015 | P1 | S | جرد: خطة ← عدّ أعمى من تطبيق المخازن ← اعتماد الفروقات ← تقرير المخزون | فائض: مدين `1136` / دائن `4317`؛ عجز: مدين `6216` / دائن `1136`؛ الأرصدة = المعدود | جزئي: `test/integration/cycle_count_e2e_test.dart` |

---

## 1. SAL — نقطة البيع

| ID | P | الوضع | المتطلبات والخطوات | المتوقع والآثار | الآلي |
|---|---|---|---|---|---|
| SAL-001 | P0 | S,H+C,P | وردية مفتوحة؛ بيع نقدي 3×A | مخزون A47؛ قيد مدين خزنة 300 / دائن `4121`، مدين `5211` 180 / دائن `1136`؛ خزنة +300؛ رقم تسلسلي | `test/scenarios/sc_a_cash_sale_cycle_test.dart` |
| SAL-002 | P0 | S | بيع بضريبة 14% | إجمالي 342، دائن `2121` 42؛ تقرير الضرائب | `test/scenarios/sc_a_cash_sale_cycle_test.dart` |
| SAL-003 | P0 | S,H+C | بيع آجل لعميل ثم سندا قبض 200 و300 | رصيد 500→300→0؛ يطابق القيود والكشف | `test/scenarios/sc_b_credit_sale_receipts_test.dart` |
| SAL-004 | P0 | S | دفع متعدد (نقدي 200 + بطاقة 160) | قيدان على خزنتين؛ تقسيم صحيح في الوردية (نقدي/بنك) | جزئي: `test/unit/split_payment_validation_test.dart` |
| SAL-005 | P0 | S,H+C | (استثنائي) بيع نقدي بلا وردية مفتوحة | رفض برسالة واضحة؛ لا أثر | `test/scenarios/sc_h_shift_test.dart` |
| SAL-006 | P0 | S | (استثنائي) بيع كمية > الرصيد مع سياسة منع السالب ثم مع السماح | منع بلا أثر / قبول برصيد سالب حسب `stock_shortage_policy` في S **وفي H+C** | جزئي: `test/integration/e2e_scenarios_test.dart` (Scenario 5)؛ مسار الخادم **GAP** |
| SAL-007 | P0 | S | خصم سطر وخصم فاتورة ضمن الصلاحية، ثم خارجها | داخلها: قيد خصم `4212` أو صافي حسب الإعداد؛ خارجها: طلب اعتماد مدير، الرفض بلا أثر | جزئي: `test/integration/api_sale_price_discount_guard_test.dart`، `test/unit/server_price_discount_guard_test.dart` |
| SAL-008 | P1 | S | تعديل السعر يدوياً بصلاحية `pos_price_edit` وبدونها | بدونها يُطلب اعتماد؛ السعر الجديد في القيد | جزئي: `test/unit/server_price_discount_guard_test.dart` |
| SAL-009 | P0 | S,H+C | تعليق طلب ← بيع آخر ← استئناف المعلق ← دفع | السلة تُستعاد كاملة؛ لا حجز مخزون أثناء التعليق إلا حسب الإعداد؛ حذف المعلق بصلاحية | `test/integration/held_order_resume_test.dart`، `test/unit/hold_order_usecase_test.dart` |
| SAL-010 | P0 | S | باركود ميزان (وزن/سعر مضمَّن) + صنف بوحدة كرتونة | الكمية/السعر من الباركود؛ الوحدة تحوّل للأساس في المخزون | `test/services/scale_barcode_handler_test.dart`، `test/unit/barcode_canonical_resolver_test.dart`، `test/unit/product_unit_sale_price_test.dart` |
| SAL-011 | P1 | S | تقريب الإجمالي مفعل (فاتورة 99.97 تدفع 100) | الفاتورة بإجماليها الحقيقي؛ الفرق سطر `4319`؛ القيد متوازن | جزئي: GAP على السلسلة (يوجد تعليق في المنسق 821+) |
| SAL-012 | P1 | S | عرض ترويجي (اشترِ 2 والثالث بخصم) | تطبيق تلقائي؛ تاريخ الانتهاء شامل؛ سطر يدوي محمي | `test/unit/pos_offers_known_defects_repro_test.dart`، `offer_end_date_inclusive_test.dart` |
| SAL-013 | P1 | S | بيع توصيل بشركة توصيل (الدفع للشركة) | يتحول آجلاً على الشركة؛ رسوم توصيل `414` | جزئي: `test/unit/receipt_totals_delivery_fee_test.dart` |
| SAL-014 | P0 | S | (ممنوع) كاشير يحذف سطراً/يمسح السلة/يغير الكمية بلا صلاحية | طلب اعتماد مدير؛ **ويجب** أن يُرفض أيضاً عبر API (36 كوداً واجهة فقط اليوم) | جزئي: اختبارات `task_*_permission_gate`؛ الخادم **GAP** |
| SAL-015 | P1 | S | تبديل المستخدم و«وضع المدير» أثناء سلة مفتوحة | السلة تبقى؛ العملية تُسجَّل باسم المنفذ الفعلي | GAP |
| SAL-016 | P1 | S | ضغط «دفع» مرتين بسرعة | فاتورة واحدة | جزئي: `test/scenarios/sc_n_api_sale_test.dart` (API) — الواجهة GAP |
| SAL-017 | P0 | S | بيع صنف له BOM (استهلاك تلقائي) | الخامات تنقص؛ تكلفة البيع = تكلفة BOM | `test/integration/picpos_bom_sale_endtoend_cogs_test.dart` |
| SAL-018 | P2 | S | عميل لمرة واحدة بالاسم والهاتف | يظهر على الإيصال؛ لا يُنشئ طرفاً دائماً إلا بالخيار | GAP |
| SAL-019 | P1 | S | طباعة الإيصال بلا طابعة/طابعة مفصولة | الفاتورة محفوظة؛ رسالة واضحة؛ إعادة طباعة لاحقة | جزئي: اختبارات `print_decision` |
| SAL-020 | P0 | S | فاتورة بـ 150 سطراً | الحفظ < 3 ث؛ الطباعة كاملة بلا اقتطاع | جزئي: `test/helpers/long_invoice_harness.dart` + `test/perf/*` |

## 2. SIV — فواتير المبيعات (A4)

| ID | P | الوضع | المتطلبات والخطوات | المتوقع والآثار | الآلي |
|---|---|---|---|---|---|
| SIV-001 | P0 | S,H+C | إنشاء فاتورة A4 آجلة بأصناف وضريبة وخصم | كآثار SAL-003؛ تظهر في القائمة بالمبالغ (لمن يملك `sales_amounts_view`) | `test/widget/sales_invoice_form_test.dart` |
| SIV-002 | P0 | S,H+C | إلغاء فاتورة غير مدفوعة | عكس المخزون والقيود ورصيد العميل؛ الحالة «ملغاة» | `test/integration/void_deferred_sale_reversal_test.dart` |
| SIV-003 | P0 | S | (ممنوع) إلغاء فاتورة مدفوعة بلا `void_paid_invoice` | رفض `PermissionDeniedException`؛ لا أثر | `test/scenarios/sc_l_permissions_test.dart` |
| SIV-004 | P0 | S,H+C | (ممنوع) إلغاء فاتورة لها مرتجع حي | رفض (409 من الـAPI) | `test/integration/sales_void_blocked_by_return_api_test.dart` |
| SIV-005 | P0 | S | تعديل فاتورة (كمية) مجاز | قيد عكسي + قيد جديد؛ المخزون بالفرق | `test/phase1/quick_return_and_edit_reversal/quick_return_and_edit_reversal_test.dart` |
| SIV-006 | P1 | S | (ممنوع) تعديل فاتورة مقفلة بلا `modify_locked_invoice` | رفض | `test/unit/critical_financial_ops_gate_test.dart` |
| SIV-007 | P1 | S | رفع إجمالي فاتورة نقدية مدفوعة عند التعديل | السلوك حسب قرار المالك (اليوم: ذمة على «عميل نقدي») — يُوثَّق | GAP |
| SIV-008 | P1 | S | إلغاء آجلة بعد تحصيل جزئي (VOID-02) | رصيد الطرف = الأستاذ | `test/phase4/credit_void/credit_void_after_receipt_test.dart` |
| SIV-009 | P1 | S | حذف دفعي لعدة فواتير بعضها مرفوض | يستمر ويعرض أسباب الرفض لكل فاتورة | جزئي (commit c655bf55) — GAP على PicPos |
| SIV-010 | P1 | S | طباعة A4 بالقالب المربوط | القالب الصحيح؛ لا تعليق (مهلة 30ث) | `test/unit/*invoice_list_print*` (جزئي) |

## 3. QUO — عروض الأسعار وطلبات البيع

| ID | P | الوضع | المتطلبات والخطوات | المتوقع والآثار | الآلي |
|---|---|---|---|---|---|
| QUO-001 | P0 | S,H+C | إنشاء عرض سعر بأصناف وخصم | رقم واحد ثابت يظهر في الرسالة والقائمة والطباعة والسجل؛ لا أثر على المخزون/القيود | GAP (الرقمان المختلفان: انظر T02) |
| QUO-002 | P0 | S,H+C | تعديل أصناف عرض مسودة (إضافة/حذف/تغيير كمية) | تُحفظ وتظهر عند إعادة الفتح | جزئي: `test/data/daos/quotations_dao_test.dart` — الواجهة GAP |
| QUO-003 | P0 | S,H+C | تحويل عرض إلى فاتورة نقدية | لا تعليق؛ فاتورة واحدة؛ العرض «محوَّل» ومربوط | جزئي (غير ملتزم): `test/scenarios/qa_quotation_conversion_test.dart` |
| QUO-004 | P0 | S,H+C | (استثنائي) نقرة تحويل مكررة/تحويل عرض محوَّل | يعيد الفاتورة نفسها أو يرفض؛ لا فاتورة ثانية | جزئي (غير ملتزم): نفس الملف |
| QUO-005 | P0 | H+C | (استثنائي) التحويل والخادم متوقف | الفاتورة إما تُحفظ في الطابور وتُربط لاحقاً أو تُرفض كلها — لا حالة نصفية | GAP |
| QUO-006 | P1 | S | (ممنوع) تعديل/حذف عرض محوَّل | رفض | GAP |
| QUO-007 | P1 | S | صنف في العرض حُذف أو تغيّر سعره قبل التحويل | رسالة؛ يُستخدم سعر العرض أو الحالي حسب القرار | GAP |
| QUO-008 | P1 | S | انتهاء صلاحية العرض | لا يحوّل بعد الانتهاء أو يحذّر | GAP |
| QUO-009 | P1 | S(unified) | طلب بيع بحجز مخزون ثم تحويل (ثم ضغطة تحويل ثانية) | الحجز يُحرَّر عند التحويل؛ رقم `SO-` فريد؛ فاتورة واحدة؛ **المنفذ في الفاتورة والسجل = المستخدم الحالي** (عند HEAD: أول مستخدم في الجدول) | GAP عند HEAD (غير ملتزم: `test/scenarios/qa_sales_order_flow_test.dart` حسب `sales_order_flow.md`) |
| QUO-010 | P1 | S(unified) | (استثنائي) حذف طلب بيع ثم إنشاء جديد / جهازان | لا تكرار للرقم (`count(*)+1` اليوم) | GAP |
| QUO-011 | P1 | S | طلب بيع لعميل فوق حد الائتمان | رفض أو تجاوز بصلاحية | GAP (الحارس `sales_orders_dao.dart:83`) |
| QUO-012 | P2 | S | طباعة عرض السعر بالقالب | القالب الصحيح والرقم الصحيح | GAP |

## 4. RET — المرتجعات والاستبدال

| ID | P | الوضع | المتطلبات والخطوات | المتوقع والآثار | الآلي |
|---|---|---|---|---|---|
| RET-001 | P0 | S,H+C | مرتجع جزئي 2 من 5 لفاتورة نقدية من شاشة المرتجعات | مخزون +2؛ خزنة −200؛ قيد مدين `4211` / دائن خزنة؛ التكلفة ثابتة؛ صافي الإيراد 300 | `test/scenarios/sc_c_sales_return_void_test.dart` |
| RET-002 | P0 | S | مرتجع فاتورة آجلة | رصيد العميل ينقص ويطابق الكشف؛ لا نقد | `test/scenarios/sc_c_sales_return_void_test.dart` |
| RET-003 | P0 | S | مرتجع كامل | كل الأرصدة كما قبل البيع | `test/scenarios/sc_c_sales_return_void_test.dart` |
| RET-004 | P0 | S | (ممنوع) إرجاع أكثر من المتبقي بعد مرتجعات سابقة | رفض بلا أثر (سقف تراكمي) | جزئي: `test/unit/purchase_return_over_return_guard_test.dart` (للمشتريات)؛ مبيعات: `test/audit_repro/sales_purchases/c_returns_void_edit_audit_test.dart` |
| RET-005 | P0 | S,H+C | عرض مستند مرتجع من السجل، ثم إلغاؤه | التفاصيل صحيحة؛ الإلغاء يعكس كل الأثر؛ الإلغاء الثاني مرفوض | `test/scenarios/sc_c2_cancel_sales_return_test.dart` |
| RET-006 | P0 | S | مرتجع نقدي ثم ملخص المصروفات وإغلاق الوردية | يظهر تحت «مرتجعات» لا «مصروفات»؛ المصروف الحقيقي لا يتأثر | جزئي (غير ملتزم): `test/scenarios/qa_sales_return_accounting_test.dart` |
| RET-007 | P0 | S | مرتجع سريع من POS باختيار الفاتورة ثم مسح باركود | يُحمّل بنودها بالمتاح؛ صنف غير مباع يُرفض؛ الكمية مسقوفة | `test/scenarios/picpos_quick_return_cart_test.dart` |
| RET-008 | P0 | S | مرتجع سريع: التكلفة والسجل | التكلفة لا تتغير؛ يظهر في سجل المرتجعات بترقيم صحيح | `test/scenarios/quick_return_cost_and_log_test.dart` |
| RET-009 | P1 | S | مرتجع بلا فاتورة: صنف بيع سابقاً / لم يُبع قط | الأول يُقبل ضمن سقف المبيع؛ الثاني يُرفض برسالة (أو يُقبل إن عُطلت السياسة) | `test/scenarios/no_invoice_return_sold_cap_test.dart`، `test/phase4/noinv_cap/no_invoice_return_cap_test.dart` |
| RET-010 | P0 | S,H+C | استبدال صنف بآخر أغلى مع دفع الفرق | مستندان مرتبطان؛ المخزون صحيح الاتجاه (لا انقلاب)؛ الخزنة بالفرق | `test/unit/exchange_settlement_test.dart`، `exchange_atomicity_test.dart`، `test/widget/picpos_exchange_mode_test.dart` |
| RET-011 | P0 | S | استبدال بصنف أرخص (رد الفرق) ومع علامة «معيب» | الفرق يُرد؛ المعيب لا يعود للمخزون القابل للبيع (سند تالف) | جزئي: `exchange_settlement_test.dart` |
| RET-012 | P1 | S | (ممنوع) كاشير بلا `pos_exchange` | طلب اعتماد مدير | جزئي: `test/unit/pos_exchange_mode_test.dart` |
| RET-013 | P1 | H+C | استبدال من العميل؛ حارس السعر في الخادم | السعر لا يُتلاعب به (`server_return_exchange_guard.dart`) | `test/integration/api_return_exchange_price_guard_test.dart` |
| RET-014 | P1 | S | (ممنوع) مرتجع في فترة مقفلة | رفض بلا أثر | GAP |
| RET-015 | P1 | S | مرتجع لفاتورة بها ضريبة وخصم فاتورة | الضريبة والخصم يُعكسان بالنسبة | GAP |
| RET-016 | P1 | S | إعادة طباعة إيصال مرتجع | التاريخ = تاريخ السند (عيب معروف: اليوم) | GAP |
| RET-017 | P1 | S | مرتجع ونقاط الولاء | (المطلوب) النقاط تُخصم | GAP |
| RET-018 | P1 | S | مسودة مرتجع: حفظ ثم استئناف ثم حذف | لا أثر قبل الترحيل | جزئي: `lib/data/database/return_drafts_schema.dart` — GAP |

## 5. TBL — الطاولات والمطعم والمطبخ

| ID | P | الوضع | المتطلبات والخطوات | المتوقع والآثار | الآلي |
|---|---|---|---|---|---|
| TBL-001 | P0 | S,H+C | فتح طاولة وإضافة أصناف وإرسال للمطبخ ثم الدفع | KDS يعرض الطلب؛ الدفع = بيع عادي؛ الطاولة تتحرر | `test/integration_devices/kds_kitchen_order_flow_test.dart` |
| TBL-002 | P0 | S,H+C | إضافة أصناف بعد الإرسال | المطبخ يستقبل الفرق فقط | `test/unit/table_name_duplicate_and_kitchen_delta_test.dart` |
| TBL-003 | P0 | S,H+C | دمج طاولتين (مع خصم على المصدر) ثم دفع | الخصم ينتقل؛ الإجمالي صحيح | `test/integration/table_merge_checkout_flow_test.dart`، `test/unit/table_merge_discount_test.dart` |
| TBL-004 | P0 | S | تقسيم الفاتورة بالأشخاص | مجموع الأجزاء = الإجمالي؛ كل جزء فاتورة | `test/integration/table_bill_split_persons_flow_test.dart` |
| TBL-005 | P1 | S | نقل طاولة إلى أخرى فارغة | الطلبات تنتقل؛ الأولى تتحرر | GAP |
| TBL-006 | P1 | S | إلغاء صنف من طاولة بعد الإرسال (بصلاحية/بدونها) | `tables_cancel` يُطلب؛ المطبخ يُبلَّغ | GAP |
| TBL-007 | P1 | S | (ممنوع) طاولتان بالاسم نفسه | رفض | `test/unit/table_name_duplicate_and_kitchen_delta_test.dart` |
| TBL-008 | P1 | S,H+C | QR الضيف: طلب ضيف ← اعتماد النادل | الطلب يظهر في بانر الطلبات؛ لا يدخل الحساب قبل الاعتماد | جزئي: `lib/services/guest_order_approval.dart` — GAP |
| TBL-009 | P1 | S | مصمم القاعة: إضافة قسم ونقل طاولة | يحفظ ويظهر في شاشة الطاولات | GAP |
| TBL-010 | P2 | S | `lite` بلا `tablesEnabled` | الطاولات والمطبخ غير ظاهرة | `test/unit/picpos_lite_kitchen_policy_test.dart` |

## 6. PUR — المشتريات

| ID | P | الوضع | المتطلبات والخطوات | المتوقع والآثار | الآلي |
|---|---|---|---|---|---|
| PUR-001 | P0 | S,H+C | فاتورة شراء آجلة 10×A بتكلفة 60 | مخزون +10؛ WAC محدَّث؛ قيد مدين `1136` (أو حساب المشتريات المختار) / دائن `2111`؛ رصيد المورد 600 | `test/scenarios/sc_d_purchase_cycle_test.dart` |
| PUR-002 | P0 | S | شراء نقدي مدفوع بالكامل | لا التزام؛ الخزنة تنقص | `test/scenarios/sc_d_purchase_cycle_test.dart` |
| PUR-003 | P0 | S | سند صرف للمورد 400 ثم الباقي | 600→200→0 | `test/scenarios/sc_d_purchase_cycle_test.dart` |
| PUR-004 | P0 | S | شراء بضريبة مدخلات | مدين `1141`؛ تقرير الضرائب | GAP (سلسلة) |
| PUR-005 | P0 | H+C | (استثنائي) شراء بتكلفة صفر أو كمية صفر عبر الـAPI | رفض 422 | جزئي: `test/unit/api_purchase_handler_perm_gates_test.dart` |
| PUR-006 | P1 | S | شراء آجل يتجاوز حد ائتمان المورد | رفض أو تجاوز بصلاحية | GAP (الحارس `purchase_dao.dart:228`) |
| PUR-007 | P1 | S | تعديل فاتورة شراء بعد البيع منها | التكلفة والمخزون يعاد حسابهما؛ قيد تصحيح | GAP |
| PUR-008 | P1 | S | حذف فاتورة شراء (بصلاحية) بعد بيع جزء | رفض إن سبّب سالباً أو حسب السياسة | GAP |
| PUR-009 | P1 | S(unified) | أمر شراء ← تحويل لفاتورة ← استلام جزئي من تطبيق المخازن | لا فوترة مزدوجة للاستلام الجزئي | `test/e2e_fleet/wh_po_host_authority_test.dart`، `wh_po_received_sync_test.dart` |
| PUR-010 | P1 | S(unified) | مشتريات خارجية بسعر صرف + تكاليف محملة | التكلفة بالعملة المحلية + التوزيع؛ WAC صحيح | `test/integration/landed_cost_wac_e2e_test.dart`، `test/unit/import_purchases_dao_test.dart` |
| PUR-011 | P1 | H+C | (ممنوع) تطبيق تكاليف محملة بلا `landed_cost_apply` عبر الخادم | 403 | GAP (حارس جديد في da347c86) |
| PUR-012 | P1 | S | صندوق استلامات المخزن: استلام من الهاتف ← فوترة على سطح المكتب | الاستلام يظهر في الصندوق؛ يُفوتر مرة واحدة | `test/e2e_fleet/wh_desk_receipts_client_test.dart` |

## 7. PRR — مرتجعات المشتريات

| ID | P | الوضع | المتطلبات والخطوات | المتوقع والآثار | الآلي |
|---|---|---|---|---|---|
| PRR-001 | P0 | S,H+C | مرتجع جزئي لفاتورة شراء آجلة | مخزون −؛ رصيد المورد ينقص؛ قيد مدين `2111` / دائن `1136`/`5214`؛ يظهر في السجل | `test/integration/supplier_ledger_purchase_returns_test.dart` |
| PRR-002 | P0 | S | مرتجع نقدي بوردية مفتوحة | الخزنة +؛ يظهر «مقبوضات» في إغلاق الوردية | `test/integration/purchase_return_cash_refund_owner_scenario_test.dart` |
| PRR-003 | P0 | S | (استثنائي) مرتجع نقدي بلا وردية مفتوحة | يُعرض فتح الوردية ثم يُعاد الحفظ؛ لا فشل صامت | `test/widget/picpos_purchase_return_save_feedback_test.dart` |
| PRR-004 | P0 | S | (ممنوع) إرجاع أكثر من المشترى | رفض بلا أثر | `test/unit/purchase_return_over_return_guard_test.dart` |
| PRR-005 | P0 | S,H+C | عرض المرتجع من السجل وتفاصيله بعد التعديل | الصافي بعد التعديل، بلا أسطر مكررة | `test/widget/purchase_return_records_screen_test.dart`، `test/integration/purchase_return_edit_test.dart` |
| PRR-006 | P0 | S,H+C | إلغاء/حذف المرتجع (السبب إلزامي) | عكس المخزون والمورد والقيد؛ الإلغاء الثاني مرفوض؛ الفترة المقفلة ترفض | جزئي (غير ملتزم): `test/integration/purchase_return_cancel_test.dart` |
| PRR-007 | P1 | S | (استثنائي) مرتجع صنف نفد رصيده (بيع بعد الشراء) | رفض أو حسب سياسة السالب | GAP |
| PRR-008 | P1 | S | مرتجع بضريبة مدخلات | عكس `1141` بالنسبة | GAP |
| PRR-009 | P2 | S | طباعة مرتجع المشتريات بعنوان صحيح | القالب والعنوان | `test/services/purchase_return_pdf_title_test.dart` |

## 8. PTY — العملاء والموردون والائتمان

| ID | P | الوضع | المتطلبات والخطوات | المتوقع والآثار | الآلي |
|---|---|---|---|---|---|
| PTY-001 | P0 | S,H+C | إنشاء عميل بحد ائتمان وشروط دفع | يظهر في POS والفواتير وتطبيق الكاش فان | جزئي: `test/data/daos/party_dao_test.dart` |
| PTY-002 | P0 | S,H+C | (ممنوع) عميل بنفس الهاتف | رفض/تحذير التكرار | جزئي: `lib/services/api/party_phone_dedupe.dart` — GAP |
| PTY-003 | P0 | S | بيع آجل يتجاوز الحد من POS بدفع جزئي | رفض برسالة الحد؛ لا أثر | GAP |
| PTY-004 | P0 | S | نفس التجاوز من فاتورة A4 | رفض | `test/unit/critical_financial_ops_gate_test.dart:215` |
| PTY-005 | P0 | S | تجاوز بمستخدم يملك `override_credit_limit` | قبول + سجل `CREDIT-OVERRIDE` | `test/unit/critical_financial_ops_gate_test.dart` |
| PTY-006 | P0 | P | تجاوز الحد من كاشير الهاتف ومن الكاش فان (أونلاين وأوفلاين) | رفض متسق | GAP |
| PTY-007 | P1 | S | حد = 0 | يُفهم «بلا حد» — يجب أن يكون ظاهراً في الواجهة | GAP |
| PTY-008 | P0 | S | كشف حساب عميل بعد بيع/مرتجع/سند/شيك مرتد | الرصيد الختامي = البطاقة = الأستاذ | `test/scenarios/sc_k_trial_balance_test.dart` (أرصدة الأطراف) |
| PTY-009 | P1 | S | أعمار الديون | التوزيع حسب تاريخ الاستحقاق | GAP |
| PTY-010 | P1 | S | (ممنوع) حذف عميل له حركات | رفض أو أرشفة | GAP |
| PTY-011 | P1 | S | إخفاء المبالغ لمن لا يملك صلاحية العرض | المبالغ مخفية في القوائم والمنتقي | `test/widget/customer_picker_card_masking_test.dart`، `financial_figures_masking_test.dart` |
| PTY-012 | P1 | H+C | فروع: عميل فرع آخر غير مرئي حسب النطاق | حسب `party_visibility.dart` | `test/security/party_balance_scope_test.dart` |

## 9. INV — المخزون والمستودعات والمواقع

| ID | P | الوضع | المتطلبات والخطوات | المتوقع والآثار | الآلي |
|---|---|---|---|---|---|
| INV-001 | P0 | S,H+C | سند إدخال افتتاحي | مخزون +؛ قيد مدين `1136` / دائن `313`؛ بطاقة الصنف | `test/unit/opening_balance_bond_capital_test.dart`، `opening_stock_gl_test.dart` |
| INV-002 | P0 | S,H+C | سند إخراج (تالف/استهلاك) | مخزون −؛ قيد مدين مصروف/عجز / دائن `1136`؛ التكلفة بالـWAC | `test/integration/issue_bond_test.dart`، `test/widget/inventory_issue_voucher_picpos_test.dart` |
| INV-003 | P0 | S | (ممنوع) سند إخراج أكبر من الرصيد | رفض بلا أثر | جزئي: `issue_bond_test.dart` |
| INV-004 | P0 | S | بطاقة الصنف بعد شراء/بيع/مرتجع/تحويل | كل الحركات بالترتيب والرصيد الجاري صحيح | جزئي: `test/unit/asset_card_reads_its_facts_test.dart` (للأصول) — الصنف GAP |
| INV-005 | P1 | S | مواقع داخل المستودع: نقل بين موقعين | الرصيد حسب الموقع؛ الإجمالي ثابت | `test/integration/transfer_locations_test.dart` |
| INV-006 | P1 | S | دفعات وتواريخ صلاحية: بيع FEFO | يُصرف الأقرب انتهاءً | `test/scenarios/sc_m_bins_fefo_test.dart` |
| INV-007 | P1 | S | تقارير النواقص/المنتهي/قريب الانتهاء | الأصناف الصحيحة | GAP |
| INV-008 | P1 | S | استيراد/تصدير Excel للأرصدة بعمود الموقع | التحذيرات تظهر | GAP |
| INV-009 | P1 | S | بطاقة المستودع: القيمة والكميات | = مجموع الأرصدة × WAC = رصيد `1136` للمستودع | GAP |
| INV-010 | P1 | H+C | سند إدخال/إخراج من جهاز عميل | يُكتب على الخادم مرة واحدة | `test/integration/inventory_bond_out_route_test.dart` |

## 10. TRF — التحويلات المخزنية

| ID | P | الوضع | المتطلبات والخطوات | المتوقع والآثار | الآلي |
|---|---|---|---|---|---|
| TRF-001 | P0 | S,H+C | طلب تحويل 8 من 20 | السند يظهر في القائمة بحالة «مطلوب»؛ **لا أثر على المخزون** (تصميم مرحلي) | جزئي: `test/integration/inventory_transfer_e2e_test.dart` |
| TRF-002 | P0 | S,H+C | اعتماد ← إرسال | المصدر 12؛ بضاعة بالطريق 8؛ قيد مدين `1138` / دائن `1136` | `test/integration/staged_transfer_accounts_test.dart` |
| TRF-003 | P0 | S,H+C | استلام كامل ← إغلاق | الوجهة 8؛ `1138` يُصفَّر؛ الإجمالي 20 ثابت | `test/integration/staged_transfer_conservation_test.dart` |
| TRF-004 | P0 | S,P | استلام ناقص (6 من 8) ثم تسوية | 2 تبقى بالطريق ثم عجز `6216` | جزئي: `staged_transfer_conservation_test.dart` |
| TRF-005 | P1 | P | استلام مع تالف | سند تالف معلق | `test/integration/wh_transfer_damaged_receive_test.dart` |
| TRF-006 | P0 | S | (ممنوع) تحويل أكبر من الرصيد / إلى نفس المستودع | رفض | `test/scenarios/sc_f_inventory_test.dart`، `test/integration/wh_transfer_distinct_test.dart` |
| TRF-007 | P0 | S | (ممنوع) اعتماد بلا صلاحية؛ استلام زيادة | رفض | جزئي: `test/widget/transfer_approval_widgets_test.dart` |
| TRF-008 | P1 | S | إلغاء قبل الإرسال / بعد الإرسال | قبل: بلا أثر؛ بعد: غير مسموح أو يعكس | GAP |
| TRF-009 | P0 | S | وضوح الواجهة: المستخدم يرى المرحلة والخطوة التالية والأثر | (معيار قبول UX) | GAP — يدوي |
| TRF-010 | P1 | S | تكلفة التحويل: التكلفة المجمدة على السطر | WAC الوجهة صحيح | `test/unit/spec_151_b03_b04_transfer_wac_negative_test.dart` |
| TRF-011 | P1 | S | تعطيل التحويل المرحلي (`staged_transfers=false`) | تحويل فوري بأثر مباشر | GAP |

## 11. CNT — الجرد

| ID | P | الوضع | المتطلبات والخطوات | المتوقع والآثار | الآلي |
|---|---|---|---|---|---|
| CNT-001 | P0 | S | خطة جرد ← مهمة ← إدخال المعدود ← اعتماد | الفروقات تُرحَّل (فائض `4317` / عجز `6216`)؛ الأرصدة = المعدود | `test/integration/cycle_count_e2e_test.dart` |
| CNT-002 | P0 | P | جرد أعمى من تطبيق المخازن | العادّ لا يرى الرصيد الدفتري | `test/integration/wh_blind_count_leak_test.dart` |
| CNT-003 | P1 | S | (استثنائي) جرد متداخل لنفس الصنف | رفض | `lib/services/api/m1_wh/wh_count_overlap.dart` — جزئي: `test/integration/count_dedup_e2e_test.dart` |
| CNT-004 | P1 | S | بيع أثناء الجرد المفتوح | الفرق يحسب لحظة التجميد حسب التصميم | GAP |
| CNT-005 | P1 | S | (ممنوع) اعتماد بلا `stock_audit` | رفض | GAP |
| CNT-006 | P2 | S | تحليلات ABC | التصنيف صحيح | `test/unit/cycle_count_abc_window_test.dart` |
| CNT-007 | P1 | S | فرق في فترة مقفلة | رفض | GAP |
| CNT-008 | P2 | S | إعادة فتح مهمة معتمدة | ممنوع | GAP |

## 12. PRD — الأصناف والتسعير والباركود

| ID | P | الوضع | المتطلبات والخطوات | المتوقع والآثار | الآلي |
|---|---|---|---|---|---|
| PRD-001 | P0 | S,H+C | إضافة صنف بكل الحقول (اسم إنجليزي، علامة، نقطة إعادة طلب) | يُحفظ ويُقرأ في كل الشاشات والخادم | `test/widget/products_picpos_screen_test.dart` (جزئي) |
| PRD-002 | P0 | S | (ممنوع) باركود مكرر | رفض | `test/unit/barcode_canonical_resolver_test.dart` (جزئي) |
| PRD-003 | P0 | S | وحدات متعددة (حبة/علبة/كرتونة) بأسعار | البيع والشراء بالوحدة يحوّل للأساس | `test/unit/product_unit_sale_price_test.dart` |
| PRD-004 | P0 | S | تغيير السعر | POS يقرأ السعر الجديد فوراً (وفي العميل بعد المزامنة) | GAP |
| PRD-005 | P1 | S | (ممنوع) حذف صنف له حركات | رفض أو أرشفة | GAP |
| PRD-006 | P1 | S | قفل صنف (`products_lock`) | لا يُباع/لا يُعدَّل | GAP (واجهة فقط) |
| PRD-007 | P1 | S | استيراد أصناف Excel بأخطاء | تقرير الأخطاء؛ لا إدخال جزئي صامت | GAP |
| PRD-008 | P1 | S | الفئات: حذف فئة بها أصناف | رفض/نقل | جزئي (41a5dd20 «category delete») — GAP |
| PRD-009 | P1 | S | ميزان PLU: تصدير وقراءة باركود الوزن | السعر والوزن صحيحان | `test/services/label_scale_service_test.dart`، `test/integration_devices/scale_barcode_sqlite_test.dart` |
| PRD-010 | P1 | S | العروض: إنشاء/تعديل/حذف بصلاحيات | تُطبق في POS ضمن التاريخ | `test/widget/offers_picpos_screen_test.dart` |
| PRD-011 | P2 | S(commercial) | قواعد/قوائم الأسعار لعميل | السعر الخاص يُطبق | GAP |
| PRD-012 | P1 | S | طباعة ملصق باركود | القالب والمقاس | `test/unit/barcode_label_layout_test.dart` |

## 13. TRS — الخزينة والسندات والشيكات

| ID | P | الوضع | المتطلبات والخطوات | المتوقع والآثار | الآلي |
|---|---|---|---|---|---|
| TRS-001 | P0 | S,H+C | سند قبض من عميل مخصص على فاتورة | رصيد العميل والفاتورة؛ قيد مدين خزنة / دائن `1121` | `test/phase5/voucher_allocation_guard/voucher_allocation_guard_flow_test.dart` |
| TRS-002 | P0 | S | (ممنوع) سند قبض بلا صلاحية | رفض بلا أثر | `test/scenarios/sc_l_permissions_test.dart` |
| TRS-003 | P0 | S | (استثنائي) سند قبض أكبر من رصيد الفاتورة/سالب | رفض أو تخصيص الزائد كدفعة مقدمة — لا دفتر غير متوازن | `test/scenarios/sc_b_credit_sale_receipts_test.dart` (جزئي) |
| TRS-004 | P0 | S | سند صرف لمورد/لمصروف | قيد صحيح؛ يظهر في المصروفات عند كونه مصروفاً فقط | GAP (سلسلة) |
| TRS-005 | P0 | S | تحويل بين خزنتين، مكرر بنفس المفتاح | مرة واحدة | `test/unit/safe_transfer_idempotency_test.dart` |
| TRS-006 | P1 | S(unified) | شيك وارد: إيداع ← تحصيل / ارتداد | قيد لكل حالة (`1123`)؛ الارتداد يعيد ذمة العميل | `test/integration/commercial_papers_lifecycle_test.dart`، `test/audit_repro/financial_statements/bank_bounced_cheque_test.dart` |
| TRS-007 | P1 | S(unified) | دفتر شيكات: صرف شيك من الدفتر | الترقيم محروس | `test/structural/cheque_book_guards_its_numbering_test.dart`، `test/widget/payment_voucher_draws_from_book_test.dart` |
| TRS-008 | P0 | S | مراجعة الأرصدة: الصندوق = الأستاذ | لا فرق (FS-05 معروف) | جزئي: `test/integration/system_cash_parties_j3_test.dart` |
| TRS-009 | P1 | S(unified) | مطابقة البنك باستيراد كشف | المطابَق/غير المطابَق | GAP |
| TRS-010 | P1 | H+C | سند من جهاز عميل | نفس القيد ونفس رقم الدفتر على الخادم | `test/integration/client_voucher_server_endpoint_test.dart` |

## 14. SHF — الورديات

| ID | P | الوضع | المتطلبات والخطوات | المتوقع والآثار | الآلي |
|---|---|---|---|---|---|
| SHF-001 | P0 | S,H+C,P | فتح وردية برصيد افتتاحي | وردية مرتبطة بالفرع والمستخدم | `test/scenarios/sc_h_shift_test.dart` |
| SHF-002 | P0 | S | إغلاق مطابق | فرق صفر بلا قيد | `test/scenarios/sc_h_shift_test.dart` |
| SHF-003 | P0 | S | إغلاق بعجز 20 / بفائض 20 | قيد `6217` / `4318` | `test/scenarios/sc_h_shift_test.dart` |
| SHF-004 | P0 | S,P | فرق فوق الحد الحرج | يتطلب اعتماد مدير بإثبات؛ يُنسب للمنفذ | `test/integration/pir_shift_closing_variance_test.dart`، `shift_close_variance_never_blocked_test.dart` |
| SHF-005 | P0 | S | ملخص الإغلاق بعد: بيع نقدي/بطاقة/آجل، مرتجع نقدي، مصروف، سند قبض، مرتجع مشتريات | كل مبلغ في خانته الصحيحة؛ المتوقع = افتتاحي + داخل − خارج | `test/integration/shift_closing_aggregates_test.dart` (جزئي) |
| SHF-006 | P0 | S | (ممنوع) ورديتان مفتوحتان لنفس المستخدم/الدرج | حوار التعارض | GAP (`picpos_shift_conflict_dialog.dart`) |
| SHF-007 | P1 | S | إغلاق أعمى (`audit_shift_blind`) | الكاشير لا يرى المتوقع | GAP |
| SHF-008 | P1 | S | وردية بلا فرع (قاعدة قديمة) + سند قبض نقدي | لا رفض `SHIFT_REQUIRED_FOR_CASH_REFUND` غير مبرر | GAP |
| SHF-009 | P1 | S | الورديات السابقة: إعادة طباعة تقرير | يطابق ما ظهر عند الإغلاق | `mobile_pos/test/shift_report_print_matches_screen_test.dart` (للهاتف) |
| SHF-010 | P1 | H+C | إغلاق وردية عبر الـAPI | نفس الحساب | `test/audit_repro/server_client/f12_shift_close_api_test.dart` |
| SHF-011 | P1 | S | ترحيل للخزنة المركزية/خزن الفرع | الرصيد ينتقل | `test/integration/shift_close_central_safe_test.dart`، `shift_close_branch_safes_test.dart` |

## 15. ACC — المحاسبة والإقفال والأصول الثابتة

| ID | P | الوضع | المتطلبات والخطوات | المتوقع والآثار | الآلي |
|---|---|---|---|---|---|
| ACC-001 | P0 | S,H+C | بعد مجموعة عمليات (بيع/شراء/مرتجع/سند/تحويل) | كل قيد متوازن؛ ميزان المراجعة مدين = دائن = إجمالي الأستاذ | `test/scenarios/sc_k_trial_balance_test.dart`، `test/integration/pir_trial_balance_test.dart` |
| ACC-002 | P0 | S | قيد يدوي من «سند قيد» بصلاحية `accounting_journal` ودونها | يُحفظ/يُرفض عند الحفظ | جزئي: `test/structural/journal_voucher_wiring_test.dart` (بنيوي) — السلوك GAP |
| ACC-003 | P0 | S | (ممنوع) قيد غير متوازن | رفض | جزئي: `lib/services/accounting_validator.dart` — GAP |
| ACC-004 | P0 | S | إقفال فترة الشهر ثم بيع/إلغاء/شراء بتاريخها | رفض بلا أثر | `test/scenarios/sc_j_fiscal_period_test.dart` |
| ACC-005 | P0 | S | إعادة فتح الفترة بصلاحية | يُسجَّل في التدقيق | `test/phase2/fiscal_period_reopen_audit_test.dart` |
| ACC-006 | P0 | S | إقفال السنة | قيد إقفال واحد؛ لا أرصدة مضاعفة | `test/integration/fiscal_year_close_e2e_test.dart`، `fiscal_close_no_double_balance_test.dart` |
| ACC-007 | P0 | S | (ممنوع) سنة مالية متداخلة | رفض برسالة | `test/phase4/fiscal_overlap/*` |
| ACC-008 | P1 | S(unified) | ربط الحسابات: تغيير حساب المبيعات ثم بيع | القيد على الحساب الجديد؛ المرتجع على نفس حساب الفاتورة | `test/unit/spec_103_sales_invoice_cost_center_test.dart` (جزئي) |
| ACC-009 | P1 | S(unified) | قائمة الدخل والمركز المالي لنفس التاريخ | متسقتان (FS-02/03) | `test/phase2/fiscal_statements_phase2_test.dart`، `test/phase6/statements/*` |
| ACC-010 | P1 | S(unified) | قوالب القيود والقيود المتكررة | التكرار يولّد قيداً واحداً لكل دورة | GAP |
| ACC-011 | P1 | S(unified) | (ممنوع) حذف قيد مرحَّل بلا `delete_posted_journal` | رفض | GAP |
| ACC-012 | P1 | S(unified) | مراكز التكلفة على الفاتورة والأصل | التوزيع في التقارير | `test/unit/asset_transfer_moves_its_cost_center_test.dart` |
| AST-001 | P1 | S(unified) | إنشاء فئة أصل ← أصل ← إهلاك 3 أشهر | قيد لكل شهر؛ لا توقف بعد الأول | `test/unit/asset_depreciation_multi_month_je_test.dart` |
| AST-002 | P1 | S(unified) | استبعاد أصل بربح/خسارة | القيد الصحيح | `test/unit/asset_disposals_dao_test.dart` |
| AST-003 | P2 | S(unified) | توحيد اسم الموقع | يُعاد تسمية كل أصل | GAP |

## 16. RPT — التقارير واللوحات

| ID | P | الوضع | المتطلبات والخطوات | المتوقع والآثار | الآلي |
|---|---|---|---|---|---|
| RPT-001 | P0 | S,H+C | تقرير المبيعات اليومي بعد MST | إجمالي/مرتجعات/صافي = القيود | جزئي: `test/phase6/statements/fs16_sales_report_profit_test.dart` |
| RPT-002 | P0 | S | تقرير الأرباح = مبيعات − تكلفة الأستاذ | متطابق | `test/phase6/statements/fs16_sales_report_profit_test.dart` |
| RPT-003 | P0 | S | تقرير المخزون (كمية وقيمة) | = بطاقات الأصناف = `1136` | GAP |
| RPT-004 | P0 | S | تقرير الورديات | = ملخص الإغلاق | GAP |
| RPT-005 | P0 | S | تقرير الضرائب | = حركة `2121` − `1141` | GAP |
| RPT-006 | P1 | S | تقرير الإلغاء بعد المرتجع | يعرض الحالات الحية فقط | `test/scenarios/sc_c4_voided_after_return_report_test.dart` |
| RPT-007 | P1 | S | المبيعات حسب التصنيف على 2,048 فاتورة ومدى فروع | صحيح وسريع | `test/integration/sales_by_classification_scale_test.dart` |
| RPT-008 | P1 | S | اللوحة الرئيسية ولوحة الأداء المالي | الأرقام = التقارير؛ مخفية بلا صلاحية | `test/phase7/live_dashboard_reconciliation_defects_test.dart`، `test/unit/finance_dashboard_permission_seed_test.dart` |
| RPT-009 | P1 | S | (ممنوع) كاشير يفتح التقارير بالفهرس المباشر | مرفوض | جزئي: `screen_access_resolver_test.dart` |
| RPT-010 | P1 | S | تصدير Excel/PDF لتقرير | الملف يطابق الشاشة | جزئي: `test/phase6/statements/fs25_income_statement_export_test.dart` |
| RPT-011 | P2 | S(unified) | منشئ التقارير | تقرير مخصص يحفظ ويعيد الحساب | GAP |
| RPT-012 | P1 | H+C | التقارير من جهاز عميل = الخادم | متطابقة | GAP |

## 17. HR — الموارد البشرية والرواتب

| ID | P | الوضع | المتطلبات والخطوات | المتوقع والآثار | الآلي |
|---|---|---|---|---|---|
| HR-001 | P1 | S | إنشاء موظف بقسم ومسمى وراتب | يظهر في السجل والهيكل | جزئي: `test/integration/hr_payroll_j4_test.dart` |
| HR-002 | P1 | S | حضور وانصراف لشهر + عطلة رسمية | الكشف الشهري صحيح | GAP |
| HR-003 | P1 | S | طلب إجازة ← اعتماد ← أثرها على الراتب | الخصم/عدمه حسب النوع | `test/unit/payroll_approved_leave_test.dart` |
| HR-004 | P1 | S | مسيّر رواتب ← اعتماد ← ترحيل ← صرف | قيد استحقاق `621`/`2131` ثم صرف من الخزنة | `test/integration/hr_payroll_e2e_test.dart` |
| HR-005 | P1 | S | سلفة ← استقطاع على أقساط | `1146` ينقص مع كل مسيّر | GAP |
| HR-006 | P1 | S | (ممنوع) ترحيل مسيّر بلا `hr_payroll_post` | رفض | GAP |
| HR-007 | P2 | S | عمولة مندوب من مبيعاته | الكشف = المبيعات × النسبة | GAP |
| HR-008 | P2 | S | طول الشهر (28/31) | الحساب اليومي صحيح | `test/unit/payroll_month_length_test.dart` |

## 18. MFG — التصنيع

| ID | P | الوضع | المتطلبات والخطوات | المتوقع والآثار | الآلي |
|---|---|---|---|---|---|
| MFG-001 | P1 | S | إنشاء BOM (منتج P = 2×R1 + 1×R2) | التكلفة المخزنة = مجموع الخامات | جزئي: `test/unit/manufacturing_usecase_test.dart` |
| MFG-002 | P1 | S | (ممنوع) BOM دائرية | رفض | `test/unit/manufacturing_dao_cycle_guard_test.dart` |
| MFG-003 | P1 | S | أمر تصنيع 10 ← بدء | R1 −20، R2 −10؛ مدين `1133` / دائن `1131`؛ الحالة `in_progress` | `test/integration/manufacturing_production_e2e_test.dart` |
| MFG-004 | P1 | S | (استثنائي) بدء بخامات غير كافية | رفض بلا أثر أو حسب السياسة | GAP |
| MFG-005 | P1 | S | إكمال مع تكلفة إضافية | P +10 بتكلفة (خامات + إضافي)/10؛ مدين `1136` / دائن `1133` + `5138` | `test/unit/manufacturing_completion_wac_b01_test.dart`، `b02_test.dart` |
| MFG-006 | P1 | S | عكس أمر `in_progress` / محاولة عكس `completed` | الأول يعيد الخامات؛ الثاني مرفوض برسالة | جزئي: `manufacturing_production_e2e_test.dart` |
| MFG-007 | P1 | S | (ممنوع) تعديل أمر غير مسودة | رفض (`manufacturing_dao.dart:271`) | GAP |
| MFG-008 | P1 | S | بيع منتج له BOM بلا أمر (استهلاك تلقائي) ثم إلغاء البيع | الخامات تنقص ثم تعود (`reverseSaleConsumption`) | `test/integration/bom_sale_cogs_test.dart`، `test/unit/go_blockers_void_bom_test.dart` |
| MFG-009 | P2 | S | التقطيع (butchery): ذبيحة → قطعيات بنسب | توزيع التكلفة | GAP |
| MFG-010 | P2 | S | تحميل مصروف شهري على الأوامر المفتوحة | التكلفة ترتفع بالنسبة | GAP |
| MFG-011 | P1 | H+C | أمر تصنيع من جهاز عميل | يُنفَّذ على الخادم | `test/unit/manufacturing_client_push_test.dart` |

## 19. LOY — الولاء

| ID | P | الوضع | المتطلبات والخطوات | المتوقع والآثار | الآلي |
|---|---|---|---|---|---|
| LOY-001 | P1 | S(Pro/Plus/unified) | إنشاء برنامج نشط | واحد نشط فقط | GAP |
| LOY-002 | P1 | S | بيع لعميل مسجل | منح نقاط حسب القاعدة؛ حركة في السجل | GAP (منطق `sales_mutations_dao.dart:761`) |
| LOY-003 | P1 | S | بيع لعميل نقدي/بلا عميل | لا نقاط | GAP |
| LOY-004 | P1 | S | مرتجع جزئي/كامل | (المطلوب) خصم النقاط بالنسبة — **اليوم لا يحدث** | GAP |
| LOY-005 | P1 | S | إلغاء فاتورة | (المطلوب) عكس النقاط — **اليوم لا يحدث** | GAP |
| LOY-006 | P1 | S | استبدال نقاط في POS | (المطلوب) خصم على الفاتورة وقيد — **اليوم لا مسار** | GAP |
| LOY-007 | P1 | S | تعديل يدوي بصلاحية `loyalty_manage` ودونها | السجل يحفظ المنفذ والسبب | `test/unit/task_6b_loyalty_points_adjust_permission_test.dart` (صلاحية فقط) |
| LOY-008 | P2 | S(lite/supermarket) | ظهور الشاشة | غير ظاهرة بالتصميم — يجب أن يكون ذلك معلوماً للمختبِر | GAP |

## 20. BKG — الحجوزات

| ID | P | الوضع | المتطلبات والخطوات | المتوقع والآثار | الآلي |
|---|---|---|---|---|---|
| BKG-001 | P1 | S(restaurant/unified) | إنشاء خدمة حجز مربوطة بصنف كتالوج | السعر من الصنف | GAP |
| BKG-002 | P1 | S | خدمة بلا صنف | تنبيه «غير مربوطة»؛ (المطلوب بعد قرار المالك) منع أو ربط إلزامي | GAP |
| BKG-003 | P1 | S | حجز جديد بمورد ووقت | لا تداخل على نفس المورد | جزئي: `test/unit/bookings_status_test.dart` |
| BKG-004 | P1 | S | عربون ← إلغاء الحجز (استرداد/مصادرة) | `2134` يُعكس أو يُحوَّل لإيراد | `test/unit/booking_deposit_money_test.dart`، `audit_b_acc004_booking_deposit_test.dart` |
| BKG-005 | P1 | S | فوترة الحجز | فاتورة بأصناف الكتالوج + خصم العربون | GAP |
| BKG-006 | P1 | S | تغيير الحالة (مؤكد/حضر/لم يحضر) | يُسجَّل | `test/unit/booking_status_logging_test.dart` |
| BKG-007 | P1 | S | (ممنوع) صلاحيات `bookings_add/cancel/deposit` | رفض | جزئي: `booking_permission_gates.dart` — GAP |
| BKG-008 | P2 | H+C | حجز من جهاز عميل | يُدفع للخادم | `test/unit/booking_deposit_client_push_test.dart` |

## 21. DLV — التوصيل والتوزيع

| ID | P | الوضع | المتطلبات والخطوات | المتوقع والآثار | الآلي |
|---|---|---|---|---|---|
| DLV-001 | P1 | S | طلب توصيل بمندوب ← تسليم ← تحصيل | الحالة والذمة على المندوب/الشركة | جزئي: `test/unit/delivery_status_faillond_f05_test.dart` |
| DLV-002 | P1 | S | تسوية التوصيل | تظهر «تسوية توصيل» لا «مصروفات» عامة (اليوم مجمَّعة مع المصروفات في `cashFlowCategoryLabel`) | GAP |
| DLV-003 | P1 | S | رسوم التوصيل على الإيصال | `414` | `test/unit/receipt_totals_delivery_fee_test.dart` |
| DLV-004 | P1 | S(commercial/unified) | منطقة ← خط سير ← عملاء بترتيب ← مندوب | العميل على خط واحد | `test/unit/distribution_model_phase_f_test.dart` |
| DLV-005 | P1 | P | يوم الكاش فان: تحميل ← زيارات ← بيع ← تحصيل ← مرتجع ← مصروف ← مزامنة | كل مستند يصل للخادم مرة واحدة؛ العهدة تُطابق | `mobile/test/van_rep_e2e_test.dart` |
| DLV-006 | P1 | S | تقرير المناديب | = مستنداتهم | GAP |
| DLV-007 | P2 | S | أهداف المناديب | نسبة الإنجاز | GAP |
| DLV-008 | P2 | S | (ممنوع) `delivery_manage` واجهة فقط | يجب حارس خادم | GAP |

## 22. EIN — الفاتورة الإلكترونية

| ID | P | الوضع | المتطلبات والخطوات | المتوقع والآثار | الآلي |
|---|---|---|---|---|---|
| EIN-001 | P1 | S | تفعيل المنصة والبيانات | تفعيل/تعطيل مقروء من الإعداد | `test/data/database/daos/e_invoicing_dao_enabled_flag_test.dart` |
| EIN-002 | P1 | S | بيع ← إرسال تلقائي | الحالة «مرسلة» ثم «مقبولة» | `test/integration/einvoice_end_to_end_test.dart` |
| EIN-003 | P1 | S | مرتجع ← إشعار دائن | يشير للأصل | `test/data/database/daos/einvoice_creditnote_sweeper_test.dart` |
| EIN-004 | P1 | S | انقطاع ← إعادة المحاولة | لا إرسال مكرر | جزئي: `einvoice_sweeper_query_test.dart` |
| EIN-005 | P1 | S | لقطة الضريبة في الحمولة | = الفاتورة | `test/data/database/daos/e_invoice_payload_tax_snapshot_test.dart` |
| EIN-006 | P1 | S | (ممنوع) إلغاء/إرسال بلا صلاحية | رفض (واجهة فقط اليوم) | GAP |
| EIN-007 | P2 | S | بيئة المنصة التجريبية الحقيقية | يدوي | GAP — يدوي |
| EIN-008 | P2 | S | JoFotara | كما ETA | GAP |

## 23. PRN — الطباعة والقوالب

| ID | P | الوضع | المتطلبات والخطوات | المتوقع والآثار | الآلي |
|---|---|---|---|---|---|
| PRN-001 | P0 | S | إيصال بيع 80mm بالقالب المربوط | كل الأسطر بلا اقتطاع؛ الأرقام = الفاتورة | جزئي: `test/helpers/pdf_probe.dart` + اختبارات الإيصال |
| PRN-002 | P0 | S | إيصال مرتجع 80mm/58mm | الأسطر المرتجعة والتاريخ الصحيح | جزئي |
| PRN-003 | P0 | S | فاتورة A4 وعرض سعر A4 | القالب الصحيح | جزئي |
| PRN-004 | P0 | S | طابعة حرارية حقيقية + درج نقود | الطباعة الفعلية والمقاس | GAP — يدوي على جهاز |
| PRN-005 | P1 | S | طابعة مطبخ لكل قسم | الأصناف الصحيحة لكل طابعة | جزئي: `test/unit/print_kitchen_label_test.dart` |
| PRN-006 | P1 | S | ربط قالب بطابعة لفرع محدد | يصل للطباعة (عيب معروف) | GAP |
| PRN-007 | P1 | S | تقرير إغلاق الوردية مطبوعاً | = الشاشة | `mobile_pos/test/shift_report_print_matches_screen_test.dart` (للهاتف) |
| PRN-008 | P1 | P | الطباعة من الهاتف عبر سطح المكتب | تخرج على الطابعة المربوطة | `test/unit/*m1_printing*` (جزئي) |
| PRN-009 | P1 | S | محرر القوالب: تعديل وحفظ ومعاينة = PDF | لا أشرطة سوداء | جزئي (`docs/plans/2026-11-04-preview-vs-pdf-black-bars.md`) |
| PRN-010 | P2 | S | ملصق 58×40 | المقاس | GAP — يدوي |

## 24. SEC — الإعدادات والمستخدمون والأدوار والتدقيق

| ID | P | الوضع | المتطلبات والخطوات | المتوقع والآثار | الآلي |
|---|---|---|---|---|---|
| SEC-001 | P0 | S,H+C | إنشاء مستخدم بكل دور افتراضي | يرى الشاشات حسب `RoleGrantMatrix` و`screenPermissionMap` وملف النشاط | `test/unit/role_grant_matrix_test.dart`، `test/widget/picpos_users_test.dart` |
| SEC-002 | P0 | S | سحب صلاحية من دور ← تأثير فوري | الشاشة/الزر يختفي؛ المسار الخادمي يرفض | جزئي: `test/unit/role_grants_respect_operator_removal_test.dart` |
| SEC-003 | P0 | S | عمليات حرجة غير ممنوحة لمدير النظام افتراضياً | `void_paid_invoice`، `override_credit_limit` تُطلب صراحة | `test/unit/critical_financial_ops_gate_test.dart` |
| SEC-004 | P0 | H+C | (ممنوع) نداء API مباشر لعملية بلا صلاحية (لكل من الـ36 كوداً «واجهة فقط») | 403 — **اليوم لا حارس** | GAP |
| SEC-005 | P0 | S | تسجيل الدخول: كلمة خاطئة متكررة ← قفل | القفل والرسالة | `test/unit/*login*` (جزئي) |
| SEC-006 | P1 | S | انتهاء الجلسة/قفل الشاشة | يتطلب إعادة دخول | GAP |
| SEC-007 | P1 | S | سجل النشاط: كل عملية مالية مسجلة باسم المنفذ والمعتمِد | الكل موجود | جزئي: `test/widget/picpos_activity_log_test.dart` |
| SEC-008 | P1 | S | سلامة مسار التدقيق بعد تعديل يدوي في القاعدة | يُكتشف | جزئي: `lib/services/audit_log_integrity_service.dart` — GAP |
| SEC-009 | P1 | H+C | مستخدم بين الفروع بلا `users_manage_cross_branch` | رفض (حارس جديد) | GAP |
| SEC-010 | P1 | S | دور `كاشير` يحمل `mobile_admin_access` | تأكيد القصد أو سحبها | GAP — قرار |
| SEC-011 | P1 | S | إعدادات الضريبة/العملة/الشركة تنعكس على الإيصال والتقارير | فوراً | GAP |
| SEC-012 | P1 | S | 22 شاشة بلا مدخل في `screenPermissionMap` | لكل منها حارس فعلي أو قرار | GAP — تدقيق |

## 25. SYN — أوضاع التشغيل والمزامنة والخلفية

| ID | P | الوضع | المتطلبات والخطوات | المتوقع والآثار | الآلي |
|---|---|---|---|---|---|
| SYN-001 | P0 | H+C | اقتران عميل بالخادم بالرمز/QR مع TLS | اقتران دائم لا ينقطع بعد انتهاء نافذة الرمز | جزئي: `test/integration/mirror_pair_by_code_client_test.dart` |
| SYN-002 | P0 | H+C | بيع على العميل ← يظهر على الخادم وعميل آخر | خلال مهلة محددة | `test/e2e_fleet/f02_data_flow_test.dart` |
| SYN-003 | P0 | H+C | العميل أوفلاين ← بيع ← عودة | الطابور يُفرَّغ بلا تكرار | `test/e2e_fleet/f03_offline_test.dart`، `test/integration/websocket_outbox_drain_test.dart` |
| SYN-004 | P0 | H+C | تعارض تعديل نفس الطرف من جهازين | يظهر في شاشة التعارضات ويُحسم | جزئي: `test/unit/client_issue_m4_outbox_conflict_test.dart` |
| SYN-005 | P1 | H+C | إلغاء صلاحية جهاز/جلسة | يُطرد فوراً | `test/e2e_fleet/f07_revocation_test.dart` |
| SYN-006 | P1 | H+C | تغيير إعداد مملوك للخادم | يتبناه العميل | `test/e2e_fleet/f10_settings_adoption_test.dart` |
| SYN-007 | P1 | S | إبقاء الجهاز مستيقظاً (الخادم) | لا سكون أثناء التشغيل | `test/services/power/keep_awake_service_test.dart` |
| SYN-008 | P1 | H+C | طابور عالق (stranded outbox) | بانر وفرز | `test/unit/stranded_outbox_triage_test.dart` |
| SYN-009 | P1 | W | المتصفح: قراءة وكتابة مسموحة فقط | `WebWriteGuard` | `test/integration/web_write_path_test.dart`، `web_users_leak_test.dart` |
| SYN-010 | P1 | H+C | الخادم يُعاد تشغيله أثناء بيع العميل | لا فقد ولا تكرار | GAP |
| SYN-011 | P1 | Cloud | ربط سحابي ومزامنة | `test/e2e/desktop_cloud_e2e_test.dart` | `test/e2e/desktop_cloud_e2e_test.dart` |
| SYN-012 | P1 | H+C | العيوب المعروفة للأسطول | تبقى مُمسوكة | `test/e2e_fleet/f11_known_defects_test.dart` |

## 26. MOB — تطبيقات الهاتف

| ID | P | الوضع | المتطلبات والخطوات | المتوقع والآثار | الآلي |
|---|---|---|---|---|---|
| MOB-001 | P0 | P(POS) | اقتران ← دخول ← تأكيد وردية ← بيع ← إيصال | الفاتورة على الخادم؛ تفاصيلها تظهر بعد الدفع | `mobile_pos/test/sale_flow_test.dart`، `pos_app_e2e_test.dart` |
| MOB-002 | P0 | P(POS) | الاتصال دون تحديث الصفحة (عيب 1 في `cashier_phone_issues.md`) | الحالة «متصل» والأصناف تظهر تلقائياً | `mobile_pos/test/sale_connection_test.dart` (جزئي) |
| MOB-003 | P0 | P(POS) | إضافة أكثر من صنف، «+»، عرض السلة (عيب 3) | السلة تعمل على عرض الهاتف | `mobile_pos/test/sale_cart_flow_test.dart` (جزئي) |
| MOB-004 | P0 | P(POS) | مسح الباركود بالكاميرا (عيب 2) | زر صريح يفتح الماسح | `mobile_pos/test/sale_barcode_scan_test.dart`، `product_scanner_test.dart` |
| MOB-005 | P0 | P(POS) | البقاء متصلاً > 10 دقائق بعد الاقتران (عيب 4) | لا انقطاع | `mobile_pos/test/session_resilience_test.dart` (جزئي) |
| MOB-006 | P0 | P(POS) | تعليق/استئناف طلب على الخادم | السلة كاملة | `mobile_pos/test/holds_flow_test.dart` |
| MOB-007 | P0 | P(POS) | بيع أوفلاين ← مزامنة | مرة واحدة | `mobile_pos/test/pos_offline_sale_test.dart` |
| MOB-008 | P0 | P(POS) | إغلاق وردية بفرق فوق الحد ← اعتماد مدير | نفس سياسة سطح المكتب | `mobile_pos/test/shift_flow_test.dart` |
| MOB-009 | P1 | P(Van) | يوم مندوب كامل (انظر DLV-005) | | `mobile/test/van_rep_e2e_test.dart` |
| MOB-010 | P1 | P(Admin) | اعتماد طلب من الهاتف (فرق وردية/خصم) | الإثبات يصل ويُستخدم مرة واحدة | `mobile_admin/test/approvals_page_test.dart`، `admin_app_e2e_test.dart` |
| MOB-011 | P1 | P(WH) | استلام أمر شراء ← فوترة على سطح المكتب | مرة واحدة | `mobile_warehouse/test/purchase_invoice_test.dart`، `warehouse_app_e2e_test.dart` |
| MOB-012 | P1 | P(WH) | تحويل وجرد أعمى وطباعة ملصق من الهاتف | انظر TRF/CNT/PRN | `mobile_warehouse/test/docs_flow_test.dart`، `count_states_test.dart`، `label_builder_test.dart` |
| MOB-013 | P1 | P(all) | فك الاقتران وإعادة الاقتران | لا بقايا جلسة | `mobile_admin/test/security_and_lock_test.dart` (جزئي) |

## 27. INS — التثبيت والترقية والنسخ الاحتياطي

| ID | P | الوضع | المتطلبات والخطوات | المتوقع والآثار | الآلي |
|---|---|---|---|---|---|
| INS-001 | P0 | S | تثبيت نظيف من المثبّت ← معالج التشغيل الأول (مستقل) | الدخول وبيانات البذر (حسابات، أدوار، صلاحيات) | جزئي: `test/widget/first_run/*` — المثبّت GAP (يدوي) |
| INS-002 | P0 | H+C | تثبيت خادم + عميل وتفعيل الأوضاع | `test/integration/first_run_mode_activation_acceptance_test.dart` | `test/integration/first_run_mode_activation_acceptance_test.dart` |
| INS-003 | P0 | S | ترقية فوق إصدار المختبِر الحالي ببياناته | نسخة قبل الترقية؛ الترحيل حتى v200؛ لا فقد | جزئي: `test/unit/migration_v173_upgrade_path_test.dart` — **ترقية من قاعدة المختبِر الفعلية GAP** |
| INS-004 | P0 | S | نسخ احتياطي ← استرجاع | قاعدة مطابقة | `test/integration/backup_restore_drill_real_test.dart` |
| INS-005 | P1 | S | تشفير SQLCipher: فتح بالمفتاح، تدوير، استرجاع | `test/integration/db_key_*` | `test/integration/db_key_rekey_engine_test.dart` |
| INS-006 | P1 | S | رقم الإصدار في المثبّت = pubspec | | `test/static/installer_version_matches_pubspec_test.dart` |
| INS-007 | P1 | P | تثبيت APK موقَّع وترقيته | لا فقد اقتران | GAP — يدوي |
| INS-008 | P1 | H | Postgres للخادم: تثبيت وترقية | | جزئي: `test/integration_pg/*` (موسومة `pg`) |
| INS-009 | P1 | S | المجاميع الاختبارية (checksums) للحزمة | `tool/make_release_checksums.ps1` | GAP |
| INS-010 | P2 | S | إلغاء التثبيت مع الإبقاء على البيانات | | GAP — يدوي |

---

## ملحق: إحصاء الكتالوج

| الفئة | العدد التقريبي | منها P0 | منها GAP (كلياً) |
|---|---|---|---|
| السلسلة الرئيسية MST | 17 خطوة | 17 | 17 (لا اختبار سلسلة) |
| التكامل INT | 15 | 9 | 2 كلياً، 13 جزئياً |
| الأقسام (28 رمزاً، منها AST) | 300 | 120 | 97 (+ عشرات «جزئي») |

**سيناريوهات P0 بلا أي اختبار آلي (14):** `QUO-001`، `QUO-005`، `PUR-004`، `PTY-003`، `PTY-006`، `TRF-009` (يدوي UX)، `PRD-004`، `TRS-004`، `SHF-006`، `RPT-003`، `RPT-004`، `RPT-005`، `PRN-004` (يدوي على جهاز)، `SEC-004` — إضافةً إلى سلسلة `MST-000` كاملةً و`INT-001`. وكثير من P0 «جزئي» يغطي وضعاً واحداً (S) دون H+C أو الهاتف.

> عُدّت هذه الأرقام بسكربت على هذا الملف عند كتابته؛ والأرقام اللاحقة تُولَّد من الكتالوج بسكربت `tool/qa_report.dart` (انظر [automation_gap_report.md](<automation_gap_report.md>)) حتى لا تُحدَّث يدوياً.
