// قسمُ «الشيكات غير المحصَّلة» والأرقامُ الثلاثةُ أسفلَ كشف العميل (P4-أ).
//
// ═══ ما يقيسه هذا الملفّ ═══
//
// ‏١) **القسمُ يعرض الأوراقَ الواردةَ غيرَ المحصَّلة فقط** بتذييل العدد والإجمالي؛
//    المحصَّلةُ (cashed/collected) والمرتدّةُ والملغاةُ لا تدخل.
// ‏٢) **الأرقامُ الثلاثةُ**: الرصيد (1000 دائن) · منها غير محصَّل (400) · المتاحُ
//    للاسترداد (600).
// ‏٣) 🔴 **قراءةٌ فقط**: مؤشّراتُ الكشف الخمسةُ (أول الفترة · مدين · دائن · الختاميّ ·
//    المتأخّر) **متطابقةٌ قبلَ إضافة القسم وبعدَه** — لا رصيدَ ولا مجموعَ يتغيّر.
// ‏٤) حالةُ الفراغ: «لا شيكات غير محصَّلة» والمتاحُ للاسترداد = الدائنُ كلُّه.
// ‏٥) المورّد: لا قسمَ ولا استعلامَ للأوراق الواردة.
// ‏٦) الرصيدُ المدين ⇒ المتاحُ للاسترداد 0؛ والفرعُ المختارُ يصل الاستعلامَ.
// ‏٧) العيب 11: مؤشّرُ «الرصيد الختامي» يطابق الإشارة (مدين/دائن).
// ‏٨) العيب 10: نصّا الكشف يقولان ما يفعله النظام (الشيك يُخفض الرصيد عند الاستلام).
// ‏٩) العيب 13: «محصَّلة» في تبويبة الأوراق تعدّ `cashed` و`collected`.
//
// واللقطاتُ (D:\qa\screens\p4a) تُنتَج فقط حين `P4A_SNAPSHOTS=1`.
//
// ⚠️ لا قاعدةَ بيانات هنا (مزيَّفٌ للمستودع) وتفكيكُ الشجرة صريحٌ في نهاية كلّ جسم.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/repositories/parties_repository.dart';
import 'package:picpos_erp/presentation/party_statement_picpos/screens/party_statement_picpos_screen.dart';
import 'package:picpos_erp/presentation/picpos_shell/picpos_hub_kpi.dart';

import '../helpers/screenshot_fonts.dart';

final bool _kSnapshots = Platform.environment['P4A_SNAPSHOTS'] == '1';
const _kShotDir = r'D:\qa\screens\p4a2';
final _shotKey = GlobalKey();

Party _party(
  int id,
  String name, {
  bool supplier = false,
  double balance = 0,
}) => Party(
  id: id,
  code: 'P-$id',
  name: name,
  isCustomer: !supplier,
  isSupplier: supplier,
  isDeliveryCompany: false,
  isFavorite: false,
  balance: balance,
  creditLimit: 0,
  paymentTermsDays: 30,
  earlyPaymentDiscountPct: 0,
  earlyPaymentDiscountDays: 0,
  fixedDiscount: 0,
  priceLevel: 'default',
  isActive: true,
  createdAt: DateTime(2026, 1, 1),
  isGlobal: true,
  isSystemDefault: false,
  rowVersion: 0,
);

Branche _branch(int id, String name) => Branche(
  id: id,
  name: name,
  isActive: true,
  isSystemDefault: false,
  rowVersion: 0,
);

PartyStatementEntry _entry(
  String type,
  double debit,
  double credit,
  double balance, {
  String? number,
  String? ref,
}) => PartyStatementEntry(
  date: DateTime(2026, 9, 8),
  description: 'حركة $type',
  invoiceNumber: number,
  entryType: type,
  debit: debit,
  credit: credit,
  balance: balance,
  referenceType: ref,
  referenceId: number == null ? null : 7,
);

