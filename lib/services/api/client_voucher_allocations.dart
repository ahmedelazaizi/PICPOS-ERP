// LAN-1 — توزيعُ سندٍ أرسله جهازُ عميل على فواتير المضيف.
//
// القائمةُ (`allocations`) اقتراحٌ لا أمر: المضيفُ يجد الفاتورةَ بمعرّفها العامّ،
// ويفحص الطرفَ والحالة، ويأخذ المتبقي من قاعدته هو. وما لا يصلح لا يرفض السند:
// المالُ قُبض، فيبقى على حساب الطرف ويُقال ذلك في الردّ وعلى المستند نفسه.
//
// الرقمُ المحلّيّ (`invoiceId`) لا يُقرأ أبداً: فاتورةٌ أنشأها العميلُ رقمُها على
// المضيف غيرُه، وقد يكون الرقمُ نفسُه هنا لفاتورةٍ أخرى.
import 'package:drift/drift.dart';

import '../../core/utils/financial_utils.dart';
import '../../data/database/database.dart';
import '../voucher_allocation_reply.dart';
import '../voucher_allocation_save.dart';

/// السندُ (أو ورقةُ الشيك) الذي كُتب للتوّ على المضيف.
class HostVoucher {
  const HostVoucher({
    required this.rowId,
    required this.number,
    required this.amount,
    required this.supplier,
    required this.partyId,
    required this.safeId,
    required this.userId,
    required this.method,
    this.globalId,
    this.cheques = const [],
  });

  final int rowId;
  final String number;
  final double amount;
  final bool supplier;
  final int? partyId;

  /// `null` لشيكٍ صادر: لا خزنةَ له، وصفُّ الدفعة يلزمه واحدة.
  final int? safeId;
  final int? userId;
  final String method;

  /// معرّفُ السند؛ سندُ الشيكات تُعرَّف دفعاتُه بأوراقه.
  final String? globalId;
  final List<AllocationCheque> cheques;

  List<String> get _paymentGids => cheques.isEmpty
      ? [voucherAllocationGid(globalId!)]
      : [for (final c in cheques) chequeAllocationGid(c.paperGid)];
}

class ClientVoucherAllocations {
  ClientVoucherAllocations._();

  static bool isRequested(Map<String, dynamic> data) {
    final rows = data['allocations'];
    return rows is List && rows.isNotEmpty;
  }

  /// ما يُعلَن تغيُّره فوق جداول السند حين تصل قائمة. الفواتيرُ أوّلاً: سحبُها
  /// هو الذي يعرّف العميلَ برقمها هنا قبل أن تصل صفوفُ التوزيع.
  static Set<String> tablesFor(Map<String, dynamic> data) => isRequested(data)
      ? const {
          'sales_invoices',
          'purchase_invoices',
          'payments',
          'payment_allocations',
        }
      : const {};

