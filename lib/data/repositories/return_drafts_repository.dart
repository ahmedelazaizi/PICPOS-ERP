// مستودعُ مسوّدات المرتجعات وسجلّهما — J2.
//
// الشاشاتُ لا تستورد `data/database` (حارسُ `presentation_db_import_guard`)،
// فتمرّ من هنا بأنواع `domain/models/return_draft.dart` وحدَها.
//
// ⚠️ **لا ترحيلَ هنا.** «مراجعة واعتماد» ينادي المسارَ القائمَ نفسَه
//    (`SalesReturnNotifier.processReturn` / `PurchaseReturnNotifier
//    .processReturn` ← المستودعات) بلا نسخةٍ ثانية؛ وهذا المستودعُ يحفظ
//    المسوّدةَ قبلَه ويختمها بعده فقط.
import '../../core/i18n/tr.dart';
import '../../domain/models/document_record.dart';
import '../../domain/models/return_draft.dart';
import '../database/daos/sales_return_form_refunds.dart';
import '../database/database.dart';

class ReturnDraftsRepository {
  ReturnDraftsRepository(this._db, {this.onSnapshotChanged});

  final AppDatabase _db;
  final void Function()? onSnapshotChanged;

  Future<int> saveDraft(ReturnDraftInput input) async {
    final previous = input.id == null ? null : await _db.getReturnDraft(input.id!);
    final id = await _db.saveReturnDraft(input);
    if (previous == null || previous.branchId != input.branchId ||
        previous.total != input.total) {
      onSnapshotChanged?.call();
    }
    return id;
  }

  Future<ReturnDraft?> getDraft(int id) => _db.getReturnDraft(id);

  Future<void> deleteDraft(int id) => _db.deleteReturnDraft(id);

  /// الفاتورةُ الأصلُ لمسوّدة مبيعات — قد تقع خارجَ مدى منتقي الاستمارة.
  Future<SalesInvoiceData?> getSalesInvoice(int id) => (_db.select(
    _db.salesInvoices,
  )..where((i) => i.id.equals(id))).getSingleOrNull();

  /// الفاتورةُ الأصلُ لمسوّدة مشتريات.
  Future<PurchaseInvoiceData?> getPurchaseInvoice(int id) => (_db.select(
    _db.purchaseInvoices,
  )..where((i) => i.id.equals(id))).getSingleOrNull();

  /// يختم المسوّدةَ «معتمد» برقم السند الذي وُلِّد في معاملة الترحيل —
  /// آخرُ سندٍ كُتب على الفاتورة الأصل.
  Future<void> markPosted(ReturnDraft draft) async {
    final vouchers = await _db.returnVouchersByInvoice([
      draft.originalInvoiceId,
    ], salesSide: draft.kind == ReturnDraftKind.sales);
    final legs = vouchers[draft.originalInvoiceId];
    await _db.markReturnDraftPosted(
      draft.id,
      postedNumber: (legs == null || legs.isEmpty) ? null : legs.last.voucher,
    );
  }

  /// بعد إلغاء المرتجع القائم (يلغي كلَّ مرتجعات الفاتورة معاً).
  Future<void> markSalesCancelled(int originalInvoiceId) =>
      _db.markSalesReturnDraftsCancelled(originalInvoiceId);

