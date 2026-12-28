// ارتباطُ فاتورة الطاولة بحجوزها على قاعدة الرئيسي (والمستقلّ).
//
// الثابت: فاتورةُ `table` موجودةٌ ⇔ دفعاتُها `settled`، في معاملةٍ واحدة. فاتورةُ
// الفرعي تحقّقه في `ApiSalesHandler`، وفاتورةُ شاشة الرئيسي نفسِه هنا.
import 'package:drift/drift.dart';

import '../../data/database/database.dart';
import '../../domain/repositories/sales_repository.dart';
import 'table_payment_commands.dart';
import 'table_wire.dart';

/// ينفّذ [issue] ويثبّت حجوزَ [request] على فاتورته في معاملةٍ واحدة: كلاهما أو
/// لا شيءَ منهما. بيعٌ بلا حجوزٍ يمرّ كما هو.
Future<int> issueSettlingHolds(
    AppDatabase db, SaleRequest request, Future<int> Function() issue) async {
  final gids = request.tablePaymentGids;
  if (gids.isEmpty) return issue();
  final payments = TablePaymentCommands(db);
  final user = await (db.select(db.users)
        ..where((u) => u.id.equals(request.userId)))
      .getSingleOrNull();
  return db.transaction(() async {
    await payments.lockForSale(gids);
    final id = await issue();
    await payments.settleWithinSale(
      actor: TableActor(
        userId: request.userId,
        userName: user?.displayName ?? '',
        origin: TableOrigin.host,
      ),
      paymentGids: gids,
      invoiceId: id,
      invoiceTotal: (await db.getSalesInvoiceById(id))!.total,
    );
    return id;
  });
}

/// هل [gids] كلُّها مثبَّتةٌ على الفاتورة [invoiceId] نفسِها؟
Future<bool> areHoldsSettledOn(
    AppDatabase db, List<String> gids, int invoiceId) async {
  final settled = await (db.select(db.tableOrderPayments)
        ..where((p) =>
            p.globalId.isIn(gids) &
            p.invoiceId.equals(invoiceId) &
            p.status.equals(TablePaymentStatus.settled.wire)))
      .get();
  return settled.length == gids.toSet().length;
}
