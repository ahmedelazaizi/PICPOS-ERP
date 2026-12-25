import '../core/i18n/tr.dart';
import '../core/utils/financial_utils.dart';
import '../data/database/database.dart';
import '../domain/repositories/treasury_repository.dart';
import '../presentation/treasury_picpos/screens/voucher_allocation_guard.dart';

/// شيكٌ من شيكات السند: معرّفُ ورقته ومبلغُه.
typedef AllocationCheque = ({String paperGid, double amount});

/// معرّفُ دفعة التوزيع التي حملها سندٌ أرسله جهازُ عميل: مشتقٌّ من معرّف السند،
/// فإعادةُ إرساله تجدها ولا تكتب ثانيةً.
String voucherAllocationGid(String voucherGid) => 'vch-alloc-$voucherGid';

/// يقسم توزيعَ السند على شيكاته بترتيبها: كلُّ شيكٍ يأخذ من الفواتير بقدر مبلغه.
class ChequeAllocationSplit {
  ChequeAllocationSplit(this._rows)
      : _due = [for (final a in _rows) FinancialUtils.toMinorUnits(a.amount)];

  final List<VoucherAllocationGuardRow> _rows;
  final List<int> _due;

  List<VoucherAllocationGuardRow> take(double chequeAmount) {
    var left = FinancialUtils.toMinorUnits(chequeAmount);
    final taken = <VoucherAllocationGuardRow>[];
    for (var i = 0; i < _due.length && left > 0; i++) {
      final part = _due[i] < left ? _due[i] : left;
      if (part <= 0) continue;
      taken.add((invoiceType: _rows[i].invoiceType,
          invoiceId: _rows[i].invoiceId,
          amount: FinancialUtils.fromMinorUnits(part)));
      _due[i] -= part;
      left -= part;
    }
    return taken;
  }
}

/// توزيعُ سندٍ حُفظ — قبضاً من عميل، أو صرفاً لمورد حين [supplier].
class ReceiptAllocationSave {
  const ReceiptAllocationSave({
    required this.voucherRowId,
    required this.voucherNumber,
    required this.date,
    required this.amount,
    required this.method,
    required this.safeId,
    required this.partyId,
    required this.userId,
    required this.allocations,
    this.supplier = false,
    this.cheques = const [],
    this.allocationGid,
  });

  /// الصفُّ الذي كُتب على هذا الجهاز: السندُ، أو ورقةُ الشيك الصادر (سندُه بلا
  /// صفّ). صفرٌ يعني أنّ المضيف هو من كتب، فلا يُوزَّع شيء هنا.
  final int voucherRowId;
  final String voucherNumber;
  final DateTime date;
  final double amount;
  final String method;
  final int safeId;
  final int? partyId;
  final int? userId;
  final List<VoucherAllocationGuardRow> allocations;
  final bool supplier;

  /// شيكاتُ السند؛ لكلٍّ دفعةُ توزيعٍ باسمه كي يعيد ارتدادُه ما سدّده هو وحدَه.
  final List<AllocationCheque> cheques;

  /// معرّفُ الدفعة حين يُشتقّ من السند ([voucherAllocationGid]).
  final String? allocationGid;

  VoucherAllocationPreflightRequest get preflight => VoucherAllocationPreflightRequest(
    voucherAmount: amount, partyId: partyId, forSupplier: supplier,
    allocations: allocations,
  );

  ReceiptAllocationSave withVoucherRowId(int id,
      {String? voucherNumber, List<AllocationCheque>? cheques}) => ReceiptAllocationSave(
    voucherRowId: id, voucherNumber: voucherNumber ?? this.voucherNumber,
    date: date, amount: amount, method: method, safeId: safeId,
    partyId: partyId, userId: userId, allocations: allocations,
    supplier: supplier, cheques: cheques ?? this.cheques,
    allocationGid: allocationGid,
  );

  /// الدفعاتُ التي تُكتَب: واحدةٌ للسند، أو واحدةٌ لكلّ شيكٍ بترتيب الشيكات.
  List<({String? gid, double amount, List<VoucherAllocationGuardRow> rows})>
      get payments {
    if (cheques.isEmpty) {
      return [(gid: allocationGid, amount: amount, rows: allocations)];
    }
    final split = ChequeAllocationSplit(allocations);
    final parts = <({String? gid, double amount, List<VoucherAllocationGuardRow> rows})>[];
    for (final cheque in cheques) {
      final rows = split.take(cheque.amount);
      if (rows.isEmpty) continue;
      parts.add((gid: chequeAllocationGid(cheque.paperGid),
          amount: cheque.amount, rows: rows));
    }
    return parts;
  }
}

Future<void> preflightReceiptAllocations(
    ITreasuryRepository repository, VoucherAllocationPreflightRequest request) async {
  await preflightVoucherAllocations(
    request,
    (partyId, supplier) async => [
      for (final invoice in await repository.getOpenInvoicesForParty(
          partyId: partyId, forSupplier: supplier))
        VoucherInvoiceSnapshot(
          invoiceType: invoice.invoiceType,
          id: invoice.id,
          number: invoice.number,
          total: invoice.total,
          paid: invoice.paid,
        ),
    ],
  );
}

Future<void> recordReceiptAllocations(
    AppDatabase db, ReceiptAllocationSave request) async {
  if (request.voucherRowId <= 0 || request.allocations.isEmpty) return;
  final parts = request.payments;
  await db.transaction(() async {
    for (var i = 0; i < parts.length; i++) {
      await db.recordVoucherAllocations(
        paymentNumber: i == 0 ? request.voucherNumber : '${request.voucherNumber}-${i + 1}',
        paymentDate: request.date,
        amount: parts[i].amount,
        paymentMethod: request.method,
        safeId: request.safeId,
        paymentType: request.supplier ? 'payment' : 'receipt',
        partyId: request.partyId,
        userId: request.userId,
        notes: request.supplier
            ? tr('توزيع سند الصرف')
            : tr('توزيع سند القبض {voucherNumber}', {'voucherNumber': request.voucherNumber}),
        globalId: parts[i].gid,
        allocations: parts[i].rows,
      );
    }
  });
}