CommercialPaperData _paper(
  int id,
  String number,
  String status,
  double amount, {
  String direction = 'received',
  String bank = 'البنك العربي',
  DateTime? due,
  DateTime? deletedAt,
  int? branchId,
}) => CommercialPaperData(
  branchId: branchId,
  id: id,
  paperNumber: number,
  type: 'cheque',
  direction: direction,
  partyId: 1,
  amount: amount,
  issueDate: DateTime(2026, 8, 1),
  dueDate: due ?? DateTime(2026, 10, 1).add(Duration(days: id)),
  bankName: bank,
  status: status,
  createdAt: DateTime(2026, 8, 1),
  deletedAt: deletedAt,
  rowVersion: 0,
);

/// مستودعٌ مزيَّفٌ يسجّل ما يُسأل عنه. `noSuchMethod` يرمي على أيّ نداءٍ غير معلَن.
class _Repo implements IPartiesRepository {
  _Repo(this.party, this.entries, {this.papers = const []});

  final Party party;
  final List<PartyStatementEntry> entries;

  /// كلُّ أوراق الطرف (بالاتّجاهين) كما يعود بها المستودعُ الحقيقيّ قبل التصفية.
  final List<CommercialPaperData> papers;

  int receivedCalls = 0;

  /// كشفٌ مختلفٌ لكلّ فرعٍ مختار (الفرعُ والمدى يغيّران الكشفَ لا الأرقامَ الثلاثة).
  Map<int?, List<PartyStatementEntry>> byBranch = const {};
  final List<int?> statementBranches = [];

  @override
  Stream<List<Party>> watchAllPartiesForBranches(Set<int>? allowed) =>
      Stream.value([party]);

  @override
  Future<Party?> getPartyById(int id) async => party;

  @override
  Future<List<PartyStatementEntry>> getPartyStatement(
    int partyId, {
    DateTime? fromDate,
    DateTime? toDate,
    int? branchId,
  }) async {
    statementBranches.add(branchId);
    return byBranch[branchId] ?? entries;
  }

  @override
  Future<List<PartyOpenInvoiceRow>> getPartyOpenInvoices({
    required int partyId,
    required bool supplier,
    DateTime? asOf,
    int? branchId,
  }) async => const [];

  @override
  Future<List<PoMatchRow>> getPurchaseOrderMatches({
    required int supplierId,
    DateTime? from,
    DateTime? to,
  }) async => const [];

  @override
  Future<List<PartyPaymentMatchRow>> getPartyPaymentMatches({
    required int partyId,
    DateTime? from,
    DateTime? to,
  }) async => const [];

  @override
  Future<List<CommercialPaperData>> getPartyPapers(int partyId) async =>
      papers.where((p) => p.deletedAt == null).toList();

  @override
  Future<List<CommercialPaperData>> getPartyReceivedPapers(int partyId) async {
    receivedCalls++;
    return papers
        .where((p) => p.direction == 'received' && p.deletedAt == null)
        .toList();
  }

  @override
  Future<PartyProfileMetrics> getPartyProfileMetrics({
    required int partyId,
    required bool supplier,
  }) async => const PartyProfileMetrics(
    settledInvoices: 0,
    avgSettlementDays: 0,
    onTimeSettlements: 0,
    receivedOrders: 0,
    onTimeOrders: 0,
  );

  @override
  Future<List<PartySettlementRow>> getPartySettlementRows({
    required int partyId,
    required bool supplier,
    int limit = 6,
  }) async => const [];

