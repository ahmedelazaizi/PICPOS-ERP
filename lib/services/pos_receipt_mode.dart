// تخصيص حوار سند القبض حين يُفتح من البيع السريع (`pos_customer_receipt`).
import '../data/database/database.dart';
import '../domain/repositories/treasury_repository.dart';
import '../presentation/treasury_picpos/screens/voucher_allocation_guard.dart';
import 'client_write_interceptor.dart';
import 'pos_customer_receipt_rules.dart';
import 'voucher_allocation_reply.dart';

class ReceiptPosMode {
  const ReceiptPosMode({
    required this.userId,
    required this.drawer,
    this.branchId,
    this.cashCustomerId,
  });

  /// الكاشير: يُختم على السند فيدخل أرقام ورديّته.
  final int userId;

  /// درج الوردية: الخزنة النقدية الوحيدة المعروضة.
  final SafeData drawer;

  /// فرع الوردية: غير النقديّ يُعرض منه ومن المشترك فقط.
  final int? branchId;
  final int? cashCustomerId;

  bool acceptsParty(Party p) =>
      p.isCustomer && p.isDeliveryCompany != true && p.id != cashCustomerId;

  List<SafeData> safesFor(String method, List<SafeData> all) => method == 'cash'
      ? [drawer]
      : all
          .where((s) =>
              s.safeType != 'cash' &&
              (s.branchId == null || s.branchId == branchId))
          .toList();

  SafeData? defaultSafe(String method, List<SafeData> all) {
    final safes = safesFor(method, all);
    return safes.where((s) => s.isDefault).firstOrNull ?? safes.firstOrNull;
  }

  /// حارس طبقة الخدمة قبل أي كتابة (محلياً أو قبل الإرسال إلى المضيف).
  Future<PosReceiptScope> verify(
    AppDatabase db, {
    required int? partyId,
    required int safeId,
    required String category,
    required double amount,
    required double discount,
    int? linkedAccountId,
  }) =>
      PosCustomerReceiptRules.require(
        db,
        userId: userId,
        partyId: partyId,
        safeId: safeId,
        category: category,
        amount: amount,
        discount: discount,
        linkedAccountId: linkedAccountId,
      );

  /// يحفظ السند: من جهاز العميل إلى المضيف وحده، وإلا محلّياً. يعيد معرّف
  /// الصفّ المكتوب محلّياً، أو 0 (على العميل، أو حين قُيّد [globalId] من قبل).
  /// [allocations] يوزّعها المضيف ويعود ردُّه إلى [onAllocation]؛ والكاتبُ محلّياً
  /// يوزّعها بعد الحفظ.
  Future<int> save(
    AppDatabase db,
    ITreasuryRepository treasury, {
    required PosReceiptScope scope,
    required double amount,
    required int partyId,
    required int safeId,
    required String description,
    required String globalId,
    List<VoucherAllocationGuardRow> allocations = const [],
    String? method,
    void Function(VoucherAllocationReply?)? onAllocation,
  }) async {
    final sent = await ClientPosReceiptInterceptor.submit(
      amount: amount,
      partyId: partyId,
      safeId: safeId,
      userId: userId,
      description: description,
      globalId: globalId,
      allocations: allocations,
      method: method,
    );
    if (sent != null) {
      onAllocation?.call(sent.allocation);
      return 0;
    }
    // إعادةُ «حفظ» بعد خطأ تلا الكتابة (طباعة، سجلّ) لا تقيّد سنداً ثانياً.
    final saved = await (db.select(db.safeTransactions)
          ..where((t) => t.globalId.equals(globalId)))
        .get();
    if (saved.isNotEmpty) return 0;
    return treasury.createReceiptVoucher(
      amount: amount,
      category: 'customer_payment',
      safeId: safeId,
      userId: userId,
      partyId: partyId,
      description: description,
      costCenterId: scope.costCenterId,
      operatingBranchId: scope.branchId,
      globalId: globalId,
    );
  }
}
