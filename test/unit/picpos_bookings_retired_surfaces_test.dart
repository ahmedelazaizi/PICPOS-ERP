// S2.2 — بقيةُ أسطح الحجوزات المتقاعدة في PicPos (قائمة الطاولات، الصلاحيات،
// الإعدادات، الـAPI، مدخل الخدمة، المنح التلقائي، مهمّة الطاولات العالقة).
//
// ⚠️ `Brand.isPicPos` ثابتُ ترجمة، فكلُّ فرعٍ يُقاس بمعاملٍ صريحٍ
// `bookingsRetired` (فتُقاس الحالتان تحت أيّ علامة)، وتُقاس القيمةُ
// الافتراضيّةُ بشرطٍ على `Brand.isPicPos`: تحت PicPos تُخفي، وتحت العلامة
// الافتراضيّة UralCash لا تتغيّر. وتُشغَّل تحت البوّابتين.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/brand.dart';
import 'package:picpos_erp/core/config/business_profile.dart';
import 'package:picpos_erp/core/config/business_profile_meta.dart';
import 'package:picpos_erp/core/config/feature_key.dart';
import 'package:picpos_erp/core/config/feature_policy.dart';
import 'package:picpos_erp/core/config/picpos_bookings_retirement.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/models/table_actions.dart';
import 'package:picpos_erp/domain/models/table_status.dart';
import 'package:picpos_erp/presentation/party_statement_picpos/screens/party_statement_picpos_screen.dart'
    show customerStatementTabIds;
import 'package:picpos_erp/presentation/party_statement_picpos/widgets/party_reservations_tab.dart';
import 'package:picpos_erp/presentation/screens/role_management/data/permission_categories.dart';
import 'package:picpos_erp/services/api/api_data_handler.dart';
import 'package:picpos_erp/services/booking_actions_service.dart';
import 'package:picpos_erp/services/picpos_bookings_retirement_task.dart';
import 'package:picpos_erp/services/role_grant_preflight_service.dart';
import 'package:shelf/shelf.dart';

String _read(String p) => File(p).readAsStringSync();