  @override
  Future<int> countPartyFollowUps(int partyId, {int? invoiceId}) async => 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// كشفُ عميلٍ برصيدٍ دائن 1000: فاتورةٌ 600 ثمّ قبضُ نقدٍ 600 ثمّ شيكان 400 …
/// المهمّ للاختبار: الرصيدُ الختاميُّ للكشف.
List<PartyStatementEntry> _creditEntries() => [
  _entry('opening', 0, 0, 0),
  _entry('invoice', 200, 0, 200, number: 'INV-1', ref: 'sales_invoice'),
  _entry('receipt', 0, 800, -600, number: 'RV-1', ref: 'safe_transaction'),
  _entry('commercial_paper', 0, 400, -1000, number: 'CHQ-1'),
];

List<PartyStatementEntry> _debitEntries() => [
  _entry('opening', 0, 0, 0),
  _entry('invoice', 500, 0, 500, number: 'INV-9', ref: 'sales_invoice'),
];

/// الرجوعُ الدائنُ لنفس الدليل: دائن 1000، شيكان غير محصَّلان 250 + 150.
List<CommercialPaperData> _twoUncollected() => [
  _paper(1, 'CHQ-0001', 'pending', 250, due: DateTime(2026, 10, 5)),
  _paper(2, 'CHQ-0002', 'deposited', 150, due: DateTime(2026, 10, 20)),
  _paper(3, 'CHQ-CASHED', 'cashed', 999),
  _paper(4, 'CHQ-COLLECTED', 'collected', 999),
  _paper(5, 'CHQ-BOUNCED', 'bounced', 999),
  _paper(6, 'CHQ-CANCELLED', 'cancelled', 999),
  _paper(7, 'CHQ-OUT', 'pending', 999, direction: 'issued'),
];

Future<void> _snap(WidgetTester tester, String name) async {
  if (!_kSnapshots) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_shotKey),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_kShotDir\\$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(loadScreenshotFonts);

