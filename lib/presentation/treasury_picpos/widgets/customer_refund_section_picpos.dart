// قسمُ «استرداد عميل» في حوار سند الصرف (موجة الاسترداد د؛ م11/م12).
//
// ملفٌّ مستقلٌّ عمداً: `payment_voucher_dialog_picpos.dart` على سقف حجمه
// (`file_size_ratchet`)، فكلُّ ما يخصّ الفئة الجديدة هنا. والحوارُ يضيف ثلاثة
// أسطرٍ فقط: بند الفئة، وهذا القسم، وتمرير `reason` عند الحفظ.
//
// ⚠️ **العرضُ للتيسير لا للإنفاذ**: السقفُ يُنفَّذ على الخادم/الـDAO تحت قفل صف
// الطرف (`customer_refund_service.dart`). الرقمُ هنا لقطةٌ وقتَ الاختيار، فقد
// يرفض الخادمُ ما بدا متاحاً (استردادٌ آخر من فرعٍ ثانٍ) ويُعرَض رفضُه كما هو.
// والحسابُ نفسُه دالّةُ `partyBalanceBreakdown` على مستوى الشركة (كلّ الفروع).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/providers/providers.dart';
import '../../../domain/models/party_balance_breakdown.dart';
import '../../../services/client_write_interceptor.dart';
import '../../../services/customer_refund_service.dart'
    show kCustomerRefundCategory;

export '../../../services/customer_refund_service.dart'
    show kCustomerRefundCategory;
export '../../widgets/customer_refund_approval_gate.dart';

/// هل يُعطَّل زرُّ الحفظ؟ السببُ فارغٌ، أو لم يُعرف المتاحُ بعد، أو المبلغُ ≤ 0
/// أو يتجاوز المتاحَ للاسترداد (بالألف: ثلاث خانات).
bool customerRefundBlocked({
  required double? available,
  required String amountText,
  required String reason,
}) {
  final amount = double.tryParse(amountText) ?? 0;
  if (available == null || reason.trim().isEmpty) return true;
  final a = (amount * 1000).round();
  return a <= 0 || a > (available * 1000).round();
}

/// يرسل سندَ الاسترداد إلى المضيف في وضع العميل (`POST /api/vouchers/payment`).
/// يُرجع `null` خارج وضع العميل فيكتب المنادي محلّياً. الرفضُ يُرمى برسالته
/// الحقيقيّة (`CustomerRefundException`) ولا يُصفّ في الصندوق الصادر.
Future<int?> submitCustomerRefundToHost({
  required double amount,
  required String reason,
  required String? description,
  required Party party,
  required int? safeId,
  required int? costCenterId,
  required int? branchId,
  required int? userId,
  required String globalId,
}) async {
  final r = await ClientVoucherInterceptor.submit(
    isReceipt: false,
    transfer: false,
    globalId: globalId,
    amount: amount,
    category: kCustomerRefundCategory,
    description: description,
    partyId: party.id,
    safeId: safeId,
    costCenterId: costCenterId,
    branchId: branchId,
    userId: userId,
    reason: reason,
  );
  return r == null ? null : (r.serverId ?? 0);
}

class CustomerRefundSectionPicpos extends ConsumerStatefulWidget {
  const CustomerRefundSectionPicpos({
    super.key,
    required this.party,
    required this.reasonController,
    required this.amountText,
    required this.onParty,
    required this.onAvailable,
    required this.onChanged,
  });

  final Party? party;
  final TextEditingController reasonController;
  final String amountText;
  final ValueChanged<Party?> onParty;
  final ValueChanged<double?> onAvailable;
  final VoidCallback onChanged;

  @override
  ConsumerState<CustomerRefundSectionPicpos> createState() =>
      _CustomerRefundSectionState();
}

