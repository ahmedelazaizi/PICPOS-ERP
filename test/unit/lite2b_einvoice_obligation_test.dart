// LITE-2b البند ٤: حقل «ملزم بالفوترة الإلكترونية؟» — توثيقٌ فقط.
//  • الافتراضيّ «غير ملزم»؛ الحفظ والقراءة والتدقيق قبل/بعد.
//  • لا يُكتب من جهاز عميل (واجهةً ولا عبر `POST /api/settings`).
//  • مفاتيحُ جديدةٌ لا تتجاوز حارسَ الإعدادات الحسّاسة (SEC-1) ولا رمزَ جديد.
//  • التاريخُ والرقمُ لا يظهران للحالة الأولى؛ نصُّ التوضيح ظاهر.
//  • لا شيءَ في وحدة الفوترة نفسِها يقرؤها.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/einvoice_obligation_gate.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/einvoice_obligation_provider.dart';
import 'package:picpos_erp/data/providers/inventory_providers.dart'
    show isClientModeProvider;
import 'package:picpos_erp/data/providers/providers.dart' show databaseProvider;
import 'package:picpos_erp/presentation/settings_picpos/widgets/einvoice_obligation_card.dart';
import 'package:picpos_erp/services/api/api_data_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/api/sensitive_settings_guard.dart';
import 'package:picpos_erp/services/einvoice_obligation_service.dart';
import 'package:picpos_erp/services/sync/host_owned_setting_keys.dart';
import 'package:shelf/shelf.dart';

const _disclaimer =
    'هذه الحالة تُسجَّل للتوثيق فقط، ولا تفعّل الإرسال ولا تُثبت الامتثال الضريبي. تفعيل الربط الإلكتروني خطوة منفصلة (وحدة الفوترة) وتُنفَّذ بقرار مدير النظام المخوَّل.';