  /// سجلُّ مرتجعات المبيعات: المسوّداتُ والملغاةُ من `return_drafts`،
  /// والمعتمدُ من [AppDatabase.getSalesReturnHistoryEntries] (القراءةُ نفسُها
  /// التي كان يعرضها حوارُ «سجل مرتجعات المبيعات» — صفٌّ لكلّ فاتورةٍ أصل،
  /// وهو ما يعمل عليه الإلغاءُ القائم).
  Future<List<SalesReturnRecordEntry>> salesRecords({
    required DateTime from,
    required DateTime to,
    Set<int>? branchIds,
  }) async {
    final drafts = await _db.listReturnDraftRecords(
      kind: ReturnDraftKind.sales,
      statuses: const {
        ReturnRecordStatus.draft,
        ReturnRecordStatus.posted,
        ReturnRecordStatus.cancelled,
        ReturnRecordStatus.rejected,
      },
      from: from,
      to: to,
      branchIds: branchIds,
    );
    final history = await _db.getSalesReturnHistoryEntries(
      from,
      to,
      allowedBranchIds: branchIds,
    );
    final ids = [for (final e in history) e.originalInvoiceId];
    final vouchers = await _db.returnVouchersByInvoice(ids, salesSide: true);
    // فاتورةٌ لها وثيقةُ مرتجعٍ (كاشير) ومرتجعُ استمارةٍ معاً: القراءةُ أعلاه
    // تُسقط الأصلَ لأنّ وثيقةً تشير إليه فيضيع مرتجعُ الاستمارة — يُعاد هنا
    // سجلّاً مستقلّاً بمبلغ استرداده.
    final formSiblings = await _formReturnsBesideDocuments(
      history,
      vouchers,
      from,
      to,
      branchIds,
    );
    final entries = [...history, ...formSiblings];
    final siblingOf = {for (final e in formSiblings) e.originalInvoiceId};
    final names = await _partyNames({
      for (final e in entries)
        if ((e.originalInvoice ?? e.invoice).customerId != null)
          (e.originalInvoice ?? e.invoice).customerId!,
    });

    final cashPartyId = await _db.systemPartyId(kSystemRoleCashCustomer);
    final postedDraftTax = <int, double>{};
    final formInvoiceIds = <int>{};
    for (final d in drafts) {
      if (d.status == ReturnRecordStatus.posted) {
        formInvoiceIds.add(d.originalInvoiceId);
        postedDraftTax[d.originalInvoiceId] =
            (postedDraftTax[d.originalInvoiceId] ?? 0) + d.tax;
      }
    }

    final out = <SalesReturnRecordEntry>[
      for (final d in drafts)
        if (d.status != ReturnRecordStatus.posted)
          SalesReturnRecordEntry(row: d),
    ];
    for (final e in entries) {
      final original = e.originalInvoice ?? e.invoice;
      // سندُ استرداد الاستمارة ملكُ سجلّها لا ملكُ وثيقة الكاشير بجانبه.
      final besideForm = e.isReturnDocument && siblingOf.contains(e.originalInvoiceId);
      final legs = besideForm ? const <ReturnVoucherLegs>[] : vouchers[e.originalInvoiceId] ?? const [];
      // بلا فاتورة = مستندٌ مستقلّ لا أصلَ له (مرتجع البيع السريع)؛ وبفاتورة
      // أُنشئ من استمارة المرتجع (له مسوّدةٌ معتمدة) أو سريعٌ (بلا مسوّدة).
      final noInvoice = e.isReturnDocument && e.originalInvoice == null;
      final type = noInvoice
          ? ReturnRecordType.noInvoice
          : (formInvoiceIds.contains(e.originalInvoiceId) && !besideForm
                ? ReturnRecordType.withInvoice
                : ReturnRecordType.quick);
      final settlement = legs.isEmpty
          ? null
          : (legs.any((l) => l.cash) && legs.any((l) => l.balance))
          ? 'mixed'
          : (legs.any((l) => l.balance) ? 'balance' : 'cash');
      // الضريبةُ: ما سُجّل على المسوّدات المعتمدة لهذه الفاتورة، وإلا
      // قسطُها من ضريبة الفاتورة الأصل بنسبة المرتجَع.
      final tax = besideForm
          ? e.invoice.tax
          : postedDraftTax[e.originalInvoiceId] ??
          (original.total > 0
              ? original.tax * (e.returnAmount / original.total)
              : 0.0);
      out.add(
        SalesReturnRecordEntry(
          row: ReturnRecordRow(
            // وثيقةُ المرتجع سجلٌّ بمعرّفها؛ وصفُّ الأصل (الشكل أ) بمعرّف الأصل.
            // فمرتجعان على فاتورةٍ واحدة لا يتشاركان مفتاحاً.
            key: e.isReturnDocument
                ? 'p${e.originalInvoiceId}:${e.invoice.id}'
                : 'p${e.originalInvoiceId}',
            status: ReturnRecordStatus.posted,
            number: legs.isEmpty
                ? (e.isReturnDocument || noInvoice || besideForm
                    ? e.invoice.invoiceNumber
                    : '—')
                : (legs.length == 1
                      ? legs.last.voucher
                      : '${legs.last.voucher} (+${legs.length - 1})'),
            date: legs.isNotEmpty && legs.last.at != null
                ? legs.last.at!
                : e.invoice.invoiceDate,
            originalInvoiceId: e.originalInvoiceId,
            originalInvoiceNumber: e.originalInvoiceNumber,
            originalSource: original.source,
            // «عميل نقدي» يُكتب باسمه كما تكتبه شاشةُ الاستعلام عن الفواتير؛
            // ومن لا عميلَ له في بياناته القديمة يبقى «—» (بلا اختراع اسم).
            partyName: original.customerId == null
                ? null
                : (original.customerId == cashPartyId
                      ? tr('عميل نقدي')
                      : names[original.customerId]),
            settlement: settlement,
            tax: tax,
            total: e.returnAmount,
            isFullReturn: e.isFullReturn,
            partyId: original.customerId,
            userId: e.invoice.userId,
            branchId: e.invoice.branchId ?? original.branchId,
            returnType: type,
            documentId: e.isReturnDocument ? e.invoice.id : null,
          ),
          // الإلغاءُ القائم يعمل على آخر وثيقةٍ حيّة لا على استرداد الاستمارة،
          // فلا يُعرَض لصفّ الاستمارة المجاور لوثيقة (يُعاد توجيهُه خطأً).
          originalInvoice: siblingOf.contains(e.originalInvoiceId) && !e.isReturnDocument
              ? null
              : e.originalInvoice,
        ),
      );
    }
    out.sort((a, b) => b.row.date.compareTo(a.row.date));
    return out;
  }