  /// يوزّع [voucher] كما طلبت [data] بقدر ما تسمح به قاعدةُ المضيف.
  ///
  /// ⚠️ يُنادى **داخل معاملة السند وبعد كتابته**: كتابتُه قفلت صفَّ الطرف، فسندان
  /// معاً للطرف نفسه يقرآن المتبقي واحداً بعد الآخر.
  static Future<VoucherAllocationReply> _apply(
      AppDatabase db, Map<String, dynamic> data, HostVoucher voucher) async {
    final rows = (data['allocations'] as List).whereType<Map>().toList();
    final invoices = await _lockInvoices(db, rows, supplier: voucher.supplier);
    final granted = <int, int>{};
    final skipped = <AllocationSkip>[];
    var left = FinancialUtils.toMinorUnits(voucher.amount);
    for (final row in rows) {
      final raw = row['amount'];
      final asked = raw is num && raw.isFinite
          ? FinancialUtils.toMinorUnits(raw.toDouble())
          : 0;
      final invoice = invoices[_gidOf(row, supplier: voucher.supplier)];
      void skip(AllocationSkipReason reason, int minor) => skipped.add((
            invoiceNumber: invoice?.number ?? '${row['invoiceNumber'] ?? '-'}',
            reason: reason,
            amount: FinancialUtils.fromMinorUnits(minor),
          ));

      if (asked <= 0) {
        skip(AllocationSkipReason.invalidAmount, 0);
        continue;
      }
      if (invoice == null) {
        skip(AllocationSkipReason.notFound, asked);
        continue;
      }
      if (voucher.partyId == null || invoice.partyId != voucher.partyId) {
        skip(AllocationSkipReason.otherParty, asked);
        continue;
      }
      final open = FinancialUtils.toMinorUnits(await db.getInvoiceOpenRemaining(
              invoice.id, supplier: voucher.supplier)) -
          (granted[invoice.id] ?? 0);
      if (open <= 0) {
        skip(AllocationSkipReason.closed, asked);
        continue;
      }
      final wanted = asked < open ? asked : open;
      final taken = wanted < left ? wanted : left;
      if (taken > 0) {
        granted[invoice.id] = (granted[invoice.id] ?? 0) + taken;
        left -= taken;
      }
      if (taken < asked) {
        skip(
            taken < wanted
                ? AllocationSkipReason.exceedsVoucher
                : AllocationSkipReason.exceedsOpen,
            asked - taken);
      }
    }

    if (granted.isNotEmpty) {
      await recordReceiptAllocations(
          db,
          ReceiptAllocationSave(
            voucherRowId: voucher.rowId,
            voucherNumber: voucher.number,
            date: DateTime.now(),
            amount: voucher.amount,
            method: voucher.method,
            safeId: voucher.safeId ?? await _anySafe(db),
            partyId: voucher.partyId,
            userId: voucher.userId,
            supplier: voucher.supplier,
            cheques: voucher.cheques,
            allocationGid: voucher.globalId == null
                ? null
                : voucherAllocationGid(voucher.globalId!),
            allocations: [
              for (final MapEntry(key: id, value: minor) in granted.entries)
                (
                  invoiceType: voucher.supplier ? 'purchase' : 'sales',
                  invoiceId: id,
                  amount: FinancialUtils.fromMinorUnits(minor),
                ),
            ],
          ));
    }
    return VoucherAllocationReply(
      requested: VoucherAllocationReply.requestedIn(rows),
      applied: FinancialUtils.fromMinorUnits(
          granted.values.fold(0, (s, v) => s + v)),
      onAccount: FinancialUtils.fromMinorUnits(left),
      skipped: skipped,
    );
  }

  /// سندُ قبضٍ أو صرفٍ بصفٍّ في `safe_transactions`: يوزّعه، ويكتب على وصفه ما لم
  /// يُوزَّع؛ الوصفُ يصل كلَّ الأجهزة، والردُّ قد لا يقرؤه أحد.
  ///
  /// [duplicate]: سندٌ أُعيد إرساله. يعود ما وُزّع أوّلَ مرّة ولا يُوزَّع شيء.
  static Future<VoucherAllocationReply?> applyToVoucher(
    AppDatabase db,
    Map<String, dynamic> data, {
    required int rowId,
    required bool supplier,
    required int? partyId,
    List<AllocationCheque> cheques = const [],
    bool duplicate = false,
  }) async {
    if (!isRequested(data) || rowId <= 0) return null;
    final row = await db.getSafeTransactionById(rowId);
    if (row == null) return null;
    final voucher = HostVoucher(
      rowId: rowId,
      number: row.voucherNumber,
      amount: row.amount,
      supplier: supplier,
      partyId: partyId,
      safeId: row.safeId,
      userId: row.userId,
      method: data['paymentMethod'] as String? ??
          (cheques.isEmpty ? 'cash' : 'check'),
      globalId: row.globalId ?? 'row-$rowId',
      cheques: cheques,
    );
    if (duplicate) return _recorded(db, data, voucher);
    final reply = await _apply(db, data, voucher);
    final notice = reply.notice;
    if (notice != null) {
      await (db.update(db.safeTransactions)..where((t) => t.id.equals(rowId)))
          .write(SafeTransactionsCompanion(
              description: Value(_append(row.description, notice))));
    }
    return reply;
  }

  /// ورقةُ شيكٍ وصلت وحدها (سندُ الشيك الصادر بلا صفّ): دفعتُها باسم الورقة، فيعيد
  /// ارتدادُها ما سدّدته. والورقةُ تسدّد مرّةً واحدة مهما أُعيد إرسالها.
  static Future<VoucherAllocationReply?> applyToPaper(
      AppDatabase db, Map<String, dynamic> data, int paperId,
      {int? userId, bool duplicate = false}) async {
    if (!isRequested(data)) return null;
    final paper = await (db.select(db.commercialPapers)
          ..where((p) => p.id.equals(paperId)))
        .getSingleOrNull();
    if (paper == null) return null;
    final voucher = HostVoucher(
      rowId: paper.id,
      number: paper.paperNumber,
      amount: paper.amount,
      supplier: paper.direction == 'issued',
      partyId: paper.partyId,
      safeId: paper.safeId,
      userId: userId,
      method: 'check',
      cheques: [
        (paperGid: paper.globalId ?? 'cp-id-${paper.id}', amount: paper.amount),
      ],
    );
    final done = await _recorded(db, data, voucher);
    if (duplicate || done.applied > 0 || done.skipped.isNotEmpty) return done;
    final reply = await _apply(db, data, voucher);
    final notice = reply.notice;
    if (notice != null) {
      await (db.update(db.commercialPapers)..where((p) => p.id.equals(paperId)))
          .write(CommercialPapersCompanion(
              notes: Value(_append(paper.notes, notice))));
    }
    return reply;
  }

