import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/i18n/tr.dart';
import '../../core/permissions/permission_codes.dart';
import '../../data/providers/providers.dart';
import '../../data/providers/quick_sale_policy_providers.dart';
import '../../data/repositories/exchange_repository_impl.dart';
import '../../domain/entities/product_entity.dart';
import '../../domain/models/exchange_settlement.dart';
import '../../domain/models/no_invoice_return_policy.dart';
import '../../domain/models/returnable_line.dart';
import '../pos/providers/cart_controller.dart';
import '../pos/providers/pos_controller.dart';
import '../shared_widgets/open_shift_prompt.dart';
import '../widgets/permission_guard.dart';
import 'exchange_draft.dart';
import 'exchange_screen.dart';

/// نقطةُ الدخول الوحيدة لشاشة الاستبدال — تُنادى من زرّ «استبدال» في نقطة
/// البيع ومن قائمة المبيعات. يُرجع `true` حين اكتمل استبدالٌ.
///
/// الصلاحياتُ: `pos_exchange` ثم `sales_return_create` (الاستبدالُ يرتجع
/// ويبيع) بنفس بابِ استئذان المسؤول الذي تسلكه بقيةُ الشاشات. وصلاحيةُ البيع
/// يحرسها مسارُ البيع نفسُه داخل `processExchange`.
Future<bool> openExchangeScreen(BuildContext context, WidgetRef ref) async {
  Future<bool> allowed(String code, String action) async {
    final auth = ref.read(authProvider);
    final has = auth.user != null &&
        await ref.read(databaseProvider).userHasPermission(auth.user!.id, code);
    if (has) return true;
    if (!context.mounted) return false;
    return requestManagerApproval(context, actionName: action, permission: code);
  }

  if (!await allowed(PermissionCodes.posExchange, tr('استبدال المنتجات'))) {
    return false;
  }
  if (!context.mounted) return false;
  if (!await allowed(PermissionCodes.salesReturnCreate, tr('إنشاء استبدال'))) {
    return false;
  }
  if (!context.mounted) return false;

  final db = ref.read(databaseProvider);
  final returnsRepo = ref.read(returnsRepositoryProvider);
  final productRepo = ref.read(productRepositoryProvider);
  final cart = ref.read(cartControllerProvider);
  final policy = await ref.read(quickSalePolicyProvider.future);
  final pricesIncludeTax =
      await db.getSettingValue('prices_include_tax') == 'true';
  final products = await productRepo.getProducts(limit: 100000);
  final parties = await db.select(db.parties).get();
  final customers = [
    for (final p in parties)
      if (p.isCustomer) (id: p.id, name: p.name),
  ];
  final customerName = {for (final c in customers) c.id: c.name};
  if (!context.mounted) return false;

  final draft = ExchangeDraft(
    taxEnabled: cart.taxEnabled,
    taxPercent: cart.taxRate * 100,
    pricesIncludeTax: pricesIncludeTax,
    noInvoiceCap: noInvoiceReturnCap(policy),
  );

  Future<List<ExchangeInvoiceHit>> search(String q) async {
    final all = await returnsRepo.getInvoicesForReturn(
        fromDate: DateTime(2000), toDate: DateTime.now());
    final needle = q.toLowerCase();
    final hits = all.where((inv) {
      if (inv.deliveryStatus != null && inv.deliveryStatus!.isNotEmpty) {
        return false;
      }
      if (needle.isEmpty) return true;
      return inv.invoiceNumber.toLowerCase().contains(needle) ||
          (inv.globalId ?? '').toLowerCase() == needle ||
          (customerName[inv.customerId] ?? '').toLowerCase().contains(needle) ||
          inv.invoiceDate.toIso8601String().startsWith(q);
    }).take(50);
    return [
      for (final inv in hits)
        ExchangeInvoiceHit(
          id: inv.id,
          number: inv.invoiceNumber,
          total: inv.total,
          deliveryFee: inv.deliveryFee,
          date: inv.invoiceDate,
          customerName: customerName[inv.customerId],
          loadLines: () => _loadLines(ref, inv.id),
        ),
    ];
  }

  var completed = false;
  await Navigator.of(context).push<bool>(MaterialPageRoute(
    fullscreenDialog: true,
    builder: (ctx) => ExchangeScreen(
      draft: draft,
      deps: ExchangeScreenDeps(
        products: products,
        customers: customers,
        searchInvoices: search,
      ),
      onConfirm: (printReceipt) async {
        final err = await _execute(ctx, ref, draft, printReceipt);
        if (err == null) completed = true;
        return err;
      },
    ),
  ));
  return completed;
}

Future<List<ReturnableLine>> _loadLines(WidgetRef ref, int invoiceId) async {
  final returnsRepo = ref.read(returnsRepositoryProvider);
  final items = await returnsRepo.getSalesInvoiceItems(invoiceId);
  final products = await ref
      .read(productRepositoryProvider)
      .getProductsByIds(items.map((i) => i.productId).toSet().toList());
  final names = {for (final p in products) p.id: p.name};
  // نفسُ توزيع المرتجَع السابق (بوحدة الأساس) على الأسطر بترتيب الفاتورة.
  final remaining = Map<int, double>.from(
      await returnsRepo.getReturnedQuantitiesForInvoice(invoiceId));
  final returned = <int, double>{};
  for (final i in items) {
    final f = i.quantityInBase > 0 ? i.quantityInBase : 1.0;
    final take =
        (remaining[i.productId] ?? 0).clamp(0.0, i.quantity * f).toDouble();
    returned[i.id] = take / f;
    remaining[i.productId] = (remaining[i.productId] ?? 0) - take;
  }  return [
    for (final i in items)
      ReturnableLine(
        invoiceItemId: i.id,
        productId: i.productId,
        productName: names[i.productId] ?? tr('صنف #{p0}', {'p0': i.productId}),
        soldQty: i.quantity,
        alreadyReturnedQty: returned[i.id] ?? 0,
        unitPrice: i.unitPrice,
        lineTotal: i.total,
      ),
  ];
}

