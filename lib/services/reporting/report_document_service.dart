import 'package:drift/drift.dart' show Variable;

import '../../core/constants/app_constants.dart';
import '../../core/constants/payment_methods.dart';
import '../../core/edition/edition_features.dart';
import '../../core/permissions/permission_codes.dart';
import '../../data/database/database.dart';
import '../../data/reporting/datasets/sales/sales_book.dart';
import '../../data/reporting/datasets/sales/sales_queries.dart';
import '../../domain/reporting/reporting.dart';
import 'report_center_service.dart';
import 'user_report_grants.dart';

/// معاينة المستند الأصلي من التقرير، على الرئيسي والمستقل.
///
/// يلزم فتح التقرير نفسه، وفرع المستند داخل نطاقه، وصلاحية عرض نوع المستند في
/// فرعه. والقيود لمن يفتح المحاسبة، والتكلفة لمن يراها.
class ReportDocumentService {
  ReportDocumentService(
    this.db, {
    ReportRegistry? registry,
    Future<ReportEnvironment> Function()? environment,
  })  : registry = registry ?? ReportRegistry.standard,
        _environment =
            environment ?? (() => ReportCenterService.hostEnvironment(db)),
        _sql = SalesQueries(db);

  final AppDatabase db;
  final ReportRegistry registry;
  final Future<ReportEnvironment> Function() _environment;
  final SalesQueries _sql;

  Future<ReportDocument> open(
    String reportId,
    int documentId, {
    required int userId,
    ReportOrigin? origin,
  }) async {
    ReportRejected rejected(ReportIssueCode code) =>
        ReportRejected([ReportIssue(code, reportId)]);

    final report = registry.report(reportId);
    if (report == null) throw rejected(ReportIssueCode.unknownReport);
    final kind = ReportDocumentKind.ofDataset(report.datasetId);
    if (kind == null || !(await _environment()).allows(report)) {
      throw rejected(ReportIssueCode.unavailableReport);
    }
    final grants = await UserReportGrants.load(db, userId);
    final access = grants.forReport(report);
    if (!access.canOpen(report)) {
      throw rejected(ReportIssueCode.permissionDenied);
    }
    final header = await _header(kind, documentId);
    final branchId = SalesQueries.intOf(header?['eff_branch']);
    final scope = access.allowedBranchIds;
    if (header == null || scope != null && !scope.contains(branchId)) {
      throw rejected(ReportIssueCode.documentNotFound);
    }
    final isReturn = _isReturn(kind, header);
    if (!grants.canAt(_viewCode(kind, isReturn: isReturn), branchId)) {
      throw rejected(ReportIssueCode.permissionDenied);
    }
    final document = await _document(
      kind,
      header,
      isReturn: isReturn,
      seesCost: kind == ReportDocumentKind.sale &&
          grants.canAt(PermissionCodes.productsCostView, branchId),
      seesEntries: editionAllows(EditionFeature.journals) &&
          grants.canAt(PermissionCodes.accountingView, branchId),
    );
    await _audit(report, document, userId, branchId, origin);
    return document;
  }

  static Variable<int> _id(int id) => Variable<int>(id);

  static bool _isReturn(ReportDocumentKind kind, Map<String, dynamic> row) =>
      kind == ReportDocumentKind.sale && row['sale_type'] == 'return';

  static String _viewCode(ReportDocumentKind kind, {required bool isReturn}) =>
      switch (kind) {
        ReportDocumentKind.sale when isReturn => PermissionCodes.salesReturnView,
        ReportDocumentKind.sale => PermissionCodes.salesView,
        ReportDocumentKind.purchase => PermissionCodes.purchasesView,
      };

  // ── البحث بالرقم ─────────────────────────────────────────────────────────

  /// أحدث ما يطابق. رقم أكثر تكراراً من هذا لا يُختار من قائمة أصلاً.
  static const int _maxMatches = 20;

  /// مستندات رقمها [number] كاملاً، أو تنتهي به بعد بادئتها وأصفارها:
  /// `457` يجد `INV-000457` ولا يجد `INV-100457`.
  ///
  /// الشروط شروط [open] نفسها، وما لا يحققها يسقط بصمت كغير الموجود.
  Future<List<ReportDocumentMatch>> find(
    String number, {
    required int userId,
  }) async {
    final wanted = _westernDigits(number.trim());
    if (wanted.isEmpty) return const [];
    final environment = await _environment();
    final grants = await UserReportGrants.load(db, userId);
    final found = <ReportDocumentMatch>[];
    for (final kind in ReportDocumentKind.values) {
      final reports = [
        for (final r in registry.definitions)
          if (ReportDocumentKind.ofDataset(r.datasetId) == kind &&
              environment.allows(r) &&
              grants.forReport(r).canOpen(r))
            r,
      ];
      if (reports.isEmpty) continue;
      for (final row in await _numbered(kind, wanted)) {
        final branchId = SalesQueries.intOf(row['eff_branch']);
        final isReturn = _isReturn(kind, row);
        final report = reports.where((r) {
          final scope = grants.forReport(r).allowedBranchIds;
          return scope == null || scope.contains(branchId);
        }).firstOrNull;
        if (report == null ||
            !grants.canAt(_viewCode(kind, isReturn: isReturn), branchId)) {
          continue;
        }
        found.add(ReportDocumentMatch(
          kind: kind,
          id: SalesQueries.intOf(row['id'])!,
          reportId: report.id,
          number: '${row['invoice_number']}',
          date: SalesQueries.momentOf(row['invoice_date']),
          isReturn: isReturn,
          party: row['party_name'] as String?,
          branch: row['branch_name'] as String?,
        ));
      }
    }
    return found.take(_maxMatches).toList();
  }

