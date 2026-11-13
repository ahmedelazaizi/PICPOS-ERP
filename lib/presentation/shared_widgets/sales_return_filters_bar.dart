// شريطُ مرشِّحات سجلّ مرتجعات المبيعات: العميل · رقم الفاتورة الأصل ·
// المستخدم · الفرع · الحالة (فعّال/ملغى) · نوع المرتجع.
// (المدى الزمنيُّ في شريط `ReturnRecordsFilterBar` فوقه.) عرضٌ خالصٌ بلا قاعدة.
import 'package:flutter/material.dart';

import '../../core/i18n/tr.dart';
import '../../domain/models/return_draft.dart';
import '../../domain/models/sales_return_filter.dart';
import '../picpos_shell/picpos_filter_strip.dart';
import 'sales_return_details_dialog.dart' show returnTypeLabel;

class SalesReturnFiltersBar extends StatefulWidget {
  const SalesReturnFiltersBar({
    super.key,
    required this.filter,
    required this.onChanged,
    this.customers = const {},
    this.users = const {},
    this.branches = const {},
  });

  final SalesReturnFilter filter;
  final ValueChanged<SalesReturnFilter> onChanged;
  final Map<int, String> customers;
  final Map<int, String> users;
  final Map<int, String> branches;

  @override
  State<SalesReturnFiltersBar> createState() => _SalesReturnFiltersBarState();
}

class _SalesReturnFiltersBarState extends State<SalesReturnFiltersBar> {
  late final TextEditingController _invoice = TextEditingController(
    text: widget.filter.invoiceQuery,
  );

  SalesReturnFilter get filter => widget.filter;
  ValueChanged<SalesReturnFilter> get onChanged => widget.onChanged;

  @override
  void didUpdateWidget(SalesReturnFiltersBar old) {
    super.didUpdateWidget(old);
    if (_invoice.text != widget.filter.invoiceQuery) {
      _invoice.text = widget.filter.invoiceQuery;
    }
  }

  @override
  void dispose() {
    _invoice.dispose();
    super.dispose();
  }

  Widget _drop<T>({
    required Key key,
    required String label,
    required T? value,
    required Map<T, String> options,
    required ValueChanged<T?> onPick,
    double width = 170,
  }) {
    return SizedBox(
      width: width,
      child: DropdownButtonFormField<T?>(
        key: key,
        initialValue: options.containsKey(value) ? value : null,
        isExpanded: true,
        isDense: true,
        decoration: InputDecoration(isDense: true, labelText: label),
        items: [
          DropdownMenuItem<T?>(value: null, child: Text(tr('الكلّ'))),
          for (final e in options.entries)
            DropdownMenuItem<T?>(
              value: e.key,
              child: Text(e.value, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: onPick,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PicPosFilterStrip(
      children: [
        _drop<int>(
          key: const Key('ret_filter_customer'),
          label: tr('العميل'),
          value: filter.customerId,
          options: widget.customers,
          onPick: (v) => onChanged(
            v == null
                ? filter.copyWith(clearCustomer: true)
                : filter.copyWith(customerId: v),
          ),
        ),
        SizedBox(
          width: 170,
          child: TextField(
            key: const Key('ret_filter_invoice'),
            controller: _invoice,
            onChanged: (v) => onChanged(filter.copyWith(invoiceQuery: v)),
            decoration: InputDecoration(
              isDense: true,
              labelText: tr('رقم الفاتورة الأصل'),
            ),
          ),
        ),
        _drop<int>(
          key: const Key('ret_filter_user'),
          label: tr('المستخدم'),
          value: filter.userId,
          options: widget.users,
          onPick: (v) => onChanged(
            v == null
                ? filter.copyWith(clearUser: true)
                : filter.copyWith(userId: v),
          ),
        ),
        _drop<int>(
          key: const Key('ret_filter_branch'),
          label: tr('الفرع'),
          value: filter.branchId,
          options: widget.branches,
          onPick: (v) => onChanged(
            v == null
                ? filter.copyWith(clearBranch: true)
                : filter.copyWith(branchId: v),
          ),
        ),
        SizedBox(
          width: 150,
          child: DropdownButtonFormField<ReturnActiveFilter>(
            key: const Key('ret_filter_status'),
            initialValue: filter.status,
            isExpanded: true,
            isDense: true,
            decoration: InputDecoration(
              isDense: true,
              labelText: tr('الحالة'),
            ),
            items: [
              DropdownMenuItem(
                value: ReturnActiveFilter.all,
                child: Text(tr('الكلّ')),
              ),
              DropdownMenuItem(
                value: ReturnActiveFilter.active,
                child: Text(tr('فعّال')),
              ),
              DropdownMenuItem(
                value: ReturnActiveFilter.cancelled,
                child: Text(tr('ملغى')),
              ),
            ],
            onChanged: (v) {
              if (v != null) onChanged(filter.copyWith(status: v));
            },
          ),
        ),
        _drop<ReturnRecordType>(
          key: const Key('ret_filter_type'),
          label: tr('نوع المرتجع'),
          value: filter.type,
          options: {for (final t in ReturnRecordType.values) t: returnTypeLabel(t)},
          width: 160,
          onPick: (v) => onChanged(
            v == null
                ? filter.copyWith(clearType: true)
                : filter.copyWith(type: v),
          ),
        ),
        if (!filter.isEmpty)
          TextButton(
            key: const Key('ret_filter_clear'),
            onPressed: () => onChanged(const SalesReturnFilter()),
            child: Text(tr('مسح المرشِّحات')),
          ),
      ],
    );
  }
}