void main() {
  group('الحارس الواحد', () {
    test('kBookingsRetired = Brand.isPicPos (وUralCash لا يتغيّر)', () {
      expect(kBookingsRetired, Brand.isPicPos);
    });

    test('الرمزُ الآليّ ثابتٌ', () {
      expect(kBookingsRetiredCode, 'bookings_retired');
      expect(const BookingsRetiredException().code, 'bookings_retired');
    });
  });

  group('الطاولات: لا «حجز طاولة»', () {
    test('متقاعدةٌ ⇒ لا reserve في أيّ حالة، وباقي الأفعال كما هي', () {
      for (final s in [...TableStatus.all, 'غير معروفة']) {
        final retired = actionsForStatus(s, bookingsRetired: true);
        final live = actionsForStatus(s, bookingsRetired: false);
        expect(retired, isNot(contains(TableAction.reserve)), reason: s);
        expect(retired, live.where((a) => a != TableAction.reserve).toList(),
            reason: 'لا فعلَ آخر يضيع: $s');
      }
    });

    test('غيرُ متقاعدةٍ ⇒ المتاحةُ تحمل reserve كما كانت (العلامةُ الأخرى)', () {
      expect(actionsForStatus(TableStatus.available, bookingsRetired: false),
          const [
            TableAction.open,
            TableAction.reserve,
            TableAction.changeStatus,
            TableAction.log,
          ]);
    });

    test('الافتراضُ يتبع العلامة', () {
      expect(actionsForStatus(TableStatus.available).contains(TableAction.reserve),
          !Brand.isPicPos);
    });

    test('صلاحيةُ الفعل نفسُها لا تتبدّل (الرموزُ تبقى)', () {
      expect(permissionForAction(TableAction.reserve),
          PermissionCodes.tablesReserve);
    });

    test('حوارُ الحجز يعود مبكّراً بالحارس (لا فتحَ ولو وصل النداء)', () {
      final src =
          _read('lib/presentation/screens/tables/table_reservation_dialog.dart');
      expect(src, contains('bool bookingsRetired = kBookingsRetired'));
      expect(src, contains('if (bookingsRetired) return;'));
    });
  });

  group('كشف العميل', () {
    test('لا تبويبَ حجوزات حين تتقاعد، وبقيةُ التبويبات بترتيبها', () {
      final live = customerStatementTabIds(bookingsRetired: false);
      final retired = customerStatementTabIds(bookingsRetired: true);
      expect(live.last, 'reservations');
      expect(retired, isNot(contains('reservations')));
      expect(retired, live.where((i) => i != 'reservations').toList());
    });

    test('الافتراضُ يتبع العلامة', () {
      expect(customerStatementTabIds().contains('reservations'),
          !Brand.isPicPos);
      expect(partyReservationsTabVisible(), !Brand.isPicPos);
    });
  });

  group('الصلاحيات في محرّر الأدوار', () {
    final hidden = {
      ...kBookingsRetiredHiddenPermissionCodes,
      ...permissionCategories['bookings']!.permissions.keys,
    };

    test('متقاعدةٌ ⇒ لا فئةَ bookings ولا pos_booking ولا tables_reserve', () {
      final v = visiblePermissionCategories(bookingsRetired: true);
      expect(v.containsKey('bookings'), isFalse);
      final codes = {for (final c in v.values) ...c.permissions.keys};
      expect(codes.intersection(hidden), isEmpty);
      // لا يضيع شيءٌ آخر: كلُّ ما عدا المخفيّ باقٍ.
      final all = {
        for (final c in permissionCategories.values) ...c.permissions.keys
      };
      expect(codes, all.difference(hidden));
    });

    test('غيرُ متقاعدةٍ ⇒ الخريطةُ الكاملةُ بلا تغيير', () {
      final v = visiblePermissionCategories(bookingsRetired: false);
      expect(v.keys, permissionCategories.keys);
      expect(v['pos']!.permissions.containsKey('pos_booking'), isTrue);
    });

    test('الرموزُ تبقى في الخريطة الكاملة وmasterList (حتى 6-ب)', () {
      expect(permissionCategories['bookings'], isNotNull);
      final master = PermissionCodes.masterList.map((m) => m['code']).toSet();
      expect(master, containsAll(hidden));
    });

    test('الواجهةُ تقرأ المرئيّةَ لا الكاملة', () {
      expect(
          _read('lib/presentation/screens/role_management/widgets/permissions_panel.dart'),
          contains('visiblePermissionCategories()'));
      expect(_read('lib/presentation/screens/enhanced_role_management_screen.dart'),
          contains('visiblePermissionCategories()[categoryKey]'));
    });
  });

  group('الإعدادات والميزات', () {
    test('مفتاحُ feature.pos.reservations يُخفى وحدَه', () {
      expect(
          isFeatureKeyHiddenByBookingsRetirement(FeatureKey.posReservations,
              bookingsRetired: true),
          isTrue);
      for (final k in FeatureKey.values.where((k) => k != FeatureKey.posReservations)) {
        expect(
            isFeatureKeyHiddenByBookingsRetirement(k, bookingsRetired: true),
            isFalse,
            reason: '$k');
      }
      expect(
          isFeatureKeyHiddenByBookingsRetirement(FeatureKey.posReservations,
              bookingsRetired: false),
          isFalse);
      expect(FeatureKey.posReservations.settingKey, 'feature.pos.reservations');
    });

    test('FeaturePolicy.reservationsEnabled لا يُمسّ (مشتركٌ ومحروس)', () {
      expect(
          FeaturePolicy.fromProfile(BusinessProfile.restaurant)
              .reservationsEnabled,
          isTrue);
    });

    test('معاينةُ ملفّات النشاط لا تعرض الحجوزات متقاعدةً، وتعرضها خلافَ ذلك', () {
      BusinessProfileMeta restaurant(bool retired) => BusinessProfileMeta.build(
            profile: BusinessProfile.restaurant,
            arabicName: 'م',
            arabicDescription: 'د',
            bookingsRetired: retired,
          );
      final retired = restaurant(true);
      expect(retired.enabledByDefault, isNot(contains(FeatureKey.posReservations)));
      expect(retired.disabledByDefault, isNot(contains(FeatureKey.posReservations)));
      final live = restaurant(false);
      expect(live.enabledByDefault, contains(FeatureKey.posReservations));
    });

    test('شاشةُ أدوات المطوّر تتجاوز المفتاح المخفيّ', () {
      expect(_read('lib/presentation/screens/developer_tools_screen.dart'),
          contains('isFeatureKeyHiddenByBookingsRetirement(k)'));
    });
  });

  group('نصوص الإعدادات ووصف الملفّات', () {
    test('محوّل نوع النشاط ووصف ملفّ المطعم يحرسهما الحارس الواحد', () {
      expect(
          _read('lib/presentation/settings_picpos/screens/general_settings_widgets_picpos.dart'),
          contains('kBookingsRetired'));
      expect(_read('lib/core/config/business_profile_meta.dart'),
          contains('kBookingsRetired'));
    });
  });

  group('تطبيقات الهاتف والحزم', () {
    test('لا ذكرَ للحجوزات في mobile*/ ولا packages/ سوى ثابت لونٍ', () {
      final hits = <String>[];
      final pattern = RegExp('booking|reservation|حجز|حجوزات', caseSensitive: false);
      for (final root in [
        ...Directory('.')
            .listSync()
            .whereType<Directory>()
            .where((d) => d.uri.pathSegments.where((s) => s.isNotEmpty).last.startsWith('mobile')),
        Directory('packages'),
      ]) {
        if (!root.existsSync()) continue;
        for (final f in root.listSync(recursive: true).whereType<File>()) {
          final p = f.path.replaceAll('\\', '/');
          if (!p.endsWith('.dart') ||
              p.contains('/build/') ||
              p.contains('/.dart_tool/')) {
            continue;
          }
          for (final line in f.readAsLinesSync()) {
            if (pattern.hasMatch(line) &&
                !line.contains('static const Color booking')) {
              hits.add('$p: ${line.trim()}');
            }
          }
        }
      }
      expect(hits, isEmpty,
          reason: 'ظهر مرجعُ حجوزاتٍ في الهاتف/الحزم — يلزم حارسُه: $hits');
    });
  });

  group('الـAPI', () {
    late AppDatabase db;
    late ApiDataHandler handler;
    setUp(() {
      db = AppDatabase.forTesting();
      handler = ApiDataHandler(db, {});
    });
    tearDown(() async => db.close());

    test('POST /api/table-reservations يعيد 410 برمز bookings_retired', () async {
      final res = await handler.postTableReservation(
        Request('POST', Uri.parse('http://localhost/api/table-reservations'),
            body: '{}'),
        bookingsRetired: true,
      );
      expect(res.statusCode, 410);
      final body = jsonDecode(await res.readAsString()) as Map<String, dynamic>;
      expect(body['code'], 'bookings_retired');
      expect(body['success'], isFalse);
      expect(body['error'], isA<String>());
      expect(await db.select(db.tableReservations).get(), isEmpty);
    });

    test('غيرُ متقاعدةٍ ⇒ المسارُ القديمُ (لا 410) — العلامةُ الأخرى', () async {
      final res = await handler.postTableReservation(
        Request('POST', Uri.parse('http://localhost/api/table-reservations'),
            body: '{}'),
        bookingsRetired: false,
      );
      expect(res.statusCode, isNot(410));
    });

    test('apply-deposit يبقى مفتوحاً (S2.3 يحتاجه) والمسارُ مسجَّلٌ كما كان', () {
      final src = _read('lib/services/api/data/api_data_operations.dart');
      final start = src.indexOf('Future<Response> postBookingApplyDeposit');
      expect(start, greaterThan(0));
      // آخرُ دالّةٍ في الملفّ — فالباقي كلُّه جسمُها.
      expect(src.substring(start), isNot(contains('bookingsRetired')));
      expect(src.substring(start), isNot(contains('kBookingsRetired')));
      final golden = _read('test/golden/api_routes.txt');
      expect(golden, contains('POST /api/bookings/apply-deposit'));
      expect(golden, contains('POST /api/table-reservations'));
    });
  });

  group('مدخل BookingActionsService', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase.forTesting());
    tearDown(() async => db.close());

    Future<int> create(BookingActionsService s, int serviceId) => s.create(
          customerName: 'سارة',
          serviceId: serviceId,
          startsAt: DateTime.now().add(const Duration(days: 30)),
          userId: null,
          userName: 'x',
        );

    test('متقاعدةٌ ⇒ يُرفض الإنشاءُ قبل أيّ كتابة', () async {
      final serviceId = await db
          .into(db.bookingServices)
          .insert(BookingServicesCompanion.insert(name: 'قص'));
      final s = BookingActionsService(db: db, bookingsRetired: true);
      await expectLater(
          create(s, serviceId), throwsA(isA<BookingsRetiredException>()));
      expect(await db.select(db.bookings).get(), isEmpty);
    });

    test('الافتراضُ في الخدمة المباشرة يبقى كما كان (اختباراتُ الحجوزات خضراء)',
        () async {
      final serviceId = await db
          .into(db.bookingServices)
          .insert(BookingServicesCompanion.insert(name: 'قص'));
      final id = await create(BookingActionsService(db: db), serviceId);
      expect(id, greaterThan(0));
    });

    test('المزوِّدُ الحيُّ يمرّر الحارس', () {
      expect(_read('lib/data/providers/providers.dart'),
          contains('bookingsRetired: kBookingsRetired'));
    });
  });

  group('المنح التلقائي لـbookings_view', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase.forTesting());
    tearDown(() async => db.close());

    Future<(int, int)> roleWithTablesView() async {
      // تحت العلامة الافتراضيّة يختم الإقلاعُ نفسُه علَمَ المنح قبل الاختبار.
      await db.setSetting(
          'bookings_view_from_tables_view_backfill_done', 'false');
      final roleId = await db.insertRole(name: 'نادل-اختبار');
      final all = await db.getAllPermissions();
      final tv = all.firstWhere((p) => p.code == 'tables_view').id;
      final bv = all.firstWhere((p) => p.code == 'bookings_view').id;
      await db.setRolePermissions(roleId, [tv]);
      return (roleId, bv);
    }

    Future<bool> has(int roleId, int permId) async =>
        (await db.select(db.rolePermissions).get())
            .any((r) => r.roleId == roleId && r.permissionId == permId);

    test('متقاعدةٌ ⇒ لا منح ولا ختمَ علَم', () async {
      final (roleId, bv) = await roleWithTablesView();
      final n = await RoleGrantPreflightService(db)
          .grantBookingsViewToTablesViewHoldersOnce(bookingsRetired: true);
      expect(n, 0);
      expect(await has(roleId, bv), isFalse);
      expect(
          await db.getSettingValue('bookings_view_from_tables_view_backfill_done'),
          'false');
    });

    test('غيرُ متقاعدةٍ ⇒ المنحُ كما كان', () async {
      final (roleId, bv) = await roleWithTablesView();
      final n = await RoleGrantPreflightService(db)
          .grantBookingsViewToTablesViewHoldersOnce(bookingsRetired: false);
      expect(n, greaterThanOrEqualTo(1));
      expect(await has(roleId, bv), isTrue);
    });
  });

  group('مهمّة تحرير الطاولات العالقة', () {
    late AppDatabase db;
    setUp(() async {
      db = AppDatabase.forTesting();
      // تحت PicPos تنفّذ المهمّةُ نفسُها في إقلاع القاعدة (يُثبت ربطَها) فيُختم
      // العلَمُ قبل الاختبار؛ فيُصفَّر ليقيس كلُّ اختبارٍ تشغيلَه الأوّل.
      await db.setSetting(kBookingsRetirementTablesReleasedFlag, 'false');
    });
    tearDown(() async => db.close());

    Future<int> table(String name, String status) => db
        .into(db.restaurantTables)
        .insert(RestaurantTablesCompanion.insert(
          name: name,
          status: Value(status),
        ));

    Future<String> statusOf(int id) async => (await (db.select(db.restaurantTables)
              ..where((t) => t.id.equals(id)))
            .getSingle())
        .status;

    test('تحرّر المحجوزةَ بلا طلبٍ مرّةً واحدة ولا تفعل شيئاً في الثانية', () async {
      final stuck = await table('T1', 'reserved');
      final busy = await table('T2', 'reserved');
      await db.createTableOrder(busy);
      // فتحُ الطلب يرفع الحالةَ إلى occupied؛ نُعيدها لحالةٍ شاذّةٍ (محجوزةٌ وعليها
      // طلبٌ) لنقيس أنّ المهمّة لا تمسّ ما عليه طلبٌ مفتوح.
      await db.updateTableStatus(busy, 'reserved');
      final free = await table('T3', 'available');

      final task = PicposBookingsRetirementTask(db, bookingsRetired: true);
      expect(await task.run(), 1);
      expect(await statusOf(stuck), 'available');
      expect(await statusOf(busy), 'reserved', reason: 'عليها طلبٌ مفتوح');
      expect(await statusOf(free), 'available');
      expect(await db.getSettingValue(kBookingsRetirementTablesReleasedFlag),
          'true');

      // التشغيلُ الثاني: لا أثرَ حتى لو عادت طاولةٌ إلى reserved.
      await db.updateTableStatus(stuck, 'reserved');
      expect(await task.run(), 0);
      expect(await statusOf(stuck), 'reserved');
    });

    test('لا تمسّ صفوفَ table_reservations', () async {
      final t = await table('T1', 'reserved');
      await db.into(db.tableReservations).insert(
            TableReservationsCompanion.insert(
              tableId: t,
              customerName: 'خالد',
              reservationTime: DateTime(2026, 12, 1, 20),
            ),
          );
      final before = await db.select(db.tableReservations).get();
      await PicposBookingsRetirementTask(db, bookingsRetired: true).run();
      final after = await db.select(db.tableReservations).get();
      expect(after.map((r) => r.toJson()).toList(),
          before.map((r) => r.toJson()).toList());
    });

    test('العلامةُ الأخرى: لا تفعل شيئاً ولا تختم العلَم', () async {
      final t = await table('T1', 'reserved');
      expect(await PicposBookingsRetirementTask(db, bookingsRetired: false).run(),
          0);
      expect(await statusOf(t), 'reserved');
      expect(await db.getSettingValue(kBookingsRetirementTablesReleasedFlag),
          'false');
    });

    test('الإقلاعُ نفسُه ينفّذها: grantMissingDefaultsOnce تختم العلَم تحت PicPos',
        () async {
      await db.setSetting(kBookingsRetirementTablesReleasedFlag, 'false');
      final t = await table('T1', 'reserved');
      await RoleGrantPreflightService(db).grantMissingDefaultsOnce();
      expect(await statusOf(t), Brand.isPicPos ? 'available' : 'reserved');
      expect(await db.getSettingValue(kBookingsRetirementTablesReleasedFlag),
          Brand.isPicPos ? 'true' : 'false');
    });
  });
}
