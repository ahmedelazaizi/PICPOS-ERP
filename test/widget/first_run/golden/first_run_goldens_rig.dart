// منصّةُ مشاهد اللقطات الذهبية لمعالج «إعداد البدء»: مسوداتٌ ثابتة (بلا تاريخ ولا معرّفات
// عشوائية) وأسرارٌ وهمية وإجراءاتٌ حقيقية على الواجهة (نقراتٌ) عبر مزيّفات `FirstRunHarness`.
//
// الثبات: السنة المالية مثبَّتة في المسودة، ومعرّفُ المسودة ثابت، ومؤشّرُ الكتابة
// حتميّ (`EditableText.debugDeterministicCursor`)، وتُفكّ الشجرةُ في النهاية فلا مؤقّتات.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/brand.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_draft.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_packs.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_path.dart';
import 'package:picpos_erp/presentation/screens/first_run/first_run_controller.dart';
import 'package:picpos_erp/presentation/screens/first_run/first_run_view_state.dart';

import '../first_run_test_kit.dart';
import 'first_run_goldens_manifest.dart';

const _admin = 'S3cretPass';

/// خطُّ الأيقونات الحقيقي: بدونه تُرسم الأيقونات مربّعاتٍ فارغة في اختبارات الودجت.
Future<void> loadMaterialIconsFont() async {
  final loader = FontLoader('MaterialIcons')
    ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
  await loader.load();
}

/// مسودّةٌ ثابتةٌ كاملةٌ للمسار، عند الخطوة [step] (والخطواتُ قبلها «منجزة»).
FirstRunDraft goldenDraft(FirstRunPath path, int step) {
  var d = FirstRunDraft(
    draftId: 'golden-draft',
    path: path,
    step: step,
    maxStep: step,
    fiscalYear: 2026,
  );
  if (path != FirstRunPath.branch) {
    d = d.copyWith(
      pack: path == FirstRunPath.hq ? FirstRunPack.full : FirstRunPack.restaurant,
      companyName: 'مطعم الياسمين',
      companyNameEn: 'Yasmine Restaurant',
      companyPhone: '+962 6 555 0123',
      companyAddress: 'عمّان، الدوار السابع',
      taxNumber: '123456789',
      currency: 'JOD',
      vatRate: 16,
      vatRateTouched: true,
      branchName: 'الفرع الرئيسي',
      branchCode: 'MAIN',
      warehouseName: 'المخزن الرئيسي',
      tablesCount: '12',
    );
  }
  if (path == FirstRunPath.hq) {
    d = d.copyWith(
      branches: const [
        FirstRunBranchRow(code: 'AMM', name: 'فرع عمّان'),
        FirstRunBranchRow(code: 'IRB', name: 'فرع إربد'),
      ],
      hqUsers: const [
        FirstRunUserRow(
          name: 'كاشير عمّان',
          username: 'cash.amm',
          roleId: 2,
          roleName: 'كاشير',
          scope: 'AMM',
          rowId: 1,
        ),
        FirstRunUserRow(
          name: 'مدير إربد',
          username: 'mgr.irb',
          roleId: 7,
          roleName: 'مدير فرع',
          scope: 'IRB',
          rowId: 2,
        ),
      ],
    );
  }
  if (path == FirstRunPath.branch) {
    d = d.copyWith(
      endpoint: '192.168.1.10',
      deviceName: 'POS-AMM-01',
      selectedBranchId: step >= 3 ? 7 : null,
      selectedBranchName: step >= 3 ? 'فرع عمّان' : '',
      selectedBranchCode: step >= 3 ? 'AMM' : '',
      accountUsername: step >= 4 ? 'cash.amm' : '',
    );
  }
  return d;
}

FirstRunSecrets goldenSecrets(FirstRunPath path, {bool shortAdmin = false}) {
  final admin = shortAdmin ? 'abc12' : _admin;
  return switch (path) {
    FirstRunPath.hq => FirstRunSecrets(
      adminPassword: admin,
      adminPasswordConfirm: admin,
      developerPassword: 'dev123',
      developerPasswordConfirm: 'dev123',
      pgPassword: 'pg-secret',
      userPasswords: const {1: 'Cashier#Pass1', 2: 'Manager#Pass2'},
    ),
    FirstRunPath.branch => const FirstRunSecrets(
      pairingCode: 'ABCD2345',
      accountPassword: 'Good#Pass1',
    ),
    _ => FirstRunSecrets(
      adminPassword: admin,
      adminPasswordConfirm: admin,
      developerPassword: 'dev123',
      developerPasswordConfirm: 'dev123',
    ),
  };
}