void main() {
  group('النموذجُ الخالص', () {
    test('المفاتيحُ الثلاثة بأسمائها المطلوبة', () {
      expect(kEInvoiceObligationSettingKeys, [
        'einvoice_obligation_status',
        'einvoice_obligation_letter_date',
        'einvoice_obligation_registration_no',
      ]);
    });

    test('الافتراضيّ «غير ملزم»: الغائبُ والتالفُ والمجهول', () {
      for (final raw in [null, '', 'zzz', 'REGISTERED ']) {
        expect(EInvoiceObligationStatus.parse(raw),
            EInvoiceObligationStatus.notObliged,
            reason: '$raw');
      }
      expect(const EInvoiceObligation().status,
          EInvoiceObligationStatus.notObliged);
    });

    test('التاريخُ والرقمُ لا يظهران ولا يُخزَّنان للحالة الأولى', () {
      final v = EInvoiceObligation.fromRaw(
          status: 'not_obliged', letterDate: '2026-01-01', registrationNo: 'X1');
      expect(v.showsDetails, isFalse);
      expect(v.letterDate, isNull);
      expect(v.registrationNo, isNull);
      expect(v.toSettings()[kEInvoiceObligationLetterDateKey], '');
      expect(v.toSettings()[kEInvoiceObligationRegistrationNoKey], '');
    });

    test('للحالتين الأخريين تظهر التفاصيل', () {
      for (final s in ['letter_received', 'registered']) {
        final v = EInvoiceObligation.fromRaw(
            status: s, letterDate: '2026-01-01', registrationNo: ' R-9 ');
        expect(v.showsDetails, isTrue);
        expect(v.registrationNo, 'R-9');
        expect(v.letterDate, '2026-01-01');
      }
    });

    test('صحّةُ التاريخ', () {
      expect(isValidObligationLetterDate('2026-02-28'), isTrue);
      expect(isValidObligationLetterDate('2026-13-01'), isFalse);
      expect(isValidObligationLetterDate('2026-02-30'), isFalse);
      expect(isValidObligationLetterDate('01/02/2026'), isFalse);
      expect(isValidObligationLetterDate(null), isFalse);
    });
  });

  group('الخدمة على قاعدة', () {
    late AppDatabase db;
    late int companyUser;
    late int plainUser;

    Future<int> roleWith(String name, List<String> codes) async {
      final id =
          await db.into(db.roles).insert(RolesCompanion.insert(name: name));
      final perms = await db.getAllPermissions();
      await db.setRolePermissions(
          id, [for (final p in perms) if (codes.contains(p.code)) p.id]);
      return id;
    }

    setUp(() async {
      db = AppDatabase.forTesting();
      final r1 = await roleWith('شركة (اختبار)',
          [PermissionCodes.settingsCompany, PermissionCodes.settingsEdit]);
      final r2 =
          await roleWith('إعدادات فقط (اختبار)', [PermissionCodes.settingsEdit]);
      companyUser = await db.createUser(
          username: 'company1', password: 'Qz#L2b-Pass-4xK', displayName: 'مالك', roleId: r1);
      plainUser = await db.createUser(
          username: 'plain1', password: 'Qz#L2b-Pass-5xK', displayName: 'عادي', roleId: r2);
    });
    tearDown(() => db.close());

    const reg = EInvoiceObligation(
      status: EInvoiceObligationStatus.registered,
      letterDate: '2026-03-01',
      registrationNo: 'JO-123',
    );

    test('الافتراضيّ المقروء «غير ملزم»', () async {
      final v = await readEInvoiceObligation(db);
      expect(v.status, EInvoiceObligationStatus.notObliged);
      expect(v.letterDate, isNull);
    });

    test('حفظٌ بصلاحية الشركة، قراءةٌ، وتدقيقٌ قبل/بعد', () async {
      final out = await saveEInvoiceObligation(db,
          userId: companyUser, isClient: false, value: reg);
      expect(out, EInvoiceObligationSaveOutcome.saved);
      expect(await readEInvoiceObligation(db), reg);

      final logs = await (db.select(db.activityLogs)
            ..where((l) => l.action.equals('settings_change')))
          .get();
      final status =
          logs.singleWhere((l) => l.description.contains(kEInvoiceObligationStatusKey));
      expect(status.userId, companyUser);
      expect(status.oldValue, isNull);
      expect(status.newValue, 'registered');
      expect(status.description, contains('einvoice_obligation'));
      expect(status.createdAt, isNotNull); // متى

      // تعديلٌ ثانٍ يسجّل القيمةَ السابقة.
      await saveEInvoiceObligation(db,
          userId: companyUser,
          isClient: false,
          value: const EInvoiceObligation());
      final after = await (db.select(db.activityLogs)
            ..where((l) => l.action.equals('settings_change'))
            ..where((l) => l.newValue.equals('not_obliged')))
          .getSingle();
      expect(after.oldValue, 'registered');
      expect((await readEInvoiceObligation(db)).status,
          EInvoiceObligationStatus.notObliged);
      expect(await db.getSettingValue(kEInvoiceObligationRegistrationNoKey), '');
    });

    test('بلا settings_company: يُرفض ويُدقَّق المحاولةُ ولا يُكتب شيء', () async {
      final out = await saveEInvoiceObligation(db,
          userId: plainUser, isClient: false, value: reg);
      expect(out, EInvoiceObligationSaveOutcome.permissionDenied);
      expect(await db.getSettingValue(kEInvoiceObligationStatusKey), isNull);
      final denied = await (db.select(db.activityLogs)
            ..where((l) => l.action.equals('settings_change_denied')))
          .get();
      expect(denied, isNotEmpty);
      expect(denied.first.description, contains(PermissionCodes.settingsCompany));
    });

    test('جهازٌ عميل: لا يُكتب', () async {
      final out = await saveEInvoiceObligation(db,
          userId: companyUser, isClient: true, value: reg);
      expect(out, EInvoiceObligationSaveOutcome.clientDevice);
      expect(await db.getSettingValue(kEInvoiceObligationStatusKey), isNull);
    });

    test('تاريخٌ فاسد: يُرفض بلا كتابة', () async {
      final out = await saveEInvoiceObligation(db,
          userId: companyUser,
          isClient: false,
          value: const EInvoiceObligation(
              status: EInvoiceObligationStatus.letterReceived,
              letterDate: '2026-99-99'));
      expect(out, EInvoiceObligationSaveOutcome.invalidDate);
      expect(await db.getSettingValue(kEInvoiceObligationStatusKey), isNull);
    });

    test('المزوِّدُ يقرأ ويُبطَل بعد الحفظ', () async {
      final c = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(db),
      ]);
      addTearDown(c.dispose);
      expect((await c.read(einvoiceObligationProvider.future)).status,
          EInvoiceObligationStatus.notObliged);
    });

    group('عبر POST /api/settings (جهازٌ عميل/هاتف)', () {
      test('المفاتيحُ الثلاثة محجوبةٌ حتى لمن يملك الصلاحية', () async {
        final handler = ApiDataHandler(db, {});
        final res = await handler.postSettings(Request(
          'POST',
          Uri.parse('http://localhost:8080/api/settings'),
          body: jsonEncode({
            for (final k in kEInvoiceObligationSettingKeys) k: 'registered',
            'plain_key': 'v',
          }),
          context: {ApiUserCtx.userIdKey: companyUser},
        ));
        final body = jsonDecode(await res.readAsString()) as Map;
        expect((body['blocked'] as List).toSet(),
            kEInvoiceObligationSettingKeys.toSet());
        for (final k in kEInvoiceObligationSettingKeys) {
          expect(await db.getSettingValue(k), isNull, reason: k);
        }
        expect(await db.getSettingValue('plain_key'), 'v');
      });

      test('المفاتيحُ ضمن مفاتيح «تهبط ولا تصعد» وفي مجموعة SEC-1', () {
        for (final k in kEInvoiceObligationSettingKeys) {
          expect(isEditionConfigSettingKey(k), isTrue, reason: k);
          final g = sensitiveSettingGroupOf(k);
          expect(g, isNotNull, reason: 'لا مفتاحَ يتجاوز حارسَ الحسّاسة: $k');
          expect(g!.name, 'einvoice_obligation');
          expect(g.permission, PermissionCodes.settingsCompany);
        }
        expect(isEditionConfigSettingKey('einvoice_obligation_other'), isFalse);
      });
    });
  });

  group('البطاقة', () {
    Future<void> pump(
      WidgetTester t, {
      EInvoiceObligation value = const EInvoiceObligation(),
      bool client = false,
      List<EInvoiceObligation>? saved,
    }) async {
      await t.pumpWidget(ProviderScope(
        overrides: [
          einvoiceObligationProvider.overrideWith((ref) async => value),
          isClientModeProvider.overrideWithValue(client),
          einvoiceObligationSaverProvider.overrideWithValue((v) async {
            saved?.add(v);
            return EInvoiceObligationSaveOutcome.saved;
          }),
        ],
        child: const MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(body: SingleChildScrollView(child: EInvoiceObligationCard())),
          ),
        ),
      ));
      await t.pumpAndSettle();
    }

    testWidgets('الافتراضيّ: غير ملزم، بلا تاريخٍ ولا رقم، والتوضيحُ ظاهر',
        (t) async {
      await pump(t);
      expect(find.text('غير ملزم (الافتراضي)'), findsOneWidget);
      expect(find.byKey(const Key('einvoice_obligation_letter_date')), findsNothing);
      expect(
          find.byKey(const Key('einvoice_obligation_registration_no')), findsNothing);
      expect(find.text(_disclaimer), findsOneWidget);
    });

    testWidgets('اختيارُ «مسجَّل»: يظهر التاريخُ والرقم ويُحفَظان', (t) async {
      final saved = <EInvoiceObligation>[];
      await pump(t, saved: saved);
      await t.tap(find.byKey(const Key('einvoice_obligation_status')));
      await t.pumpAndSettle();
      await t.tap(find.text('مسجَّل في الفوترة الإلكترونية').last);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('einvoice_obligation_letter_date')), findsOneWidget);
      expect(find.byKey(const Key('einvoice_obligation_registration_no')),
          findsOneWidget);
      await t.enterText(
          find.byKey(const Key('einvoice_obligation_letter_date')), '2026-04-05');
      await t.enterText(
          find.byKey(const Key('einvoice_obligation_registration_no')), 'JO-7');
      await t.tap(find.byKey(const Key('einvoice_obligation_save')));
      await t.pumpAndSettle();
      expect(saved.single.status, EInvoiceObligationStatus.registered);
      expect(saved.single.letterDate, '2026-04-05');
      expect(saved.single.registrationNo, 'JO-7');
      expect(find.text(_disclaimer), findsOneWidget);
    });

    testWidgets('المحفوظُ المسجَّل يُعرَض بتاريخه ورقمه', (t) async {
      await pump(t,
          value: const EInvoiceObligation(
              status: EInvoiceObligationStatus.letterReceived,
              letterDate: '2026-01-02',
              registrationNo: 'A-1'));
      expect(find.text('وصل خطاب تسجيل من الجهة الضريبية'), findsOneWidget);
      expect(find.text('2026-01-02'), findsOneWidget);
      expect(find.text('A-1'), findsOneWidget);
    });

    testWidgets('جهازٌ عميل: لا زرَّ حفظ ويظهر السبب', (t) async {
      await pump(t, client: true);
      expect(find.byKey(const Key('einvoice_obligation_save')), findsNothing);
      expect(find.byKey(const Key('einvoice_obligation_client_reason')),
          findsOneWidget);
      expect(find.text(_disclaimer), findsOneWidget);
    });
  });

  group('لا استعمالَ في وحدة الفوترة ولا الإرسال', () {
    test('لا ملفَّ في lib غيرَ الواجهة والمزوِّد والخدمة يقرأ المفاتيح', () {
      final readers = <String>[];
      for (final f in Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))) {
        final s = f.readAsStringSync();
        if (s.contains('einvoice_obligation_') ||
            s.contains('kEInvoiceObligation') ||
            s.contains('einvoiceObligationProvider')) {
          readers.add(f.path.replaceAll('\\', '/'));
        }
      }
      for (final p in readers) {
        expect(p, isNot(contains('e_invoicing')), reason: p);
        expect(p, isNot(contains('einvoice_gate')), reason: p);
        expect(p, isNot(contains('einvoice_activation')), reason: p);
      }
      expect(readers, contains('lib/core/config/einvoice_obligation_gate.dart'));
    });
  });
}
