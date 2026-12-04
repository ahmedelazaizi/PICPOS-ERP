# تقرير الدفعة B2 من الموجة ع-3 «حذف الكود الميت» (شاشة البيع القديمة وتوابعها)

المنفِّذ: Avalon. الأساس: HEAD `79d2cba4`. لا commit ولا push. (التقرير يُكتب تدريجياً؛ آخر قسم «الحالة» يبيّن ما اكتمل.)

سكربتاتي ومخرجاتي خارج المستودع في `D:\qa\wave3_map\`: `b2_set.py`/`b2_set_x.py` (نقطة ثابتة)، `b2_refs.py` (مراجع الأسماء)، `b2_tests.py` (اختبارات تستورد أو تذكر)، `b2_codes.py` (الأكواد)، والمخرجات `out\b2_final.json` و`out\b2_refs.json`.

## 1. المجموعة النهائية

بعد إعادة تشغيل رسم الاستيراد على HEAD: `files 2640 reach 2315 strong 2307 legacy 602 dead 325 unresolved 0`.

- ملفات `lib/presentation/pos/**` الميتة: 34. المكوّن: `screens/sales_returns_screen.dart` وجزآه (`part`) و`screens/shift_close_screen.dart` و`shared_widgets/cancel_return_reason_dialog.dart` ⇒ 39 مرشحاً.
- ناقص المجمَّدة الخمسة (`invoice_lookup_dialog` و`cart/cart_delivery_panel` و`cart_item_tile` و`pos_deleted_items_dialog` و`pos_offers_dialog`) ⇒ 34.
- نقطة ثابتة: أي ملف باقٍ (حيّ أو مجمَّد أو ميت خارج المجموعة) يستورد/يصدّر/يضم ملفاً من المجموعة يُخرجه منها.

### 1-أ. ما أُخرج بحكم الإغلاق (الاستيراد)

| الملف المُخرَج | السبب |
|---|---|
| `pos/widgets/cart_item_modifier_panel.dart` | `part` من `cart_item_tile.dart` (مجمَّد) |
| `pos/widgets/cart/cart_totals_panel.dart` | يستورده `cart_view.dart` (المُخرَج أدناه) |
| `pos/widgets/cart/total_row.dart` | يستورده `cart_totals_panel.dart` |
| `pos/widgets/cart_auto_scroll.dart` | `part` من `cart_view.dart` |
| `pos/widgets/cart_display_settings.dart` | `part` من `cart_view.dart` |

### 1-ب. ما أُخرج بخلافٍ وُجد في فحص التوائم (§3)

| الملف | الخلاف |
|---|---|
| `pos/widgets/cart_view.dart` | حقل «رقم طلب المنصة» وشارة شركة التوصيل (طلبات/كريم/أشيائي) في ترويسة السلة (`cart_view.dart:192-277`، النداء `setPlatformOrderNumber`) ليس له مقابل حيّ في PicPos: لا نداء لـ`setPlatformOrderNumber` خارجه، ولا `platformOrderNumber` في `lib/presentation/pos_picpos/` |
| `pos/dialogs/weight_input_dialog.dart` | يقرأ الوزن بـ`NumberUtils.tryParseLocale` (إصلاح BUG-U14: فاصلة عربية وأرقام عربية، `:58`) بينما التوأم الحيّ `_WeightInputDialog` يقرأه بـ`double.tryParse` (`pos_payment_dialogs.dart:617`)؛ فالنسخة المصلَّحة هي التي ستُحذف |

والملفات الثلاثة الأخرى (`cart_totals_panel` و`total_row` والأجزاء) خرجت بالإغلاق وحده لا بخلافٍ خاص بها: تُحذف مع `cart_view` يوم يقرّر المالك مصير حقل رقم طلب المنصة (إضافته إلى PicPos أو قبول فقده).

### 1-ج. المجموعة النهائية المحذوفة (27 ملفاً)

```
lib/presentation/pos/pos.dart
lib/presentation/pos/dialogs/dialogs.dart
lib/presentation/pos/dialogs/edit_cart_item_dialog.dart
lib/presentation/pos/dialogs/print_success_dialog.dart
lib/presentation/pos/dialogs/quick_delivery_dialog.dart
lib/presentation/pos/logic/pos_credential_handler.dart
lib/presentation/pos/screens/pos_main_dialogs.dart
lib/presentation/pos/screens/pos_main_operations.dart
lib/presentation/pos/screens/pos_main_print_ops.dart
lib/presentation/pos/screens/pos_main_screen.dart
lib/presentation/pos/widgets/cart/cart_payment_selector.dart      (توأم)
lib/presentation/pos/widgets/cart_widgets.dart                    (توأم)
lib/presentation/pos/widgets/header/pos_header_button.dart
lib/presentation/pos/widgets/header/pos_low_stock_indicator.dart
lib/presentation/pos/widgets/header/pos_notification_bell.dart
lib/presentation/pos/widgets/header/pos_status_indicators.dart
lib/presentation/pos/widgets/pos_cart_panel.dart                  (توأم)
lib/presentation/pos/widgets/pos_cashier_closing_dialog.dart      (توأم)
lib/presentation/pos/widgets/pos_header.dart
lib/presentation/pos/widgets/pos_notification_handler.dart
lib/presentation/pos/widgets/pos_shortcut_bar.dart
lib/presentation/pos/widgets/pos_widgets.dart
lib/presentation/screens/sales_returns_screen.dart
lib/presentation/screens/sales_returns/return_details_panel.dart  (part)
lib/presentation/screens/sales_returns/return_logic.dart          (part)
lib/presentation/screens/shift_close_screen.dart
lib/presentation/shared_widgets/cancel_return_reason_dialog.dart
```

الباقي في `pos/` عمداً: الخمسة المجمَّدة بقرار المالك، و`cart_item_modifier_panel` (جزء من مجمَّد)، و`cart_view` و`cart_totals_panel` و`total_row` و`cart_auto_scroll` و`cart_display_settings` و`weight_input_dialog` (§1-أ/ب)، وكل ملف حيّ.

## 2. التحقق لكل ملف (reachable / grep / export)

- reachable: لا ملف خارج المجموعة يستورد أو يصدّر أو يضمّ (`part`) أي ملف منها (الرسم كله بما فيه الاستيرادات الشرطية، وبقية ملفات HELD_69 والـ139 الميتة خارج المجموعة القديمة تُحتسب «باقية»).
- `pos/dialogs/dialogs.dart` يصدّر `invoice_lookup_dialog.dart` (مجمَّد): الملف المجمَّد باقٍ كما هو، والبرميل نفسه لا مستورد له خارج المجموعة، فلا يُحذف شيء حيّ.
- grep بالاسم المجرّد وأسماء الأصناف في `lib/` و`test/` و`tool/` و`assets/` و`windows/` و`.github/` و`scripts/` و`integration_test/` و`packages/` و`mobile/`: في `lib/` كل الإشارات تعليقات («نسخة من …»، «منسوخ من …») عدا اسم خاص متطابق صدفةً (`_WeightInputDialogState` الخاص في `pos_payment_dialogs.dart` وجزءا `purchase_returns` من مجلد آخر). لا `routeName` ولا خريطة ولا reflection. `assets/i18n/catalog_ar.json` خريطة تطوير غير مشحونة (مراجع `file:line` فقط). `.github/workflows/ci.yml:145` يذكر `pos_table_service_screen.dart` وهو ملف حيّ لا من المجموعة.

## 3. التوائم الثمانية: فحص الوظيفة الحيّة (ملف:سطر)

| الملف | التوأم الحيّ الذي فتحتُه | النتيجة |
|---|---|---|
| `dialogs/weight_input_dialog.dart` | `PosDialogs.showWeightInput` (`pos/widgets/pos_dialogs.dart:31`) و`_WeightInputDialog` (`pos_payment_dialogs.dart:511-631`) والنداء `picpos_pos_product_entry.dart:59` | الوظيفة (وزن حيّ من الميزان + إدخال يدوي) متاحة. **خلاف:** قراءة الوزن (§1-ب، DEFECT-196). **أُخرج** |
| `widgets/cart/cart_payment_selector.dart` | طرق الدفع `pos_picpos/widgets/picpos_payment_methods.dart` (أكواد `pos_payment_*`)؛ اختيار الصندوق/البنك `picpos_payment_panel.dart:651-735` و`picpos_pos_checkout_support.dart:268-306`؛ إجبار الآجل لشركات التوصيل `picpos_pos_checkout.dart:164-185` | متاح. **حُذف** |
| `widgets/cart/cart_totals_panel.dart` | `_TotalsBlock` (`picpos_payment_panel.dart:386`) و`_OrderTypeRow` (`:272`)؛ أزرار الدرج والفواتير والمصاريف والحفظ فيها (مقيسة في `pos_buttons_visibility_widget_test`) | **لم يُحذف** بالإغلاق فقط (يستورده `cart_view`). المقارنة الكاملة لم تُجرَ (عرض عروض الأسعار من البيع مُسقَط عمداً: `picpos_pos_operations.dart:15`) |
| `widgets/cart/total_row.dart` | `_Line` (`picpos_payment_panel.dart:537`) | **لم يُحذف** بالإغلاق فقط (يستورده `cart_totals_panel`)؛ ويستعمله `pos_cart_test.dart:13` |
| `widgets/cart_view.dart` | جدول الأصناف `picpos_items_table.dart:29` وطيّ الشبكة `product_grid.dart:29,321` | وظيفة السلة والمسح متاحة. **خلاف:** رقم طلب المنصة وشارة شركة التوصيل (§1-ب، DEFECT-197). **أُخرج** |
| `widgets/cart_widgets.dart` | `TotalRow` (مكرَّر بنسخة `cart/total_row.dart` الباقية) و`PaymentButton` و`PosActionButton`: لا مستعمل حيّ لأيٍّ منها في `lib/` | **حُذف** |
| `widgets/pos_cart_panel.dart` | غلاف لـ`CartView` يمرّر ردود الاستدعاء؛ بدائلها في `picpos_items_table.dart:29` ولوحة الدفع | **حُذف** |
| `widgets/pos_cashier_closing_dialog.dart` | `PicposCashierClosingDialog` (`shift_close_picpos/widgets/picpos_cashier_closing_dialog.dart:40`، رأسه `:21-38` ينصّ على أنه منسوخ حرفياً) والمستدعون الحيّون `picpos_pos_screen.dart:317` و`shift_close_picpos_screen.dart:234` و`picpos_past_shifts_panel.dart:198` | متاح. **حُذف** (لم أقارن الملفين سطراً سطراً: 1066 مقابل 1304) |

## 4. جدول الاختبارات

| الاختبار | الإجراء | لماذا | النظير (ملف:سطر) |
|---|---|---|---|
| `widget/task_7_pos_header_display_gates_test.dart` | **حُذف** | يختبر `PosHeader` وجرس الإشعارات ومؤشر نقص المخزون وحدها (ملفات محذوفة) | لا نظير: لا سطح مقابل في PicPos؛ الكودان `pos_notifications` و`pos_low_stock_alert` صارا في `knownUnenforced` (DEFECT-194) |
| `widget/open_shifts_screen_test.dart` | **حُذف** | يختبر `buildOpenShiftsSection` من `shift_close_screen.dart` المحذوف وحدها | نظير جزئي فقط: `unit/picpos_close_permissions_test.dart:20`؛ لا ودجت نظير للقسم (DEFECT-198) |
| `widget/task_7_fix_pos_ensure_permission_wrappers_test.dart` | **عُدِّل** | حُذف فرع UralCash للوزن (حالتان) ولأمر الشغل (حالتان) | فرعا PicPos والطاولات في الملف نفسه (`:75-115`) وأمر شغل الطاولة (`:118-137`) |
| `unit/task_7_pos_weight_dialog_permission_test.dart` | **عُدِّل** | حُذفت مجموعة UralCash (3 حالات) | مجموعة PicPos بالحالات الثلاث في الملف نفسه |
| `unit/task_7_pos_work_order_permission_test.dart` | **عُدِّل** | حُذفت مجموعة «إعادة طباعة من فاتورة سابقة» (3) | مجموعة الطاولات في الملف نفسه وزرّ الطباعة في `held_orders_dialog` (`widget/task_7_held_orders_work_order_permission_gate_test.dart`) |
| `unit/pos_cart_item_note_wiring_test.dart` | **عُدِّل** | حُذفت المجموعة (أ) `applyCartItemEdit` (5 حالات) لأن دالتها في `pos_main_dialogs.dart` المحذوف؛ بقيت (ب) و(ج) على دوال حيّة | PicPos ينادي `updateItemNote` مباشرة (`picpos_items_table.dart:333`) ويحرسه `unit/cart_item_note_clearing_test.dart:111-141` |
| `widget/pos_buttons_visibility_widget_test.dart` | **عُدِّل** | حُذفت مجموعة الشريط الكلاسيكي `PosHeader` (10 حالات) | `_picposPanelFinders` (التعليق والمرتجع السريع والتوصيل) ومجموعة «الشريط العلوي»؛ وأُضيف نظير لحالة «لا زرّ حجز مسبق» على `PicPosTopBar` ولوحة الدفع (الوضعان). **لا نظير** لزرّي العروض ولوحة المفاتيح (ميزتان غير موجودتين في PicPos). مجموعة `CartTotalsPanel` باقية لأن الملف باقٍ |
| `widget/pos_keyboard_and_safety_test.dart` | **عُدِّل** | حُذفت مجموعة `PosShortcutBar` (5 حالات ألوان/تسميات) مع ودجتها | اختصارات PicPos: `pos_buttons_visibility_widget_test.dart` («الاختصار المرتبط بزرٍّ مخفيٍّ معطَّل»)؛ مجموعة `CreditLimitWarningBanner` باقية |
| `widget/task_9_sales_documents_permission_gates_test.dart` | **عُدِّل** | حُذف فرع UralCash لسجل المرتجعات من حلقات الحذف/الطباعة | فرع PicPos في الحلقات نفسها (`sales_return_delete`/`sales_return_print`) |
| `widget/picpos_shift_close_screen_test.dart` | **أُعيد توجيهه** | كان يبني `ShiftCloseScreen` | يبني الآن `ShiftClosePicposScreen` |
| `widget/sales_returns_leftovers_test.dart` | **عُدِّل** | حُذفت مجموعة «shared cancel-reason dialog (legacy screen)» (3 حالات) | `PicPos cancel asks for a mandatory reason` في الملف نفسه (حوار PicPos `sales_returns_picpos_logic.dart:431-476`) |
| `widget/dark_mode/dark_mode_smoke_test.dart` | **أُعيد توجيهه** | كان يبني `PosScreenV2` | يبني `PicPosPosScreen` (يمرّ) |
| `widget/screens_picpos_theme_contrast_round2/3` و`screens_theme_contrast_round5b/6a/7a_test.dart` | **عُدِّل** | حُذفت مداخل الملفات المحذوفة من قوائم المسح (قراءتها كانت ستفشل) | بقية القوائم كما هي |
| `unit/presentation_db_import_guard_test.dart` | **عُدِّل** | حُذف مدخلان بائتان (`edit_cart_item_dialog` و`cart_payment_selector`) من الـallowlist | — |
| `structural/print_decision_hooks_test.dart` | **أُعيد توجيهه** | حُذف مدخلا `pos_main_operations`/`pos_main_print_ops` ومرجع `pos_main_screen` | نظيراهما الحيّان في القائمة نفسها (`picpos_pos_invoice_actions.dart` و`picpos_pos_checkout_support.dart`) |
| `structural/pos_button_visibility_coverage_test.dart` | **أُعيد توجيهه** | فحصا الاختصارات المصدريّان على `pos_main_screen.dart` | شاشة PicPos الحيّة؛ وإعفاءٌ مسمّى `_classicReaderRetired` (4 أزرار) يُلزم زواله إن عاد قارئ (DEFECT-195) |
| `structural/dark_mode_guard_test.dart` | **عُدِّل** | حُذفت 3 مداخل (`pos_header` و`pos_main_operations` و`sales_returns/return_details_panel`) | — |
| `unit/permission_nontoggleable_registry_test.dart` | **عُدِّل** (لم يُذكر في التكليف) | يثبّت محتوى `knownUnenforced` حرفياً؛ أُضيفت الأكواد الستة | — |
| `widget/pos_cart_test` و`widget/task_7_pos_grid_toggle_permission_gate_test` و`widget/screens_contrast_audit_test` و`widget/task_7_pos_note_add_permission_gate_test` | لم تُعدَّل | تعتمد على `total_row`/`cart_view`/`cart_totals_panel` الباقية | — |

## 5. الحراس البنيوية

**`picpos_permission_parity_test.dart`** (22 ← 19 اختباراً):
- `_routerPairClasses`: حُذفت أزواج `PosScreenV2` و`SalesReturnsScreen` و`ShiftCloseScreen` (حُسبت بمقارنة القائمة بمجموعة الحذف؛ لا أصل آخر) ⇒ 38 زوجاً.
- شرط الحجم `greaterThanOrEqualTo(20)` ⇒ `38` (العدد الفعلي) مع تعليق يشرح السبب ويشير إلى `picpos_permission_baseline_test.dart`. لم يُضعَّف.
- «الفوركات الخمس»: أصولها ميتة لكنها غير محذوفة في B2، فالشرط الأصلي باقٍ يمرّ؛ وأُضيف شرط جديد لا يتعلق بأي أصل: كل توأم من الخمسة مبنيّ في `app_main_screen_catalog.dart` ومعرَّف في ملف. حين تُحذف أصولها (B3-B5) يسقط الشرط القديم عن قصد ويبقى الجديد.
- `_twins`: لم يتغير (لم يُحذف مجلد: `pos` باقٍ بملفاته الحيّة).
- `_absenceWitness`: حُذفت شواهد `pos_keyboard` و`pos_offers` و`pos_table_select` و`pos_table_bill` (وبقي `pos_deleted_items` والطاولات)؛ `_witnessExempt` أُفرغ (كان `pos_low_stock_alert` و`pos_notifications`).
- `picpos_permission_baseline_test.dart` (58 اختباراً): **أخضر دون أي تعديل**.

**الأكواد التي تيتّمت** (قيس بـ`b2_codes.py` قبل الحذف وأكّده تشغيل الاختبار بعده): `pos_keyboard` و`pos_table_bill` و`pos_table_select` و`pos_offers` و`pos_low_stock_alert` و`pos_notifications`. السابع `pos_deleted_items` **لم يتيتّم** (يذكره `pos_deleted_items_dialog.dart` المجمَّد) فبقي في `picposParityGaps` وشاهده باقٍ. المعالجة: شُطبت الستة من `picposParityGaps` ومن الشواهد، ونُقلت إلى `knownUnenforced` (`permission_enforcement_registry.dart`) مع تعليق، وسُجّل **DEFECT-194** (مفاتيح معروضة بلا أثر، لا ثغرة لأن الشاشة القديمة كانت ميتة). لا تغيير في رموز الصلاحيات ولا في الفهرس.

**`file_size_baseline.txt`**: حُذفت 3 أسطر بائتة (`pos_main_operations` و`pos_cashier_closing_dialog` و`sales_returns/return_details_panel`)؛ المتوقع 5 لكن اثنين غير موجودين فيه أصلاً. لم يُرفع أي سقف. وكان `permission_enforcement_registry.dart` قد تجاوز سقفه (37455) بإضافتي، فاختُصرت التعليقات (حذفتُ شروحاً عن مداخل شُطبت) حتى صار 35766.

**`dark_mode_guard_test.dart`**: حُذفت 3 مداخل.

## 6. الأوامر ونتائجها

| الأمر | النتيجة |
|---|---|
| `python D:\qa\wave3_map\build_graph.py` (قبل الحذف) | `files 2640 reach 2315 strong 2307 legacy 602 dead 325 unresolved 0` |
| `dart analyze lib` (بعد الحذف والتعديل) | 0 أخطاء، 0 تحذيرات، 3 معلومات سابقة (`use_build_context_synchronously` ×2 و`use_null_aware_elements`) |
| `dart analyze test` | 0 أخطاء. 336 ملاحظة كلها سابقة (تحذيرات `unused_import` في ملفات لم ألمسها)؛ منها تحذير واحد في ملف عدّلتُه (`sales_returns_leftovers_test.dart:15`، استيراد `document_record_providers.dart` غير مستعمل أصلاً قبل تعديلي: لا رمز منه مستعمل في الملف) |
| `run_full_gate.ps1 -Target test/structural` | +1017 ~6 أخضر (كان 1027؛ الفرق: −4 شواهد، −2 خطّاف طباعة، +1 توائم الكتالوج، +1 إعفاء كلاسيكي؛ والستة المتخطّاة بـ`skip` مسمّى) |
| `-Target test/static` | +128 أخضر |
| `-Target test/unit/api_handler_perm_gate_grep_test.dart` | +12 أخضر |
| `-Target test/unit/permission_enforcement_coverage_test.dart` | +5 أخضر |
| `-Target test/structural/picpos_permission_baseline_test.dart` | +58 أخضر (بلا تعديل) |
| `-Target` لكل ملف عدّلتُه أو أعدتُ توجيهه (§4) | كلها خضراء، منها: `pos_buttons_visibility_widget_test` +47، `task_9_…` +11، `task_7_fix_…` +9، `sales_returns_leftovers_test` +14، `dark_mode_smoke_test` +2، `permission_nontoggleable_registry_test` +3 |
| كل `test/widget/task_7_*` و`pos_*` المتبقية، وكل `test/unit/*permission*` و`pos_*` و`task_7_*` | 54 ملفاً خضراء (بعد إصلاح `permission_nontoggleable_registry_test` الذي احمرّ مرة واحدة) |
| اختبارات تمسح `lib/` من خارج `structural`/`static` (12 ملفاً: `conditional_grant_gate_structure` و`picpos_bookings_retired_surfaces` و`party_statement_picpos_wiring` وأخواتها و`picpos_report_bar_test`) | خضراء |

## 7. بحث نهائي عن مراجع حيّة

بالنص الكامل لكل اسم ملف وأصنافه في `lib/` و`test/` و`tool/` و`assets/` و`windows/` و`.github/` و`scripts/` و`integration_test/` و`packages/` و`server/`: **لا مرجع حيّ** إلى أي ملف محذوف. ما يبقى:
- تعليقات تاريخية في `lib/` («منسوخ من/نسخة من/أصل»): `permission_enforcement_registry.dart` و`treasury_safe_resolution_dao.dart` و`auth_providers.dart` و`settings_providers.dart` و`table_pos_operations.dart` و`cart_auto_scroll.dart` و`cart_view.dart` و`table_order_dialogs.dart` و`sales_return_provider.dart` و`server_login_throttle.dart` و`server_payment_permission_guard.dart` و`print_decision.dart` و`shift_dialog_session_guard.dart`، وفي `pos_picpos/` (`picpos_pos_barcode_scan` و`picpos_pos_cart_edit` و`picpos_pos_checkout` و`picpos_pos_checkout_support` و`picpos_pos_decisions` و`picpos_pos_invoice_actions` و`picpos_pos_operations` و`picpos_pos_return` و`picpos_pos_screen` و`picpos_cart_permissions` و`picpos_payment_panel` و`picpos_top_bar`)، و`purchase_returns_picpos_logic.dart` و`sales_returns_picpos_logic.dart` و`sales_returns_picpos_screen.dart` و`shift_close_picpos_screen.dart` و`picpos_cashier_closing_dialog.dart`. لم ألمسها (رؤوس «فورك من» تُعالَج في ع-3/B7).
- أسماء متطابقة صدفةً لملفات حيّة: `TotalRow` (`cart/total_row.dart` الباقي) و`return_logic`/`return_details_panel` (مجلد `purchase_returns/`).
- نص تسمية في `picpos_permission_baseline_test.dart:294` (`'pos_shift_close': 'ShiftCloseScreen, pos/'`): وصفٌ في خريطة نصية لا مرجع ملف، والاختبار لم يُعدَّل بقرارك.
- `assets/i18n/catalog_ar.json`: خريطة تطوير غير مشحونة بمراجع `file:line`؛ لم تُحدَّث.

## 8. نهايات الأسطر

القياس بعدّ البايت 13 (HEAD عبر `git show` مُعاد توجيهه إلى ملف ثنائي)، وقبل تعديلي (لقطة) ثم الآن. المستودع بـ`core.autocrlf=true`: فتُظهر `git show HEAD:` صفراً لملفات تحمل في الشجرة CRLF (13 ملفاً أدناه) وهذا قبل تعديلي وبعده؛ والمقياس العملي «كل ملف على حاله»:
- 13 ملف اختبار CRLF خالص قبل التعديل وبعده (عدد CR = عدد LF في كلٍّ): `pos_cart_item_note_wiring` (160←106) و`task_7_pos_weight_dialog_permission` (58←40) و`task_7_pos_work_order_permission` (60←44) و`pos_keyboard_and_safety` (220←120) و`picpos_shift_close_screen` (9←12) و`task_7_fix_pos_ensure_permission_wrappers` (207←170) و`task_9_sales_documents_permission_gates` (228←226) و`dark_mode_smoke` (314←314) و`screens_picpos_theme_contrast_round2` (114←113) و`…round3` (94←93) و`screens_theme_contrast_round5b` (148←147) و`…round6a` (202←195) و`…round7a` (201←198).
- `defects_register.md`: 1216 ← 1241 (CRLF خالص؛ +25 سطراً، DEFECT-194 إلى 198 فقط).
- الباقي LF بصفر CR قبل التعديل وبعده، والتقرير هذا LF. **لا ملف انقلب** (صفر من خمسة).

## 9. ما لم يتحقق

- **لم أشغّل الجولة الكاملة `test/`** (أشغّلها أنت). شغّلتُ ما في §6 فقط؛ اختبارات `unit/` و`widget/` و`integration/` غير المذكورة لم تُجرَّ، ومنها اختبارات لا تستورد الملفات المحذوفة ولا تذكرها بالاسم لكنها قد تمسح الشجرة.
- لم أقارن `pos_cashier_closing_dialog.dart` و`picpos_cashier_closing_dialog.dart` سطراً سطراً، ولا `cart_payment_selector.dart` بلوحة الدفع في كل حالاتها (اعتمدتُ على مواضع الوظيفة ورأس النسخ).
- مقارنة `cart_totals_panel` بـ`_TotalsBlock` غير كاملة (الملف باقٍ).
- لم أحسب مفاتيح الترجمة التي تيتّمت بالحذف (ع-3/B7).
- الأحكام «لا زرّ مقابل في PicPos» للأكواد الستة قياسٌ نصيّ مسبق (قياس B0 وسجل `picposParityGaps`) لا لقطة شاشة من المالك.
- لم أفتح قاعدة المالك ولا PG ولا هاتفاً، ولم أنهِ أي عملية dart.

## الحالة

اكتملت: حذف 27 ملف `lib` (مجموعة مغلقة) واختبارين، وتعديل الحراس. المتبقي للمالك: قرارا DEFECT-194 (الأكواد الستة) وDEFECT-197 (رقم طلب المنصة) اللذان يحدّدان حذف `cart_view` وتوابعه الأربعة (+`weight_input_dialog` بعد DEFECT-196). لا commit ولا push.
