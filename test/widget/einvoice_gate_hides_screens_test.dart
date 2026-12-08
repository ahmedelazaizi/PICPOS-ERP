// (هـ) المفتاحُ الرئيسيّ مطفأ ⇒ واجهاتُ الفوترة التشغيليّة مخفيّة:
//   * شاشةُ الفوترة التشغيليّة (قوائمُ الإرسال والمتابعة) لا تُبنى.
//   * بلاطةُ `tx_einvoice` في تقارير الضرائب غائبة، والقائمةُ الجانبيّة.
// والمفتاحُ مفعَّل ⇒ ظاهرتان. والافتراضيُّ مطفأ ولا يتغيّر بيعٌ ولا طباعة.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/einvoice_gate.dart';
import 'package:picpos_erp/data/database/database.dart' as db_;
import 'package:picpos_erp/data/providers/e_invoicing_providers.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/repositories/e_invoice_repository.dart';
import 'package:picpos_erp/presentation/e_invoicing_picpos/widgets/einvoice_gate_scope.dart';

/// مستودعٌ فيه منصّةٌ مفعَّلةٌ (إعدادُ ETA)، فالمزوّدُ القديمُ كان سيعلن «eta».
class _RepoWithActiveEta implements IEInvoiceRepository {
  @override
  Future<db_.EInvoiceConfigData?> getActiveEInvoiceConfig(String p) async {
    if (p != 'eta') return null;
    return db_.EInvoiceConfigData(
      id: 1,
      platform: 'eta',
      clientId: 'cid',
      clientSecret: 'secret',
      registrationNumber: '344228891',
      activityCode: '4711',
      branchId: '0',
      documentVersion: '1.0',
      codingSystem: 'EGS',
      isProduction: true,
      isEnabled: true,
      createdAt: DateTime(2026, 1, 1),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late db_.AppDatabase db;

  setUp(() => db = db_.AppDatabase.forTesting());
  tearDown(() => db.close());

  ProviderContainer container() {
    final c = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      eInvoiceRepositoryProvider.overrideWithValue(_RepoWithActiveEta()),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  /// utoDispose: يُبقى حيّاً بمستمعٍ كي لا يُرمى أثناء التحميل.
  Future<String?> platform(ProviderContainer c) {
    c.listen(activeEInvoicePlatformProvider, (_, _) {});
    return c.read(activeEInvoicePlatformProvider.future);
  }

  Future<void> master(String v) async {
    await db.setSetting('country_code', 'EG');
    await db.setSetting(kEInvoiceMasterSettingKey, v);
  }

  group('المزوّد الذي تقرؤه القائمةُ وبلاطةُ التقارير', () {
    test('🔴 المفتاحُ مطفأ ⇒ لا منصّةَ ولو وُجد إعدادٌ مفعَّل', () async {
      await master('off');
      expect(
          await platform(container()), isNull);
    });

    test('🔴 بلا إعدادٍ للمفتاح (الافتراضيّ) ⇒ لا منصّة', () async {
      await db.setSetting('country_code', 'EG');
      expect(
          await platform(container()), isNull);
    });

    test('🔴 المفتاحُ مفعَّل ⇒ المنصّةُ ظاهرة', () async {
      await master('on');
      expect(await platform(container()),
          'eta');
    });

    test('المفتاحُ مفعَّل بلا منصّةٍ مفعَّلة ⇒ لا منصّة (كما كان)', () async {
      await master('on');
      final c = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(db),
        eInvoiceRepositoryProvider.overrideWithValue(_NoConfigRepo()),
      ]);
      addTearDown(c.dispose);
      expect(await platform(c), isNull);
    });
  });

  test('🔴 كتالوجُ الشاشات يلفّ الشاشةَ التشغيليّةَ بالغلاف (توصيلٌ لا منطق)', () {
    final src = File('lib/app_main_screen_catalog.dart').readAsStringSync();
    final i = src.indexOf('appScreen: AppScreen.eInvoice');
    expect(i, greaterThan(0));
    final block = src.substring(i, i + 400);
    expect(
        RegExp(r'EInvoiceGateScope\(\s*child:\s*const EInvoicingPicposScreen\(\)')
            .hasMatch(block),
        isTrue,
        reason: 'الشاشةُ التشغيليّةُ لا تُفتح إلا عبر EInvoiceGateScope');
  });

  group('غلافُ الشاشة التشغيليّة', () {
    Future<void> pump(WidgetTester tester) async {
      await tester.runAsync(() => db.getBranches());
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container(),
        child: const MaterialApp(
          home: EInvoiceGateScope(
              child: Scaffold(body: Text('SCREEN-BODY', key: Key('body')))),
        ),
      ));
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets('🔴 المفتاحُ مطفأ ⇒ الشاشةُ لا تُبنى ويُقال السبب',
        (tester) async {
      await tester.runAsync(() => master('off'));
      await pump(tester);
      expect(find.byKey(const Key('body')), findsNothing);
      expect(find.byKey(const Key('einvoice_gate_off_notice')), findsOneWidget);
    });

    testWidgets('🔴 الافتراضيُّ (بلا إعداد) ⇒ مخفيّة', (tester) async {
      await pump(tester);
      expect(find.byKey(const Key('body')), findsNothing);
    });

    testWidgets('🔴 المفتاحُ مفعَّل ⇒ الشاشةُ ظاهرة', (tester) async {
      await tester.runAsync(() => master('on'));
      await pump(tester);
      expect(find.byKey(const Key('body')), findsOneWidget);
      expect(find.byKey(const Key('einvoice_gate_off_notice')), findsNothing);
    });
  });
}

class _NoConfigRepo implements IEInvoiceRepository {
  @override
  Future<db_.EInvoiceConfigData?> getActiveEInvoiceConfig(String p) async =>
      null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