  /// مرتجعاتُ الاستمارة (الشكل أ) على فواتيرَ تشير إليها وثائقُ مرتجعٍ أيضاً —
  /// سجلٌّ لكلّ فاتورةٍ بمبلغ استردادها من الخزينة، داخل النافذة ونطاق الفرع.
  /// الأصلُ يجب أن يبقى مقلوبَ الحالة (لم يُلغَ مرتجعُه).
  Future<List<SalesReturnHistoryEntry>> _formReturnsBesideDocuments(
    List<SalesReturnHistoryEntry> history,
    Map<int, List<ReturnVoucherLegs>> vouchers,
    DateTime from,
    DateTime to,
    Set<int>? branchIds,
  ) async {
    final originals = <int, SalesInvoiceData>{
      for (final e in history)
        if (e.isReturnDocument && e.originalInvoice != null)
          e.originalInvoiceId: e.originalInvoice!,
    };
    final refunds = await _db.formRefundsByOriginal(originals.keys);
    final start = DateTime(from.year, from.month, from.day);
    final end = DateTime(to.year, to.month, to.day + 1);
    return [
      for (final o in originals.values)
        if (refunds.containsKey(o.id) &&
            (o.status == 'returned' || o.status == 'partial_return') &&
            (branchIds == null ||
                o.branchId == null ||
                branchIds.contains(o.branchId)) &&
            !_outside(vouchers[o.id]?.lastOrNull?.at ?? o.invoiceDate, start, end))
          SalesReturnHistoryEntry(
            invoice: o,
            originalInvoiceId: o.id,
            originalInvoice: o,
            originalInvoiceNumber: o.invoiceNumber,
            returnAmount: refunds[o.id]!,
            originalInvoiceTotal: o.total,
            isFullReturn: o.status == 'returned',
            isReturnDocument: false,
          ),
    ];
  }

  static bool _outside(DateTime d, DateTime start, DateTime end) =>
      d.isBefore(start) || !d.isBefore(end);

  /// ما يُكمّل سجلَّ مردودات المشتريات فوق مستنداته المرحَّلة.
  Future<PurchaseReturnRecordExtras> purchaseExtras({
    required DateTime from,
    required DateTime to,
    Set<int>? branchIds,
  }) async {
    final drafts = await _db.listReturnDraftRecords(
      kind: ReturnDraftKind.purchase,
      statuses: const {ReturnRecordStatus.draft, ReturnRecordStatus.rejected},
      from: from,
      to: to,
      branchIds: branchIds,
    );
    final voidedDocs = await _db.listVoidedPurchaseReturnRecords(
      from: from,
      to: to,
      branchIds: branchIds,
    );
    final posted = await _db
        .watchPurchaseReturnRecords(from: from, to: to, branchIds: branchIds)
        .first;
    final ids = {
      for (final r in posted) r.originalInvoiceId,
      for (final r in voidedDocs) r.originalInvoiceId,
    }.toList();
    final vouchers = await _db.returnVouchersByInvoice(ids, salesSide: false);
    return PurchaseReturnRecordExtras(
      drafts: drafts,
      voided: [
        for (final r in voidedDocs)
          purchaseRecordRow(r, ReturnRecordStatus.cancelled),
      ],
      vouchers: vouchers,
    );
  }

  Future<Map<int, String>> _partyNames(Set<int> ids) async {
    if (ids.isEmpty) return const {};
    final rows = await (_db.select(
      _db.parties,
    )..where((p) => p.id.isIn(ids.toList()))).get();
    return {for (final p in rows) p.id: p.name};
  }
}

/// صفُّ مستند مردود مشتريات (مرحَّلٌ أو ملغى) بصيغة السجلّ.
ReturnRecordRow purchaseRecordRow(
  PurchaseReturnRecord r,
  ReturnRecordStatus status, {
  String? number,
  String? settlement,
}) => ReturnRecordRow(
  key: 'p${r.id}',
  status: status,
  number: number ?? '—',
  date: r.returnDate,
  originalInvoiceId: r.originalInvoiceId,
  originalInvoiceNumber: r.originalInvoiceNumber,
  partyName: r.supplierName,
  reason: r.reason,
  settlement: settlement ?? r.refundMethod,
  tax: r.tax,
  total: r.total,
  isFullReturn: r.isFullReturn,
  documentId: r.id,
);

/// صفُّ سجلّ مرتجعات المبيعات مع الفاتورة الأصل التي يعمل عليها الإلغاءُ
/// وإعادةُ الطباعة (لا تُعرَض؛ تُمرَّر للفعل).
class SalesReturnRecordEntry {
  const SalesReturnRecordEntry({required this.row, this.originalInvoice});
  final ReturnRecordRow row;
  final SalesInvoiceData? originalInvoice;
}
