import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/theme/picpos_theme.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';
import 'package:picpos_erp/presentation/reports_center/library/report_library_controller.dart';
import 'package:picpos_erp/presentation/reports_center/reports_center_workspace.dart';

import 'reports_center_fixture.dart';

const _branchIds = {'الرئيسي': 1, 'إربد': 2, 'الزرقاء': 3};

/// منفّذ وهمي يصفّي فواتير الصورة ويجمعها كما يصف الطلب، كي تُختبر الواجهة على
/// طلباتها. الفترة قبل ديسمبر 2026 فيها نصف مبالغ الرئيسي وإربد وحدهما.
///
/// صحة المحرك الحقيقي في `report_library_cases.dart`.
class MockupLedgerEngine implements ReportEngine {
  final List<ReportRequest> requests = [];

  /// يغيّر النتيجة بعد حسابها: تغيّر بيانات أو فشل.
  Future<void> Function(ReportRequest request)? before;
  List<Map<String, Object?>> invoices = [...mockupInvoices];

  static const _sums = [
    'sales_before_tax', 'sales_tax', 'sales_total', 'sales_paid', //
    'sales_remaining',
  ];

  static int _customerId(Object? name) =>
      11 + mockupInvoices.indexWhere((r) => r['customer'] == name);

  Iterable<Map<String, Object?>> _facts(ReportRequest r) sync* {
    final past = r.period!.from.isBefore(DateTime(2026, 12));
    bool accepts(String filter, int id) {
      final wanted = r.filters[filter];
      if (wanted == null) return true;
      return wanted is List ? wanted.contains(id) : wanted == id;
    }

    for (final row in invoices) {
      final branch = _branchIds[row['branch']]!;
      final customer = _customerId(row['customer']);
      if (!accepts('branch', branch) || !accepts('customer', customer)) continue;
      if (past && branch == 3) continue;
      yield {
        ...row,
        'branch.id': branch,
        'customer.id': customer,
        if (past)
          for (final id in _sums) id: (row[id]! as int) ~/ 2,
      };
    }
  }

  static Map<String, num?> _totals(List<Map<String, Object?>> rows) => {
        for (final id in _sums)
          id: rows.fold<int>(0, (sum, r) => sum + (r[id]! as int)),
      };

  static List<Map<String, Object?>> _group(
      List<Map<String, Object?>> rows, String by) {
    final buckets = <Object?, List<Map<String, Object?>>>{};
    for (final r in rows) {
      buckets.putIfAbsent(r[by], () => []).add(r);
    }
    return [
      for (final MapEntry(:key, :value) in buckets.entries)
        {
          by: key,
          '$by.id': ?value.first['$by.id'],
          'date': value.first['date'],
          ..._totals(value),
          'rows': value.length,
        },
    ];
  }

  @override
  Future<ReportResult> run(ReportRequest request,
      {required ReportAccess access}) async {
    requests.add(request);
    await before?.call(request);
    final facts = _facts(request).toList();
    final by = request.groupBy?.firstOrNull;
    final rows = by == null ? facts : _group(facts, by);
    for (final s in (request.sort ?? const <ReportSort>[]).reversed) {
      final order = {for (final (i, r) in rows.indexed) r: i};
      rows.sort((a, b) {
        final c = (a[s.id]! as Comparable).compareTo(b[s.id]! as Comparable);
        return c == 0 ? order[a]! - order[b]! : (s.descending ? -c : c);
      });
    }
    final totals = _totals(facts);
    final total = totals['sales_total']! as int;
    return ReportResult(
      executionId: 'run-${requests.length}',
      reportId: request.reportId,
      extractedAt: DateTime(2026, 12, 27, 10, 15),
      currencyCode: 'JOD',
      decimalPlaces: 3,
      rows: rows
          .skip(request.allRows ? 0 : (request.page - 1) * request.pageSize)
          .take(request.allRows ? rows.length : request.pageSize)
          .toList(),
      rowCount: rows.length,
      page: request.page,
      pageSize: request.pageSize,
      totals: totals,
      kpis: {
        'sales_total': total,
        'sales_before_tax': totals['sales_before_tax'],
        'sales_tax': totals['sales_tax'],
        'sales_count': facts.length,
        'average_invoice': divideMinor(total, facts.length),
      },
      subtotals: [
        for (final id in request.subtotalBy)
          for (final g in _group(facts, id))
            ReportSubtotal(
              keys: {id: g[id], if (g['$id.id'] != null) '$id.id': g['$id.id']},
              rowCount: g['rows']! as int,
              totals: {for (final m in _sums) m: g[m] as num?},
            ),
      ],
    );
  }
}

