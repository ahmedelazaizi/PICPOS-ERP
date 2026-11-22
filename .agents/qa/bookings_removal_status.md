# حالة حذف كود الحجوزات (S6D.1، الموجة P0)

قرار المالك: الحجوزات (مواعيد الخدمة + حجز الطاولات) **أُلغيت نهائياً** (2026-11). هذا الملف جدول الحالة: كل ملف حيّ في `lib/` يذكر الحجوزات ← **يُحذف الآن** (نُفِّذ) / **يبقى حتى P1** (يحتاج `build_runner` أو ملكيته للمسار S) / **يبقى بديل 410** / **ليس من الحجوزات** (اسم مشترك).

القيود التي حكمت التنفيذ: لا Drift ولا `build_runner` ولا `pubspec`؛ لا مساس بـ`tables/**` و`database.dart` و`migrations/**` و`bookings_dao` و`reservation_parties_*` و`database_sql_constants.dart`؛ ملفات P2 (المزامنة) ليست لي ([`schema_201_spec.md`](<schema_201_spec.md>) القسم 7-ب والقسم 12).

## 1) يُحذف الآن (نُفِّذ في هذه الجولة)

| الملف / العنصر | ملاحظة |
|---|---|
| `lib/presentation/bookings_picpos/**` (11 ملفاً) | الشاشة ولوحاتها وحواراتها |
| `lib/services/booking_actions_service.dart` | الخدمة الوحيدة المستعملة من الشاشة |
| كتلة المزوّدات في `lib/data/providers/providers.dart` (`bookingActionsServiceProvider`، `bookingBoardDayProvider`، `bookingsBoardProvider`، `bookingCustomersProvider`، `bookingRemindersProvider`، `bookingInvoicingProvider`، `bookingsDestinationProvider`، `bookingsQueryProvider`، `bookingResourcesProvider`، `bookingServicesProvider`) | ‑164 سطراً |
| `checkout_controller.dart`: تفويتر الحجز عبر نقطة البيع (`bookingInvoicingProvider.takeIfAny` + `applyBookingDepositToInvoice`) | كان مساراً ثانياً لصرف العربون؛ حذفه يسدّ الصرف المزدوج بعد نقل العرابين إلى السلف |
| معرّف الشاشة `ScreenId.bookings(61)` و`AppScreen.bookings(61)` | الفهرس 61 **لا يُعاد استعماله** (تعليق في `screen_id.dart` على نمط الفهرس 63) |
| صفوف الأدلة: `screen_registry.dart` (نطاقان + `picposRetired`)، `screen_access_resolver.dart`، `financial_figures_access.dart`، `web_screen_scope.dart`، `auth_providers.dart` (مدخل القائمة 61 + `screenPermissionMap`)، `app_main_screen_catalog.dart` + استيراد `app_main_screen.dart`، `nav_picpos_retired.dart`، `nav_layout_picpos_sales_purchases.dart`، `nav_search.dart` (كلمات 61) | |
| زر «الحجوزات» في شريط نقطة البيع (`picpos_top_bar.dart`: `onBookings`/`bookingsRetired`/`_BookingsButton`) و`_openBookings` و`onBookings:` في `picpos_pos_screen/operations` | |
| تبويب «الحجوزات» في كشف العميل: `party_reservations_tab.dart` و`party_statement_reservations_picpos.dart` وصف التبويب وحالته | `customerStatementTabIds()` بلا معامل |
| شارة حجوزات العميل في منتقي العميل (`customer_picker_card.dart`) + `customerReservationCountProvider`/`partyReservationsProvider` + `CustomerPickerDao.partyReservations/partyReservationCount` + `domain/models/party_reservation_entry.dart` | المنتقي نفسه يبقى |
| حجز الطاولات: `table_reservation_dialog.dart` (part)، فعل `TableAction.reserve` (القائمة والشريط والتسميات والأيقونة واللون والصلاحية)، `_showReservedTableOptions`، `IRestaurantRepository.getActiveReservationForTable/createReservation/cancelReservation/seatReservation` وتنفيذها، `TableSessionService.reserveTable`، `lib/services/table_reservation_client_push.dart` | `actionsForStatus` بلا معامل `bookingsRetired` |
| الاختبارات التي تثبّت وجود ما سبق (13 ملفاً): `booking_service_authz`، `booking_actions_service`، `booking_status_logging`، `booking_invoicing_vs_plain_sale`، `bookings_screen_wiring`، `picpos_bookings_retired_nav`، `customer_reservations_dao`، `bookings_activity_category_parity`، `table_reservation_push_wiring`، `table_session_activity_log`، `booking_resource_editor`، `picpos_bookings_board`، `picpos_booking_panels`، `picpos_bookings_retired_widgets` | الحذف مبرَّر: الاختبار يقيس كوداً محذوفاً |