  Future<List<Map<String, dynamic>>> _numbered(
    ReportDocumentKind kind,
    String wanted,
  ) async {
    final (table, party, type) = switch (kind) {
      ReportDocumentKind.sale =>
        ('sales_invoices', 'customer_id', ', inv.sale_type'),
      ReportDocumentKind.purchase => ('purchase_invoices', 'supplier_id', ''),
    };
    final isSerial = RegExp(r'^\d+$').hasMatch(wanted);
    final rows = await _sql.select(
      'SELECT inv.id, inv.invoice_number, inv.invoice_date$type, '
      'COALESCE(inv.branch_id, w.branch_id) AS eff_branch, '
      'b.name AS branch_name, p.name AS party_name FROM $table inv '
      'LEFT JOIN warehouses w ON w.id = inv.warehouse_id '
      'LEFT JOIN branches b ON b.id = COALESCE(inv.branch_id, w.branch_id) '
      'LEFT JOIN parties p ON p.id = inv.$party '
      'WHERE inv.is_deleted = ${db.sqlBool(false)} AND '
      '(inv.invoice_number = ?${isSerial ? ' OR inv.invoice_number LIKE ?' : ''}) '
      'ORDER BY inv.id DESC',
      [
        Variable<String>(wanted),
        if (isSerial) Variable<String>('%$wanted'),
      ],
    );
    if (!isSerial) return rows;
    final serial = BigInt.parse(wanted);
    return [
      for (final r in rows)
        if (RegExp(r'(\d+)$').firstMatch('${r['invoice_number']}')
            case final match? when BigInt.parse(match[1]!) == serial)
          r,
    ];
  }

  static String _westernDigits(String text) =>
      text.replaceAllMapped(RegExp('[\u0660-\u0669\u06F0-\u06F9]'), (m) {
        final unit = m[0]!.codeUnitAt(0);
        return '${unit - (unit >= 0x06F0 ? 0x06F0 : 0x0660)}';
      });

  // ── المستند ──────────────────────────────────────────────────────────────

  Future<Map<String, dynamic>?> _header(ReportDocumentKind kind, int id) async {
    // فاتورة المشتريات لا تحفظ مستخدمها.
    final (table, party, user) = switch (kind) {
      ReportDocumentKind.sale => ('sales_invoices', 'customer_id', 'user_id'),
      ReportDocumentKind.purchase => ('purchase_invoices', 'supplier_id', null),
    };
    return (await _sql.select(
      'SELECT inv.*, COALESCE(inv.branch_id, w.branch_id) AS eff_branch, '
      'w.name AS warehouse_name, b.name AS branch_name, p.name AS party_name'
      '${user == null ? '' : ', u.display_name AS user_name'} '
      'FROM $table inv '
      'LEFT JOIN warehouses w ON w.id = inv.warehouse_id '
      'LEFT JOIN branches b ON b.id = COALESCE(inv.branch_id, w.branch_id) '
      'LEFT JOIN parties p ON p.id = inv.$party '
      '${user == null ? '' : 'LEFT JOIN users u ON u.id = inv.$user '}'
      'WHERE inv.id = ? AND inv.is_deleted = ${db.sqlBool(false)}',
      [_id(id)],
    ))
        .firstOrNull;
  }

  Future<ReportDocument> _document(
    ReportDocumentKind kind,
    Map<String, dynamic> h, {
    required bool isReturn,
    required bool seesCost,
    required bool seesEntries,
  }) async {
    final id = SalesQueries.intOf(h['id'])!;
    final total = minorOf(h['total']), tax = minorOf(h['tax']);
    return ReportDocument(
      kind: kind,
      id: id,
      number: '${h['invoice_number']}',
      date: SalesQueries.momentOf(h['invoice_date']),
      isReturn: isReturn,
      currencyCode: AppConstants.currencyCode,
      decimalPlaces: AppConstants.decimalPlaces,
      beforeTax: total - tax,
      tax: tax,
      discount: minorOf(h['discount']),
      total: total,
      paid: minorOf(h['paid']),
      cost: seesCost ? (await _sql.invoicesById([id]))[id]?.cost : null,
      party: h['party_name'] as String?,
      branch: h['branch_name'] as String?,
      warehouse: h['warehouse_name'] as String?,
      user: h['user_name'] as String?,
      paymentMethod: PaymentMethods.label(
          PaymentMethods.canonical(h['payment_method'] as String?)),
      lines: await _lines(kind, id),
      entries: seesEntries ? await _entries(kind, id) : null,
    );
  }