/// مكتبة في الذاكرة بقواعد الإصدار نفسها. [failure] يُرمى من كل كتابة.
class MemoryLibraryStore implements ReportLibraryStore {
  MemoryLibraryStore({this.shareBranches = const {}, this.shareAll = false});

  final Map<int, String> shareBranches;
  final bool shareAll;
  final Set<String> favorites = {};
  final List<String> opened = [];
  final Map<String, SavedReportView> views = {};
  Object? failure;
  var _serial = 0;

  void _check() {
    if (failure case final error?) throw error;
  }

  @override
  Future<ReportLibrary> load() async => ReportLibrary(
        favorites: [...favorites],
        recent: opened.reversed.toSet().toList(),
        views: [...views.values],
        shareBranches: shareBranches,
        canShareWithAll: shareAll,
      );

  @override
  Future<void> setFavorite(String key, {required bool favorite}) async {
    _check();
    favorite ? favorites.add(key) : favorites.remove(key);
  }

  @override
  Future<void> markOpened(String key) async => opened.add(key);

  @override
  Future<SavedReportView> saveView(ReportViewDraft draft) async {
    _check();
    final id = draft.id ?? 'v${++_serial}';
    if (draft.id != null && views[id]?.version != draft.version) {
      throw const ReportLibraryRejected(ReportLibraryIssue.viewConflict);
    }
    return views[id] = SavedReportView(
      id: id,
      reportId: draft.reportId,
      name: draft.name,
      config: ReportViewConfig.decode(draft.config.encode()),
      version: draft.version + 1,
      visibility: draft.visibility,
      branchId: draft.branchId,
      isDefault: draft.isDefault,
    );
  }

  @override
  Future<void> deleteView(String id, {required int version}) async {
    _check();
    views.remove(id);
  }
}

class MockupDocuments implements ReportDocumentSource {
  final List<(String, int)> opened = [];

  @override
  Future<List<ReportDocumentMatch>> find(String number) async => [
        for (final r in mockupInvoices)
          if (r['document'] == number)
            ReportDocumentMatch(
              kind: ReportDocumentKind.sale,
              id: r['document.id']! as int,
              reportId: 'sales_main',
              number: number,
              date: r['date']! as DateTime,
              isReturn: false,
              party: r['customer'] as String?,
              branch: r['branch'] as String?,
            ),
      ];

  @override
  Future<ReportDocument> open(String reportId, int documentId) async {
    opened.add((reportId, documentId));
    final row = mockupInvoices.firstWhere((r) => r['document.id'] == documentId);
    final total = row['sales_total']! as int, tax = row['sales_tax']! as int;
    return ReportDocument(
      kind: ReportDocumentKind.sale,
      id: documentId,
      number: '$documentId',
      date: DateTime(2026, 12, 27, 12, 30),
      isReturn: false,
      currencyCode: 'JOD',
      decimalPlaces: 3,
      beforeTax: total - tax,
      tax: tax,
      discount: 0,
      total: total,
      paid: total,
      cost: (total - tax) * 6 ~/ 10,
      party: row['customer'] as String?,
      branch: row['branch'] as String?,
      warehouse: 'مستودع ${row['branch']}',
      user: 'أحمد',
      paymentMethod: 'نقدي',
      lines: [
        ReportDocumentLine(
            product: 'ورق طباعة A4',
            code: 'P-100',
            quantity: 40,
            unit: 'كرتون',
            unitPrice: 12500,
            discount: 0,
            tax: tax ~/ 2,
            total: 500000 + tax ~/ 2),
        ReportDocumentLine(
            product: 'حبر طابعة أسود',
            code: 'P-207',
            quantity: 16,
            unit: 'حبة',
            unitPrice: 20000,
            discount: 0,
            tax: tax - tax ~/ 2,
            total: total - 500000 - tax ~/ 2),
      ],
      entries: [
        ReportDocumentEntry(
          number: 'JE-2026-0457',
          date: DateTime(2026, 12, 27, 12, 30),
          description: 'قيد فاتورة مبيعات $documentId',
          lines: [
            ReportEntryLine(
                accountCode: '1101', account: 'الصندوق', debit: total, credit: 0),
            ReportEntryLine(
                accountCode: '4101',
                account: 'المبيعات',
                debit: 0,
                credit: total - tax),
            ReportEntryLine(
                accountCode: '2105',
                account: 'ضريبة المخرجات',
                debit: 0,
                credit: tax),
          ],
        ),
      ],
    );
  }
}

Future<void> pumpWorkspace(
  WidgetTester tester,
  ReportLibraryController library, {
  ReportDocumentSource? documents,
  Size size = const Size(1366, 768),
  bool dark = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: dark ? PicPosTheme.darkTheme : PicPosTheme.lightTheme,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Scaffold(
        body: ReportsCenterWorkspace(
          library: library,
          documents: documents ?? MockupDocuments(),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}
