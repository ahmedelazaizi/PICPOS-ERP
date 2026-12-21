import '../core/i18n/tr.dart';
import '../data/database/database.dart';
import '../domain/repositories/treasury_repository.dart';
import '../presentation/treasury_picpos/screens/voucher_allocation_guard.dart';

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
  });

  final int voucherRowId;
  final String voucherNumber;
  final DateTime date;
  final double amount;
  final String method;
  final int safeId;
  final int? partyId;
  final int? userId;
  final List<VoucherAllocationGuardRow> allocations;

  VoucherAllocationPreflightRequest get preflight => VoucherAllocationPreflightRequest(
    voucherAmount: amount, partyId: partyId, forSupplier: false,
    allocations: allocations,
  );

  ReceiptAllocationSave withVoucherRowId(int id) => ReceiptAllocationSave(
    voucherRowId: id, voucherNumber: voucherNumber, date: date,
    amount: amount, method: method, safeId: safeId, partyId: partyId,
    userId: userId, allocations: allocations,
  );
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
  await db.recordVoucherAllocations(
    paymentNumber: request.voucherNumber,
    paymentDate: request.date,
    amount: request.amount,
    paymentMethod: request.method,
    safeId: request.safeId,
    paymentType: 'receipt',
    partyId: request.partyId,
    userId: request.userId,
    notes: tr('توزيع سند القبض {voucherNumber}', {'voucherNumber': request.voucherNumber}),
    allocations: request.allocations,
  );
}