## 2) يبقى بديل 410 (قرار المالك لهذه النسخة)

| الملف | الحالة |
|---|---|
| `lib/services/api/data/api_data_operations.dart` + `routes/api_routes_write.dart` | `POST /api/table-reservations` و`POST /api/bookings/apply-deposit` **يردّان دائماً 410 برمز `bookings_retired` على العلامتين** قبل أي فحص أو كتابة، بلا `retry`. (apply-deposit كان يطبّق `applyBookingDepositToInvoice`، فبعد نقل العرابين إلى السلف كان صرفاً مزدوجاً.) السطران في `test/golden/api_routes.txt` **بلا تغيير** |
| `lib/core/config/picpos_bookings_retirement.dart` | يبقى: رمز الرد (`kBookingsRetiredCode`) ورسالته، وحارس `kBookingsRetired` الذي تستعمله مهمة الإقلاع ومنح الأدوار وإخفاء الصلاحيات حتى P1 |

## 3) يبقى حتى P1 (يحتاج Drift/`build_runner` أو مالكه S)

| الملف | السبب |
|---|---|
| `data/database/daos/bookings_dao.dart` و`ambient_permission_gate.dart` (`requireBookingsCatalogPermission`) | ممنوع المساس؛ بلا مستدعٍ حيّ من الواجهة الآن (باقٍ `applyBookingDepositToInvoice` وغيره بلا مستدعٍ) |
| `data/database/tables/booking_tables.dart`، `tables/restaurant_tables.dart` (`TableReservations`)، `database.dart`، `database_startup.dart`، `database_sql_constants.dart`، `database_schema_history.dart`، `database_pg_parity.dart`، `database_web.dart`/`database_stub.dart` | أصناف Drift والفهارس |
| `data/database/migrations/epoch_3_v157_v166.dart` (v159/v161/v162)، `epoch_3_v167_v173.dart`، `epoch_3_v196_v205.dart`، `epoch_3_v134_v147.dart` | خطوات الترحيل: تُفرَّغ أجسامها في P1 |
| `reservation_parties_schema.dart` / `reservation_parties_backfill.dart`، `daos/party_dedup_dao.dart` (`repointReservationParties`) | القسم 7-أ: تقسيم/حذف في P1 |
| `table_reservation_sync.dart` (part من `database.dart`) | لا مستدعٍ بعد حذف المعالج؛ يُزال مع الصنف |
| `daos/tables_dao.dart` (`createReservation/cancelReservation/seatReservation/getActiveReservationForTable`)، `daos/customer_picker_dao.dart` (لا شيء بعد التنظيف) | أصناف الجداول؛ دوال tables_dao بلا مستدعٍ حيّ |
| `domain/models/picpos_booking_view.dart` و`booking_overlap.dart` | يستوردهما `database.dart` (والـDAO) |
| صلاحيات `bookings_*`/`pos_booking`/`tables_reserve`: `permission_codes.dart`، `permission_categories.dart` (الإخفاء)، `database_seeder_permissions.dart`، `permission_enforcement_registry.dart`، `role_grant_preflight_service.dart` (منح `bookings_view` المعطَّل في PicPos) | حذفها وترحيل `role_permissions` في P1 |
| `services/picpos_bookings_retirement_task.dart` (تحرير الطاولات المحجوزة العالقة مرة واحدة) | تبقى للتنصيبات القديمة حتى الترحيل (الخارطة: «إن بقيت حاجة لها تبقى») |
| `core/config/feature_policy.dart`/`feature_key.dart`/`feature_validator.dart`/`feature_dependency_graph.dart`/`app_config.dart`/`business_profile_meta.dart`/`developer_tools_screen.dart`/`general_settings_widgets_picpos.dart` (`feature.pos.reservations`) | مفتاح ميزة مشترك مع الاختبارات؛ يُقرَّر مع P1 |

## 4) يبقى حتى P2 (ملكية المسار S للمزامنة)