/// يُنفّذ العمليةَ الذرّيةَ. يُرجع نصَّ الخطأ أو `null` عند النجاح.
Future<String?> _execute(
  BuildContext context,
  WidgetRef ref,
  ExchangeDraft draft,
  bool printReceipt,
) async {
  var approved = draft.managerApproved;
  if (draft.needsManagerApproval && !approved) {
    final ok = await requestManagerApproval(
      context,
      actionName: tr('استبدال بلا فاتورة {p0} — فوق حدّ {p1}', {
        'p0': draft.summary.returnedValue.toStringAsFixed(3),
        'p1': draft.noInvoiceCap.toStringAsFixed(0),
      }),
    );
    if (!ok) return tr('لم يُصادَق على المبلغ — لم يُنفَّذ الاستبدال');
    approved = true;
    draft.managerApproved = true;
  }
  if (!context.mounted) return null;

  final auth = ref.read(authProvider);
  final userId = auth.user?.id ?? 0;
  final userName = auth.user?.displayName ?? tr('مستخدم');
  final warehouseId = await ref.read(activeWarehouseIdProvider.future);
  final branch = await ref.read(branchRepositoryProvider).getActiveBranch();
  if (!context.mounted) return null;

  final s = draft.summary;
  final userNote = draft.notes.trim();
  final summaryNote = tr('استبدال — مُرجَع {p0} / بديل {p1} / {p2}', {
    'p0': s.returnedValue.toStringAsFixed(2),
    'p1': s.replacementValue.toStringAsFixed(2),
    'p2': s.verdict,
  });
  final notes = userNote.isEmpty ? summaryNote : '$summaryNote — $userNote';

  ExchangeResult? result;
  String? failure;
  try {
    final outcome = await runWithOpenShiftPrompt(
      context: context,
      ref: ref,
      subtitleBuilder: (amount) =>
          tr('حركة نقدية {p0} تمرّ على الدرج.', {'p0': amount.toStringAsFixed(3)}),
      attempt: () async {
        final repo = ref.read(exchangeRepositoryProvider);
        if (draft.noInvoice) {
          result = await repo.processExchange(
            noInvoiceReturnItems: draft.noInvoiceReturnItems,
            replacementItems: draft.replacementItems,
            warehouseId: warehouseId,
            userId: userId,
            userName: userName,
            customerId: draft.customerId,
            taxPercent: draft.taxPercent,
            taxEnabled: draft.taxEnabled,
            differencePayment: draft.payment,
            managerApproved: approved,
            branchId: branch?.id,
            notes: notes,
          );
        } else {
          final invoice = await ref
              .read(databaseProvider)
              .getSalesInvoiceById(draft.invoiceId!);
          final productCache = <int, ProductEntity>{
            for (final p in await ref
                .read(productRepositoryProvider)
                .getProductsByIds(
                    draft.invoiceLines.map((l) => l.productId).toList()))
              p.id: p,
          };
          result = await repo.processExchange(
            originalInvoice: invoice!,
            returnQuantities: draft.effectiveReturnQty,
            returnProductCache: productCache,
            damagedItemIds: draft.effectiveDamaged,
            replacementItems: draft.replacementItems,
            warehouseId: warehouseId,
            userId: userId,
            userName: userName,
            customerId: draft.customerId,
            taxPercent: draft.taxPercent,
            taxEnabled: draft.taxEnabled,
            differencePayment: draft.payment,
            branchId: branch?.id,
            notes: notes,
          );
        }
      },
    );
    if (outcome == ShiftPromptOutcome.cancelledByUser) {
      return tr('أُلغيت العملية — لم تُفتَح وردية');
    }
    if (outcome == ShiftPromptOutcome.shiftOpenFailed) {
      return tr('تعذّر فتح الوردية، فلم يُحفَظ الاستبدال');
    }
  } on ExchangeApprovalRequiredException catch (e) {
    failure = e.message;
  } catch (e) {
    failure = e.toString().replaceFirst('Exception: ', '');
  }
  if (failure != null) return failure;
  final r = result;
  if (r == null) return tr('تعذّر تنفيذ الاستبدال');

  // إيصالُ الاستبدال: فاتورةُ البيع البديلة بقالب إيصال البيع المعتاد، وملاحظتُها
  // تحمل المُرجَع والفرق. فشلُ الطباعة تحذيرٌ لا تراجع (المستندان مُرحَّلان).
  if (printReceipt) {
    try {
      await ref.read(posControllerProvider.notifier).printInvoice(r.saleInvoiceId);
    } catch (e) {
      debugPrint('[Exchange] receipt print failed: $e');
    }
  }
  if (context.mounted) {
    final text = switch (r.direction) {
      ExchangeCashDirection.collect =>
        tr('حُصِّل {p0}', {'p0': r.difference.toStringAsFixed(3)}),
      ExchangeCashDirection.refund =>
        tr('رُدّ {p0}', {'p0': r.difference.toStringAsFixed(3)}),
      ExchangeCashDirection.none => tr('بلا فرق'),
    };
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
        content: Text(tr('تم الاستبدال — فاتورة {p0} — {p1}',
            {'p0': r.saleInvoiceNumber, 'p1': text}))));
  }
  return null;
}