  Future<void> open(
    WidgetTester tester,
    _Repo repo, {
    bool supplier = false,
    double width = 1366,
    double height = 1500,
    List<Branche> branches = const [],
  }) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      RepaintBoundary(
        key: _shotKey,
        child: ProviderScope(
          overrides: [
            partiesRepositoryProvider.overrideWithValue(repo),
            branchScopeProvider.overrideWith(
              (ref) async => const BranchScope.fullAccess(),
            ),
            userAccessibleBranchesProvider.overrideWith(
              (ref) async => branches,
            ),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.lightTheme,
            builder: (context, child) =>
                Directionality(textDirection: TextDirection.rtl, child: child!),
            home: PartyStatementPicposScreen(
              partyId: repo.party.id,
              isSupplier: supplier,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> teardownTree(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  }

  /// (التسمية ← القيمة · vs) لكلّ بطاقة مؤشّرٍ ظاهرة، بالترتيب.
  List<({String label, String value, String vs})> kpis(WidgetTester tester) => [
    for (final c in tester.widgetList<PicPosHubKpiCard>(
      find.byType(PicPosHubKpiCard),
    ))
      (label: c.kpi.label, value: c.kpi.value, vs: c.kpi.vs),
  ];

  ({String label, String value, String vs}) kpi(
    WidgetTester tester,
    String label,
  ) => kpis(tester).firstWhere(
    (k) => k.label == label,
    orElse: () => fail('المؤشّر «$label» غائب'),
  );

  group('🔴 القسمُ والأرقامُ الثلاثة', () {
    testWidgets('دائن 1000 وشيكان غير محصَّلين 400: القسمُ والتذييلُ والأرقامُ', (
      tester,
    ) async {
      final repo = _Repo(
        _party(1, 'شركة النور', balance: -1000),
        _creditEntries(),
        papers: _twoUncollected(),
      );
      await open(tester, repo);

      expect(find.text('الشيكات غير المحصَّلة'), findsOneWidget);
      expect(find.text('CHQ-0001'), findsOneWidget);
      expect(find.text('CHQ-0002'), findsOneWidget);
      for (final excluded in [
        'CHQ-CASHED',
        'CHQ-COLLECTED',
        'CHQ-BOUNCED',
        'CHQ-CANCELLED',
        'CHQ-OUT',
      ]) {
        expect(find.text(excluded), findsNothing, reason: excluded);
      }
      // التذييل: العددُ والإجماليُّ.
      // مرّتان: «منها غير محصَّل» (vs) وتذييلُ القسم.
      expect(find.text('2 شيك'), findsNWidgets(2));
      expect(find.text('400.000 JOD'), findsWidgets);

      expect(kpi(tester, 'الرصيد').value, '1000.000 JOD');
      expect(kpi(tester, 'الرصيد').vs, 'دائن للعميل');
      expect(kpi(tester, 'منها غير محصَّل').value, '400.000 JOD');
      expect(kpi(tester, 'منها غير محصَّل').vs, '2 شيك');
      expect(kpi(tester, 'المتاح للاسترداد').value, '600.000 JOD');
      await _snap(tester, '01_customer_credit_1000_two_uncollected_1366');
      await teardownTree(tester);
    });

    testWidgets('🔴 القسمُ لا يغيّر مؤشّراتِ الكشف (قبل = بعد)', (tester) async {
      const five = [
        'رصيد أول الفترة',
        'إجمالي المدين',
        'إجمالي الدائن',
        'الرصيد الختامي',
        'المتأخر منه',
      ];
      Future<List<String>> run(List<CommercialPaperData> papers) async {
        final repo = _Repo(
          _party(1, 'شركة النور'),
          _creditEntries(),
          papers: papers,
        );
        await open(tester, repo);
        final out = [
          for (final l in five) '$l=${kpi(tester, l).value}|${kpi(tester, l).vs}',
        ];
        await teardownTree(tester);
        return out;
      }

      final without = await run(const []);
      final withSection = await run(_twoUncollected());
      expect(withSection, without, reason: 'القسمُ بيانٌ لا يمسّ مجاميعَ الكشف');
      expect(
        without.firstWhere((s) => s.startsWith('الرصيد الختامي')),
        'الرصيد الختامي=-1000.000 JOD|دائن للعميل',
      );
    });

    testWidgets('حالةُ الفراغ: «لا شيكات غير محصَّلة» والمتاحُ = الدائنُ كلُّه', (
      tester,
    ) async {
      final repo = _Repo(
        _party(1, 'شركة النور', balance: -1000),
        _creditEntries(),
      );
      await open(tester, repo);
      expect(find.text('الشيكات غير المحصَّلة'), findsOneWidget);
      expect(find.text('لا شيكات غير محصَّلة'), findsOneWidget);
      expect(kpi(tester, 'منها غير محصَّل').value, '0.000 JOD');
      expect(kpi(tester, 'المتاح للاسترداد').value, '1000.000 JOD');
      await _snap(tester, '02_customer_no_papers_1366');
      await teardownTree(tester);
    });

    testWidgets('دائن 300 وغير محصَّل 400 ⇒ المتاحُ للاسترداد 0', (tester) async {
      final repo = _Repo(
        _party(1, 'شركة النور', balance: -300),
        [
          _entry('opening', 0, 0, 0),
          _entry('receipt', 0, 300, -300, number: 'RV-3', ref: 'safe_transaction'),
        ],
        papers: [_paper(1, 'CHQ-0001', 'pending', 400)],
      );
      await open(tester, repo);
      expect(kpi(tester, 'الرصيد').value, '300.000 JOD');
      expect(kpi(tester, 'المتاح للاسترداد').value, '0.000 JOD');
      await teardownTree(tester);
    });

    testWidgets('🔴 الرصيدُ المدين ⇒ المتاحُ للاسترداد 0 و«مدين على العميل»', (
      tester,
    ) async {
      final repo = _Repo(
        _party(1, 'شركة النور', balance: 500),
        _debitEntries(),
        papers: [_paper(1, 'CHQ-0001', 'endorsed', 400)],
      );
      await open(tester, repo);
      expect(kpi(tester, 'الرصيد').value, '500.000 JOD');
      expect(kpi(tester, 'الرصيد').vs, 'مدين على العميل');
      expect(kpi(tester, 'المتاح للاسترداد').value, '0.000 JOD');
      expect(kpi(tester, 'المتاح للاسترداد').vs, 'لا رصيد دائن');
      // المظهَّر يُدرج بحالته (القرار 5).
      expect(find.text('CHQ-0001'), findsOneWidget);
      expect(find.text('مظهَّر'), findsOneWidget);
      await _snap(tester, '04_customer_debit_balance_1366');
      await teardownTree(tester);
    });

    testWidgets('🔴 المورّد: لا قسمَ للعملاء ولا استعلامَ للواردة', (tester) async {
      final repo = _Repo(
        _party(1, 'جهينة', supplier: true),
        [
          _entry('opening', 0, 0, 0),
          _entry('purchase', 0, 900, 900, number: 'PUR-1', ref: 'purchase_invoice'),
        ],
        papers: [_paper(1, 'CHQ-S', 'pending', 400, direction: 'issued')],
      );
      await open(tester, repo, supplier: true);
      expect(find.text('الشيكات غير المحصَّلة'), findsNothing);
      expect(find.text('منها غير محصَّل'), findsNothing);
      expect(find.text('المتاح للاسترداد'), findsNothing);
      expect(repo.receivedCalls, 0);
      expect(kpi(tester, 'الرصيد الختامي').vs, 'دائن لصالح المورد');
      await _snap(tester, '03_supplier_statement_1366');
      await teardownTree(tester);
    });

    testWidgets('🔴 (ب) الرصيدُ في الأرقام الثلاثة = parties.balance الحيّ لا الختاميّ', (
      tester,
    ) async {
      // رصيدُ الشركة الحيّ دائن 1000، لكنّ كشفَ هذا الفرع/المدى يختم عند −300.
      final repo = _Repo(
        _party(1, 'شركة النور', balance: -1000),
        [
          _entry('opening', 0, 0, 0),
          _entry('receipt', 0, 300, -300, number: 'RV-3', ref: 'safe_transaction'),
        ],
        papers: _twoUncollected(),
      );
      await open(tester, repo);
      expect(kpi(tester, 'الرصيد الختامي').value, '-300.000 JOD');
      expect(kpi(tester, 'الرصيد').value, '1000.000 JOD');
      expect(kpi(tester, 'الرصيد').vs, 'دائن للعميل');
      expect(kpi(tester, 'منها غير محصَّل').value, '400.000 JOD');
      expect(kpi(tester, 'المتاح للاسترداد').value, '600.000 JOD');
      await teardownTree(tester);
    });

    testWidgets('🔴 (ج) تغيير الفرع لا يغيّر الأرقام الثلاثة ولا القسم، ويغيّر الكشف', (
      tester,
    ) async {
      final repo = _Repo(
        _party(1, 'شركة النور', balance: -1000),
        _creditEntries(),
        papers: _twoUncollected(),
      )..byBranch = {
          2: [
            _entry('opening', 0, 0, 0),
            _entry('invoice', 40, 0, 40, number: 'INV-B2', ref: 'sales_invoice'),
          ],
        };
      await open(
        tester,
        repo,
        branches: [_branch(1, 'الفرع الرئيسي'), _branch(2, 'فرع المعادي')],
      );
      String trio() => [
        for (final l in ['الرصيد', 'منها غير محصَّل', 'المتاح للاسترداد'])
          '$l=${kpi(tester, l).value}|${kpi(tester, l).vs}',
      ].join(';');
      final before = trio();
      expect(kpi(tester, 'الرصيد الختامي').value, '-1000.000 JOD');
      expect(find.text('CHQ-0001'), findsOneWidget);
      expect(find.text('CHQ-0002'), findsOneWidget);
      expect(before, contains('الرصيد=1000.000 JOD'));

      await tester.tap(find.text('جميع الفروع'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('فرع المعادي').last);
      await tester.pumpAndSettle();

      // الكشفُ بحسب الفرع (تغيّر) …
      expect(repo.statementBranches, [null, 2]);
      expect(kpi(tester, 'الرصيد الختامي').value, '40.000 JOD');
      // … والأرقامُ الثلاثةُ والقسمُ على مستوى الشركة (لم تتغيّر).
      expect(trio(), before);
      expect(find.text('CHQ-0001'), findsOneWidget);
      expect(find.text('CHQ-0002'), findsOneWidget);
      expect(find.text('2 شيك'), findsNWidgets(2));
      await teardownTree(tester);
    });

    testWidgets('🔴 (أ) كشفٌ مصفّى بفرع 1 يُظهر الشيكين من الفرعين 400', (tester) async {
      final repo = _Repo(
        _party(1, 'شركة النور', balance: -1000),
        _creditEntries(),
        papers: [
          _paper(1, 'CHQ-B1', 'pending', 250, branchId: 1),
          _paper(2, 'CHQ-B2', 'pending', 150, branchId: 2),
        ],
      );
      await open(
        tester,
        repo,
        branches: [_branch(1, 'الفرع الرئيسي'), _branch(2, 'فرع المعادي')],
      );
      await tester.tap(find.text('جميع الفروع'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('الفرع الرئيسي').last);
      await tester.pumpAndSettle();
      expect(repo.statementBranches.last, 1);
      expect(find.text('CHQ-B1'), findsOneWidget);
      expect(find.text('CHQ-B2'), findsOneWidget);
      expect(kpi(tester, 'منها غير محصَّل').value, '400.000 JOD');
      expect(kpi(tester, 'المتاح للاسترداد').value, '600.000 JOD');
      await _snap(tester, '01_customer_branch1_cheques_two_branches_1366');
      await teardownTree(tester);
    });

    testWidgets('الإيضاحُ تحت المؤشّرات: للعميل ولا يُعرض للمورد', (tester) async {
      const note =
          'على مستوى الشركة (كل الفروع) — لا يتأثر باختيار الفرع أو الفترة';
      final c = _Repo(_party(1, 'شركة النور', balance: -1000), _creditEntries());
      await open(tester, c);
      expect(find.text(note), findsOneWidget);
      await teardownTree(tester);

      final s = _Repo(_party(1, 'جهينة', supplier: true), [
        _entry('opening', 0, 0, 0),
        _entry('purchase', 0, 900, 900, number: 'PUR-1', ref: 'purchase_invoice'),
      ]);
      await open(tester, s, supplier: true);
      expect(find.text(note), findsNothing);
      await teardownTree(tester);
    });

    testWidgets('🔴 مدى بلا حركةٍ (كشفٌ فارغ): الأرقامُ والقسمُ تبقى بالشركة', (
      tester,
    ) async {
      final repo = _Repo(
        _party(1, 'شركة النور', balance: -1000),
        const [],
        papers: _twoUncollected(),
      );
      await open(tester, repo);
      expect(kpi(tester, 'الرصيد').value, '1000.000 JOD');
      expect(kpi(tester, 'منها غير محصَّل').value, '400.000 JOD');
      expect(find.text('CHQ-0001'), findsOneWidget);
      await teardownTree(tester);
    });
  });

  group('🔴 العيب 11: مؤشّرُ «الرصيد الختامي» يطابق الإشارة', () {
    testWidgets('رصيدٌ دائنٌ للعميل لا يُكتب «مدين»', (tester) async {
      final repo = _Repo(_party(1, 'شركة النور'), _creditEntries());
      await open(tester, repo);
      expect(kpi(tester, 'الرصيد الختامي').vs, 'دائن للعميل');
      await teardownTree(tester);
    });

    testWidgets('رصيدٌ مدينٌ للعميل يبقى «مدين على العميل»', (tester) async {
      final repo = _Repo(_party(1, 'شركة النور'), _debitEntries());
      await open(tester, repo);
      expect(kpi(tester, 'الرصيد الختامي').vs, 'مدين على العميل');
      await teardownTree(tester);
    });

    testWidgets('رصيدٌ صفريّ «مسوّى»', (tester) async {
      final repo = _Repo(_party(1, 'شركة النور'), [
        _entry('opening', 0, 0, 0),
        _entry('invoice', 100, 0, 100, number: 'I', ref: 'sales_invoice'),
        _entry('receipt', 0, 100, 0, number: 'R', ref: 'safe_transaction'),
      ]);
      await open(tester, repo);
      expect(kpi(tester, 'الرصيد الختامي').vs, 'مسوّى');
      await teardownTree(tester);
    });

    testWidgets('المورّد: الإشارةُ السالبةُ «مدين على المورد»', (tester) async {
      final repo = _Repo(_party(1, 'جهينة', supplier: true), [
        _entry('opening', 0, 0, 0),
        _entry('payment', 300, 0, -300, number: 'PV-1', ref: 'safe_transaction'),
      ]);
      await open(tester, repo, supplier: true);
      expect(kpi(tester, 'الرصيد الختامي').vs, 'مدين على المورد');
      await teardownTree(tester);
    });
  });

  group('🔴 العيب 10: نصّان لا يعاكسان سلوكَ النظام', () {
    const stale = 'لا يُنقص الذمة';
    const truth = 'يُخفض الرصيد عند الاستلام';

    testWidgets('عنوانُ جدول الأوراق ونصُّ التبويبة', (tester) async {
      final repo = _Repo(
        _party(1, 'شركة النور'),
        _creditEntries(),
        papers: _twoUncollected(),
      );
      await open(tester, repo);
      await tester.tap(find.text('الأوراق والضمانات'));
      await tester.pumpAndSettle();
      final texts = tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.data ?? t.textSpan?.toPlainText() ?? '')
          .toList();
      expect(texts.where((t) => t.contains(stale)), isEmpty);
      expect(
        texts.where((t) => t.contains(truth) && t.contains('بلا حصر بالمدى')),
        isNotEmpty,
        reason: 'عنوانُ الجدول يقول الصحيح',
      );
      await teardownTree(tester);
    });
  });

  group('🔴 العيب 13: «محصَّلة» تعدّ الحالتين', () {
    testWidgets('cashed + collected = 2', (tester) async {
      final repo = _Repo(
        _party(1, 'شركة النور'),
        _creditEntries(),
        papers: [
          _paper(1, 'A', 'cashed', 100),
          _paper(2, 'B', 'collected', 50),
          _paper(3, 'C', 'pending', 70),
        ],
      );
      await open(tester, repo);
      await tester.tap(find.text('الأوراق والضمانات'));
      await tester.pumpAndSettle();
      final k = kpi(tester, 'محصَّلة');
      expect(k.value, '2');
      expect(k.vs, '150.000 JOD');
      await teardownTree(tester);
    });
  });

  group('لقطاتٌ بعرضٍ أكبر', () {
    testWidgets('1920: دائن 1000 وشيكان', (tester) async {
      final repo = _Repo(
        _party(1, 'شركة النور', balance: -1000),
        _creditEntries(),
        papers: _twoUncollected(),
      );
      await open(tester, repo, width: 1920, height: 1200);
      await _snap(tester, '05_customer_credit_1000_two_uncollected_1920');
      await teardownTree(tester);
    });

    testWidgets('1920: بلا أوراق', (tester) async {
      await open(
        tester,
        _Repo(_party(1, 'شركة النور', balance: -1000), _creditEntries()),
        width: 1920,
        height: 1200,
      );
      await _snap(tester, '06_customer_no_papers_1920');
      await teardownTree(tester);
    });

    testWidgets('1920: مورد', (tester) async {
      await open(
        tester,
        _Repo(_party(1, 'جهينة', supplier: true), [
          _entry('opening', 0, 0, 0),
          _entry('purchase', 0, 900, 900, number: 'PUR-1', ref: 'purchase_invoice'),
        ]),
        supplier: true,
        width: 1920,
        height: 1200,
      );
      await _snap(tester, '07_supplier_statement_1920');
      await teardownTree(tester);
    });

    testWidgets('1920: رصيدٌ مدين', (tester) async {
      await open(
        tester,
        _Repo(
          _party(1, 'شركة النور', balance: 500),
          _debitEntries(),
          papers: [_paper(1, 'CHQ-0001', 'endorsed', 400)],
        ),
        width: 1920,
        height: 1200,
      );
      await _snap(tester, '08_customer_debit_balance_1920');
      await teardownTree(tester);
    });
  });
}