  Future<List<ReportDocumentLine>> _lines(ReportDocumentKind kind, int id) async {
    final (table, price) = switch (kind) {
      ReportDocumentKind.sale => ('sales_invoice_items', 'unit_price'),
      ReportDocumentKind.purchase => ('purchase_invoice_items', 'unit_cost'),
    };
    return [
      for (final r in await _sql.select(
        'SELECT i.quantity, i.$price AS price, i.discount, i.tax_amount, '
        'i.total, i.unit_name, p.name AS product, p.code AS code '
        'FROM $table i LEFT JOIN products p ON p.id = i.product_id '
        'WHERE i.invoice_id = ? AND i.deleted_at IS NULL ORDER BY i.id',
        [_id(id)],
      ))
        ReportDocumentLine(
          product: '${r['product'] ?? ''}',
          code: r['code'] as String?,
          quantity: (r['quantity'] as num?)?.toDouble() ?? 0,
          unit: r['unit_name'] as String?,
          unitPrice: minorOf(r['price']),
          // خصمُ سطر الشراء محفوظٌ مبلغاً.
          discount: kind == ReportDocumentKind.sale
              ? SalesQueries.lineDiscountOf({...r, 'unit_price': r['price']})
              : minorOf(r['discount']),
          tax: minorOf(r['tax_amount']),
          total: minorOf(r['total']),
        ),
    ];
  }

  /// أنواع القيود التي مرجعها رقم الفاتورة نفسه.
  static const _entryTypes = {
    ReportDocumentKind.sale: [
      'sale', 'sales_invoice', 'sale_invoice', 'cash_sale', 'credit_sale', //
      'deferred_sale', 'deferred_sale_reversal', 'sales_invoice_void',
      'sales_return', 'sales_return_damaged', 'return_cancel',
    ],
    ReportDocumentKind.purchase: [
      'purchase', 'purchase_invoice', 'purchase_invoice_void', //
      'purchase_return', 'purchase_return_reverse',
    ],
  };

  Future<List<ReportDocumentEntry>> _entries(
    ReportDocumentKind kind,
    int id,
  ) async {
    final types = [for (final t in _entryTypes[kind]!) "'$t'"].join(', ');
    final own = 'SELECT o.id FROM journal_entries o '
        'WHERE o.reference_type IN ($types) AND o.reference_id = ?';
    final rows = await _sql.select(
      'SELECT je.id, je.entry_number, je.entry_date, je.description, '
      'a.code AS account_code, a.name AS account_name, l.debit, l.credit '
      'FROM journal_entries je '
      'JOIN journal_entry_lines l ON l.entry_id = je.id '
      'JOIN accounts a ON a.id = l.account_id '
      'WHERE je.is_deleted = ${db.sqlBool(false)} '
      'AND je.is_posted = ${db.sqlBool(true)} '
      'AND ((je.reference_type IN ($types) AND je.reference_id = ?) '
      "OR (je.reference_type = 'reversal' AND je.reference_id IN ($own))) "
      'ORDER BY je.entry_date, je.id, l.id',
      [_id(id), _id(id)],
    );
    final byEntry = <int, List<Map<String, dynamic>>>{};
    for (final r in rows) {
      byEntry.putIfAbsent(SalesQueries.intOf(r['id'])!, () => []).add(r);
    }
    return [
      for (final lines in byEntry.values)
        ReportDocumentEntry(
          number: '${lines.first['entry_number']}',
          date: SalesQueries.momentOf(lines.first['entry_date']),
          description: lines.first['description'] as String?,
          lines: [
            for (final l in lines)
              ReportEntryLine(
                accountCode: '${l['account_code']}',
                account: '${l['account_name']}',
                debit: minorOf(l['debit']),
                credit: minorOf(l['credit']),
              ),
          ],
        ),
    ];
  }

  Future<void> _audit(
    ReportDefinition report,
    ReportDocument document,
    int userId,
    int? branchId,
    ReportOrigin? origin,
  ) async {
    final user = await db.getUserByIdRaw(userId);
    await db.logActivity(
      userId: userId,
      userName: user?.displayName ?? '#$userId',
      action: 'report_document_view',
      entityType: 'report',
      entityId: document.id,
      description: 'معاينة مستند ${document.number} من تقرير ${report.title()}',
      ipAddress: origin?.address,
      deviceInfo: origin?.device,
      branchId: branchId,
    );
  }
}

/// معاينة مستندات مستخدم هذا الجهاز على الرئيسي والمستقل.
class HostReportDocuments implements ReportDocumentSource {
  HostReportDocuments(this.service, this.userId);

  final ReportDocumentService service;
  final int userId;

  @override
  Future<ReportDocument> open(String reportId, int documentId) =>
      service.open(reportId, documentId, userId: userId);

  @override
  Future<List<ReportDocumentMatch>> find(String number) =>
      service.find(number, userId: userId);
}
