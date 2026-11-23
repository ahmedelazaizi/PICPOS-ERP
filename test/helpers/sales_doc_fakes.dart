// مستودعاتٌ وهميّةٌ مشتركةٌ لاختبارات B2–B4 (طلب البيع وعرض السعر).
import 'dart:async';

import 'package:picpos_erp/domain/models/quotation_draft.dart';
import 'package:picpos_erp/domain/models/sales_order_draft.dart';
import 'package:picpos_erp/presentation/quotations_picpos/quotation_form_repository.dart';
import 'package:picpos_erp/presentation/sales_orders_picpos/sales_order_form_repository.dart';

class FakeOrderRepo implements SalesOrderFormRepository {
  final saves = <SalesOrderDraft>[];
  final approvals = <SalesOrderDraft>[];
  final conversions = <int>[];
  final cancels = <({int id, String reason})>[];

  /// يُمسك التحويلَ حتى يُكمَل — لاختبار النقر المزدوج.
  Completer<void>? convertGate;

  /// يُلقى عند الاعتماد إن وُجد.
  Object? approveError;

  @override
  Future<SalesOrderDraft> saveDraft(SalesOrderDraft d) async {
    saves.add(d);
    return d.copyWith(id: d.id ?? 41, orderNumber: 'SO-00041');
  }

  @override
  Future<SalesOrderDraft> approve(SalesOrderDraft d) async {
    approvals.add(d);
    final e = approveError;
    if (e != null) throw e;
    return d.copyWith(id: d.id ?? 41, orderNumber: 'SO-00041', status: 'confirmed');
  }

  @override
  Future<int> convertToInvoice(int orderId) async {
    conversions.add(orderId);
    await convertGate?.future;
    return 900;
  }

  @override
  Future<SalesOrderDraft> cancel(SalesOrderDraft d, String reason) async {
    cancels.add((id: d.id ?? -1, reason: reason));
    return d.copyWith(status: 'cancelled');
  }

  @override
  Future<String?> invoiceNumberOf(int invoiceId) async => 'INV-0000$invoiceId';
}

class FakeQuoteRepo implements QuotationFormRepository {
  final saves = <QuotationDraft>[];
  final approvals = <QuotationDraft>[];
  final toOrder = <int>[];
  final toInvoice = <int>[];
  final copies = <QuotationDraft>[];
  final cancels = <({int id, String reason})>[];
  Completer<void>? convertGate;

  QuotationDraft stamp(QuotationDraft d) => d.copyWith(
      id: d.id ?? 21, quotationNumber: d.quotationNumber ?? 'QUOT-0001586');

  @override
  Future<QuotationDraft> saveDraft(QuotationDraft d) async {
    saves.add(d);
    return stamp(d);
  }

  @override
  Future<QuotationDraft> saveAndApprove(QuotationDraft d) async {
    approvals.add(d);
    return stamp(d).copyWith(status: QuotationStatus.approved);
  }

  @override
  Future<int> convertToSalesOrder(int id) async {
    toOrder.add(id);
    await convertGate?.future;
    return 77;
  }

  @override
  Future<int> convertToInvoice(int id) async {
    toInvoice.add(id);
    return 900;
  }

  @override
  Future<QuotationDraft> copyQuotation(QuotationDraft s) async {
    copies.add(s);
    return s
        .copyForNew(
            today: DateTime(2026, 11, 16), currentPricesIncludeTax: false)
        .copyWith(id: 22, quotationNumber: 'QUOT-0001587');
  }

  @override
  Future<QuotationDraft> cancel(QuotationDraft d, String reason) async {
    cancels.add((id: d.id ?? -1, reason: reason));
    return d.copyWith(status: QuotationStatus.cancelled);
  }

  @override
  Future<String?> salesOrderNumberOf(int orderId) async => 'SO-0000$orderId';

  @override
  Future<String?> invoiceNumberOf(int invoiceId) async => 'INV-0000$invoiceId';
}