  static String _append(String? text, String notice) =>
      text == null || text.isEmpty ? notice : '$text | $notice';

  /// ما وُزّع حين وصل السندُ أوّلَ مرّة، من دفعاته المحفوظة.
  static Future<VoucherAllocationReply> _recorded(
      AppDatabase db, Map<String, dynamic> data, HostVoucher voucher) async {
    final payments = await (db.select(db.payments)
          ..where((p) => p.globalId.isIn(voucher._paymentGids)))
        .get();
    final rows = await (db.select(db.paymentAllocations)
          ..where((a) => a.paymentId.isIn([for (final p in payments) p.id])))
        .get();
    final asked = (data['allocations'] as List).whereType<Map>().toList();
    final invoices = await _lockInvoices(db, asked, supplier: voucher.supplier);
    final wanted = {for (final i in invoices.values) i.id};
    // الصفُّ السالب عكسُ ارتدادِ شيك، لا نقصٌ فيما وُزّع يومَها.
    var applied = 0, elsewhere = 0;
    for (final a in rows.where((a) => a.allocatedAmount > 0)) {
      final minor = FinancialUtils.toMinorUnits(a.allocatedAmount);
      wanted.contains(a.invoiceId) ? applied += minor : elsewhere += minor;
    }
    return VoucherAllocationReply(
      requested: VoucherAllocationReply.requestedIn(asked),
      applied: FinancialUtils.fromMinorUnits(applied),
      onAccount: FinancialUtils.fromMinorUnits(
          FinancialUtils.toMinorUnits(voucher.amount) - applied - elsewhere),
      // شيكٌ محفوظٌ سدّد فواتيرَ أخرى من قبل لا يسدّد هذه.
      skipped: [
        if (elsewhere > 0)
          for (final i in invoices.values)
            if (!rows.any((a) => a.invoiceId == i.id))
              (
                invoiceNumber: i.number,
                reason: AllocationSkipReason.chequeUsed,
                amount: 0,
              ),
      ],
    );
  }

  static String? _gidOf(Map row, {required bool supplier}) {
    final gid = row['invoiceGlobalId'];
    return row['invoiceType'] == (supplier ? 'purchase' : 'sales') &&
            gid is String &&
            gid.isNotEmpty
        ? gid
        : null;
  }

  /// فواتيرُ القائمة بمعرّفها العامّ، مقفلةً على PostgreSQL بترتيبٍ ثابت: مرتجعٌ أو
  /// سدادٌ مباشر لا يقفل صفَّ الطرف أوّلاً.
  static Future<Map<String?, ({int id, String number, int? partyId})>>
      _lockInvoices(AppDatabase db, List<Map> rows,
          {required bool supplier}) async {
    final gids = {for (final r in rows) ?_gidOf(r, supplier: supplier)};
    if (gids.isEmpty) return const {};
    final found = await db.customSelect(
      'SELECT id, global_id, invoice_number, '
      '${supplier ? 'supplier_id' : 'customer_id'} AS party_id '
      'FROM ${supplier ? 'purchase_invoices' : 'sales_invoices'} '
      'WHERE global_id IN (${List.filled(gids.length, '?').join(', ')}) '
      'ORDER BY id${db.isPostgres ? ' FOR UPDATE' : ''}',
      variables: [for (final g in gids) Variable<String>(g)],
    ).get();
    return {
      for (final r in found)
        r.data['global_id'] as String: (
          id: (r.data['id'] as num).toInt(),
          number: '${r.data['invoice_number']}',
          partyId: (r.data['party_id'] as num?)?.toInt(),
        ),
    };
  }

  static Future<int> _anySafe(AppDatabase db) async =>
      (await db.getDefaultSafe() ??
              await (db.select(db.safes)
                    ..orderBy([(s) => OrderingTerm.asc(s.id)])
                    ..limit(1))
                  .getSingle())
          .id;
}

/// يعيد [body] ومعه `allocation` حين طُلب توزيع؛ العميلُ القديم يرى ردَّه كما كان.
Map<String, dynamic> withAllocationReply(
        Map<String, dynamic> body, VoucherAllocationReply? reply) =>
    reply == null ? body : {...body, 'allocation': reply.toJson()};