| الملف | السبب |
|---|---|
| `services/delta_pull_service.dart`، `api/routes/api_sync_pull_tables.dart`، `api/routes/api_get_sync_pull.dart`، `services/id_namespace_service.dart`، `core/permissions/web_table_policy.dart`، `api/client_schema_gate.dart`، `sync_interceptor.dart` | استراتيجيات المزامنة وتحزيم الجداول وترتيبها: حذفها الآن يكسر تحزيم/ترتيب الجداول القائمة؛ `kRetiredSyncTables` والرد بقائمة فارغة في P2 (القسم 7-ب) |
| `services/offline_sync_worker/offline_sync_worker_replay_finance.dart`، `services/interceptor/cwi_core.dart`، `cwi_sync_foundation.dart`، `services/server_proxy/server_proxy_trading.dart`/`server_proxy_master_data.dart` (`submitTableReservation`/`submitBookingDepositApplication`) | مسار إعادة التشغيل من طابور عميل قديم؛ يصل المضيف فيردّ 410 نهائياً. حذف حالات الحجز في P2 (القسم 12) |

## 5) ليس من الحجوزات (اسم مشترك، لا يُمسّ)

`fx_revaluation_dao` و`purchase_insert_support_dao`/`sales_mutations_dao` (`bookingRate` سعر الصرف)، `sales_mutations_dao` (`isBooking` يكتب فاتورة `status='booked'` وهي تبقى كما هي)، `sales_orders_dao` (حجز مخزون)، `table_checkout_coordinator`/`table_session_service`/`split_settlement_runner`/`split_*_dialog` (`reservationId` = حجز دفعة على `table_order_payments`)، `app_colors.dart` (لون)، `treasury_shift_dao`/`journal_entry_factory` (كلمة Preservation)، `activity_log_*` (أسماء أفعال تاريخية تبقى مصنَّفة)، `phone_normalizer`/`hr_payroll`/`inventory_dao`/… (تعليقات).

## 6) قرارات معلّقة (لم أحسمها)

1. ~~**زر «حجز مسبق» في نقطة بيع UralCash**~~ — **نُفِّذ حذفه بقرار المالك 2026-11-22**: حُذف الزر وعنوان «حجز مسبق»/«وضعية الحجز نشطة» من `pos/widgets/pos_header.dart`، وحُذف `PosState.isBooking` و`PosController.toggleBooking` (لا مستدعٍ آخر)، ومفتاحا `assets/i18n/en.json` «إلغاء الحجز» و«وضعية الحجز نشطة» (لا يستعملهما كود آخر؛ «حجز مسبق» **باقٍ** لأن `permission_codes`/`permission_categories` يستعملانه). صلاحية `pos_booking` بلا إنفاذ الآن فسُجِّلت في `kRetiredBookingsPermissionCodes` (`permission_retired_codes.dart`)، وشُطب مدخلها من `picposParityGaps` وإعفاء الشاهد في `picpos_permission_parity_test.dart`؛ والكود يبقى في `permission_codes`/`masterList`/البذر/الأدوار حتى P1 ([schema_201_spec.md](<schema_201_spec.md>) §8). `sales_mutations_dao.isBooking` (فاتورة `booked`) خارج النطاق ولم يُمس. الحراسة: اختبار widget في `pos_buttons_visibility_widget_test.dart` + اختبارا الحارس البنيوي في `picpos_bookings_retired_surfaces_test.dart`.
2. `permission_enforcement_registry.dart` يحمل تعليقات تاريخية تذكر `bookings_picpos/`؛ لا أثر على الكود (الحارس البنيوي يستثني التعليقات).

## 7) الأدوات

- `tool/bookings_inventory/**` و`test/tool/bookings_inventory_test.dart` و`test/helpers/bookings_inventory_fixture.dart`: **تعمل كما هي** (SQL خام على الجداول الباقية فعلياً؛ لا استيراد لكود محذوف). تبقى لأرشيف ما قبل الترقية.
- `tool/phone_e2e/**` و`tool/visual_e2e/**` و`tool/device_lab/**` و`tool/synthetic_db/**`: لا مرجع للحجوزات.
- `tool/owner_db/**` (قياس خط الأساس): يقرأ جداول الحجوزات الباقية؛ لم يتأثر.

## 8) الحراسة

الحارس البنيوي **مدمج** في [`test/unit/picpos_bookings_retired_surfaces_test.dart`](<../../test/unit/picpos_bookings_retired_surfaces_test.dart>) (مجموعة «حارسٌ بنيويّ») لا في ملف مكرَّر: الملفات والمجلد محذوفة من القرص، لا رمز حيّ (خارج التعليقات) في `lib/`، الفهرس 61 بلا شاشة ولا مدخل. واختبار 410 للمسارين في المجموعة نفسها.