class _CustomerRefundSectionState
    extends ConsumerState<CustomerRefundSectionPicpos> {
  final _search = TextEditingController();
  List<Party> _results = [];
  PartyBalanceBreakdown? _breakdown;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    final p = widget.party;
    if (p != null) {
      _search.text = p.name;
      // بعد البناء: `_load` يُخطر الأبَ (`onAvailable`) فلا يجوز أثناءه.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load(p);
      });
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load(Party p) async {
    setState(() {
      _breakdown = null;
      _loadError = null;
    });
    widget.onAvailable(null);
    try {
      final repo = ref.read(partiesRepositoryProvider);
      final live = await repo.getPartyById(p.id);
      final papers = await repo.getPartyReceivedPapers(p.id);
      final b = partyBalanceBreakdown(
        balance: (live ?? p).balance,
        uncollectedAmounts: [
          for (final c in papers)
            if (isUncollectedChequeStatus(c.status)) c.amount,
        ],
      );
      if (!mounted) return;
      setState(() => _breakdown = b);
      widget.onAvailable(b.availableForRefund);
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadError = '$e');
    }
  }

  void _find(String q) {
    final all = ref.read(allPartiesProvider).value ?? const <Party>[];
    setState(() {
      _results = q.isEmpty
          ? []
          : all
              .where((p) =>
                  p.isCustomer &&
                  !p.isSupplier &&
                  (p.name.contains(q) || (p.phone?.contains(q) ?? false)))
              .take(5)
              .toList();
    });
  }

  String _m(double v) => v.toStringAsFixed(AppConstants.decimalPlaces);

  @override
  Widget build(BuildContext context) {
    final p = widget.party;
    final b = _breakdown;
    final amount = double.tryParse(widget.amountText) ?? 0;
    final over = b != null && (amount * 1000).round() > (b.availableForRefund * 1000).round();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _search,
          decoration: InputDecoration(
            hintText: tr('ابحث عن العميل بالاسم أو الهاتف...'),
            prefixIcon: const Icon(PhosphorIconsBold.magnifyingGlass),
            suffixIcon: p == null
                ? null
                : IconButton(
                    icon: const Icon(PhosphorIconsBold.x),
                    onPressed: () {
                      _search.clear();
                      setState(() {
                        _results = [];
                        _breakdown = null;
                      });
                      widget.onParty(null);
                      widget.onAvailable(null);
                    },
                  ),
          ),
          onChanged: _find,
        ),
        if (_results.isNotEmpty && p == null)
          Container(
            margin: const EdgeInsets.only(top: 4),
            decoration: BoxDecoration(
              border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              children: [
                for (final c in _results)
                  ListTile(
                    dense: true,
                    title: Text(c.name),
                    trailing: Text(c.phone ?? '',
                        style: const TextStyle(fontSize: FontScale.caption)),
                    onTap: () {
                      _search.text = c.name;
                      setState(() => _results = []);
                      widget.onParty(c);
                      _load(c);
                    },
                  ),
              ],
            ),
          ),
        if (p != null) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.warning.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: _loadError != null
                ? Text(_loadError!, style: const TextStyle(color: AppColors.error))
                : b == null
                    ? const LinearProgressIndicator()
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(p.name,
                              style: const TextStyle(fontWeight: FontWeight.w600)),
                          Text(tr('الرصيد الدائن: {p0}', {'p0': _m(b.credit)})),
                          Text(tr('منها غير محصَّل: {p0}', {'p0': _m(b.uncollected)})),
                          Text(
                            tr('المتاح للاسترداد: {p0}',
                                {'p0': _m(b.availableForRefund)}),
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: over ? AppColors.error : AppColors.success,
                            ),
                          ),
                          if (over)
                            Text(
                              tr('المبلغ يتجاوز المتاح للاسترداد ولا يجوز التجاوز حتى بموافقة المدير'),
                              style: const TextStyle(color: AppColors.error),
                            ),
                        ],
                      ),
          ),
        ],
        const SizedBox(height: 12),
        TextField(
          controller: widget.reasonController,
          decoration: InputDecoration(
            labelText: tr('سبب الاسترداد *'),
            helperText: tr('مطلوب'),
          ),
          maxLines: 2,
          onChanged: (_) => widget.onChanged(),
        ),
        const SizedBox(height: 16),
      ],
    );
  }
}