MemorySettings _settings(GoldenScene sc) {
  final step = sc.step;
  final draft = sc.kind == GoldenKind.errCurrencyMissing
      ? goldenDraft(sc.path, step).copyWith(currency: '')
      : goldenDraft(sc.path, step);
  final s = MemorySettings()
    ..values['setup_draft_v2'] = jsonEncode(draft.toJson());
  if (sc.path == FirstRunPath.branch) {
    // أعلامُ الحقائق: الربطُ يُشتقّ من عنوان الخادم، والمزامنةُ من علمها.
    final linked = step >= 2 || sc.kind == GoldenKind.errSyncInterrupted;
    if (linked) s.values['network_server_address'] = '192.168.1.10:8080';
    if (step >= 3 && sc.kind != GoldenKind.errSyncInterrupted) {
      s.values['client_first_sync_completed'] = 'true';
    }
  }
  return s;
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 80));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String key) async {
  await tapKey(tester, key);
  await tester.pump(const Duration(milliseconds: 80));
  await _settle(tester);
}

/// يبني المشهدَ [sc] بعرض [width] ويلتقط لقطته الذهبية ثم يفكّ الشجرة.
Future<void> captureGoldenScene(
  WidgetTester tester,
  GoldenScene sc,
  int width,
) async {
  EditableText.debugDeterministicCursor = true;
  WidgetsApp.debugAllowBannerOverride = false; // لا شريطَ DEBUG في الزاوية
  addTearDown(() {
    EditableText.debugDeterministicCursor = false;
    WidgetsApp.debugAllowBannerOverride = true;
  });
  useLocale(english: false);

  final persistence = RecordingPersistence()
    ..branches = [testBranch(7, 'فرع عمّان', 'AMM')];
  if (sc.kind == GoldenKind.finishFailed &&
      sc.path == FirstRunPath.standalone) {
    persistence.failOnKey = 'tax_enabled';
  }
  final h = FirstRunHarness(settings: _settings(sc), persistence: persistence);
  if (sc.kind == GoldenKind.errPostgresFailed) {
    h.provisioning.provisionError = 'password authentication failed';
  }
  if (sc.kind == GoldenKind.errSyncInterrupted) h.link.online = false;
  if (sc.kind == GoldenKind.finishFailed && sc.path == FirstRunPath.hq) {
    h.writer.failWith = StateError('disk full');
  }

  // يضبط الحجمَ الفعلي و`devicePixelRatio = 1` ويُعيدهما عند نهاية الاختبار.
  await h.pump(
    tester,
    dark: sc.dark,
    size: Size(width.toDouble(), kGoldenResolutions[width]!.toDouble()),
  );
  // الشعارُ يُفكّ ترميزه بشكلٍ غير متزامن: نحمّله مسبقاً كي يظهر في اللقطة.
  final ctx = tester.element(find.byType(MaterialApp));
  await tester.runAsync(() => precacheImage(const AssetImage(Brand.logoAsset), ctx));
  final ctl = h.container.read(firstRunControllerProvider.notifier);
  ctl.updateSecrets(
    (_) => goldenSecrets(
      sc.path,
      shortAdmin: sc.kind == GoldenKind.errPasswordShort,
    ),
  );

  final hq = sc.path == FirstRunPath.hq;
  final branch = sc.path == FirstRunPath.branch;
  final provisionedByTap =
      sc.step == 2 &&
      hq &&
      (sc.kind == GoldenKind.page || sc.kind == GoldenKind.errPostgresFailed);
  if (hq && !provisionedByTap) {
    ctl.update(
      (d) => d.copyWith(checks: d.checks.copyWith(provisioned: sc.step > 2)),
    );
  }
  if (branch && sc.step >= 5) {
    ctl.update(
      (d) => d.copyWith(checks: d.checks.copyWith(accountVerified: true)),
    );
  }
  h.container.read(firstRunSubPageProvider.notifier).select(sc.sub);
  await _settle(tester);

  switch (sc.kind) {
    case GoldenKind.page:
      if (provisionedByTap) await _tap(tester, 'first_run_pg_provision');
      if (branch && sc.step == 1) await _tap(tester, 'first_run_link_connect');
      if (branch && sc.step == 4) await _tap(tester, 'first_run_account_verify');
    case GoldenKind.pageScrolled:
      await scrollFullyIntoView(
        tester,
        find.byKey(const Key('first_run_hq_branch_add')),
      );
    case GoldenKind.errPasswordShort || GoldenKind.errCurrencyMissing:
      await _tap(tester, 'first_run_next');
    case GoldenKind.errPostgresFailed:
      await _tap(tester, 'first_run_pg_provision');
      await _tap(tester, 'first_run_next');
    case GoldenKind.errSyncInterrupted:
      await _tap(tester, 'first_run_sync_start');
      await _tap(tester, 'first_run_next');
    case GoldenKind.finishFailed || GoldenKind.success:
      await _tap(tester, 'first_run_finish');
  }
  await _settle(tester);

  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('goldens/${sc.fileFor(width)}'),
  );
  await h.teardown(tester);
}
