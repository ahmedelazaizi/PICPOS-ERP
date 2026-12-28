// أجزاءُ نافذة «سند مالي للعميل» المرسومة (`customer_voucher.jpg`) — بلا منطق.
import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/design_system/type_scale.dart';
import '../../../../core/i18n/tr.dart';
import '../../../../core/theme/readable_colors.dart';
import '../../../../data/providers/providers.dart' show Party;
import '../qs/qs_tokens.dart';

String qsMoney(double v) =>
    '${v.toStringAsFixed(AppConstants.decimalPlaces)} ${AppConstants.currencySymbolEn}';

/// `parties.balance`: موجبٌ = مدينٌ لنا، سالبٌ = دائن.
String qsBalance(double v) {
  final money = qsMoney(v.abs());
  if (v.abs() < 0.0005) return money;
  return v > 0
      ? tr('{p0} مدين', {'p0': money})
      : tr('{p0} دائن', {'p0': money});
}

/// رأسٌ كحليّ، وجسمٌ يُمرَّر، وتذييلٌ ثابتٌ بأزرار الاعتماد.
class QsVoucherFrame extends StatelessWidget {
  const QsVoucherFrame({
    super.key,
    required this.children,
    required this.busy,
    required this.onCancel,
    required this.onConfirm,
    required this.onConfirmAndPrint,
  });

  final List<Widget> children;
  final bool busy;
  final VoidCallback? onCancel;
  final VoidCallback? onConfirm;
  final VoidCallback? onConfirmAndPrint;

  static const _button = Size(0, 44);

  @override
  Widget build(BuildContext context) {
    final t = QsTokens.of(context);
    return Dialog(
      backgroundColor: t.card,
      insetPadding: const EdgeInsets.all(16),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ColoredBox(
              color: t.navy,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        tr('سند مالي للعميل'),
                        style: const TextStyle(
                          fontSize: FontScale.metric,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: onCancel,
                      tooltip: tr('إغلاق'),
                      icon: const Icon(PhosphorIconsBold.x,
                          size: IconScale.action, color: Colors.white),
                    ),
                  ],
                ),
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      tr('عملية مالية مستقلة عن سلة المبيعات.'),
                      style: TextStyle(
                          fontSize: FontScale.bodySmall,
                          color: readableLabel(context)),
                    ),
                    const SizedBox(height: 12),
                    ...children,
                  ],
                ),
              ),
            ),
            Divider(height: 1, color: t.hairline),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 10,
                runSpacing: 10,
                children: [
                  OutlinedButton(
                    key: const Key('qs_voucher_cancel'),
                    onPressed: onCancel,
                    style: OutlinedButton.styleFrom(minimumSize: _button),
                    child: Text(tr('إلغاء')),
                  ),
                  OutlinedButton.icon(
                    key: const Key('qs_voucher_confirm_print'),
                    onPressed: onConfirmAndPrint,
                    style: OutlinedButton.styleFrom(minimumSize: _button),
                    icon: const Icon(PhosphorIconsBold.printer,
                        size: IconScale.small),
                    label: Text(tr('اعتماد وطباعة')),
                  ),
                  FilledButton(
                    key: const Key('qs_voucher_confirm'),
                    onPressed: onConfirm,
                    style: FilledButton.styleFrom(
                      minimumSize: _button,
                      backgroundColor: t.blue,
                      foregroundColor: Colors.white,
                    ),
                    child: busy
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(tr('اعتماد السند')),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class QsVoucherTabs extends StatelessWidget {
  const QsVoucherTabs({
    super.key,
    required this.paying,
    required this.canPay,
    required this.canReceive,
    required this.onChanged,
  });

  final bool paying;
  final bool canPay;
  final bool canReceive;
  final ValueChanged<bool> onChanged;

  Widget _tab(BuildContext context, String key, String label, IconData icon,
      {required bool pays}) {
    final t = QsTokens.of(context);
    final selected = pays == paying;
    final ink = selected ? Colors.white : t.ink;
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: selected ? t.navy : t.card,
          shape: RoundedRectangleBorder(
            side: BorderSide(color: selected ? t.navy : t.hairline),
            borderRadius: BorderRadius.circular(10),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: Key(key),
            onTap: () => onChanged(pays),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 13),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: IconScale.small, color: ink),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      label,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: FontScale.body,
                          fontWeight: FontWeight.w700,
                          color: ink),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Row(
        children: [
          if (canPay)
            _tab(context, 'qs_voucher_tab_pay', tr('سند صرف للعميل'),
                PhosphorIconsBold.arrowUpRight, pays: true),
          if (canPay && canReceive) const SizedBox(width: 14),
          if (canReceive)
            _tab(context, 'qs_voucher_tab_receive', tr('سند قبض من العميل'),
                PhosphorIconsBold.arrowDownLeft, pays: false),
        ],
      );
}

class QsVoucherLabel extends StatelessWidget {
  const QsVoucherLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(
          text,
          style: TextStyle(
            fontSize: FontScale.bodySmall,
            fontWeight: FontWeight.w700,
            color: QsTokens.of(context).ink,
          ),
        ),
      );
}

/// العميلُ المختار: «شركة النور — C-1002».
class QsVoucherCustomer extends StatelessWidget {
  const QsVoucherCustomer(
      {super.key, required this.party, required this.onClear});
  final Party party;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) => InputDecorator(
        key: const Key('qs_voucher_customer'),
        decoration: InputDecoration(
          border: const OutlineInputBorder(),
          suffixIcon: IconButton(
            tooltip: tr('تغيير العميل'),
            icon: const Icon(PhosphorIconsBold.x, size: IconScale.small),
            onPressed: onClear,
          ),
        ),
        child: Text(
          [
            party.name,
            if (party.code?.isNotEmpty ?? false) party.code!,
          ].join(' — '),
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
              fontWeight: FontWeight.w700, color: QsTokens.of(context).ink),
        ),
      );
}

class QsVoucherCustomerSearch extends StatelessWidget {
  const QsVoucherCustomerSearch({
    super.key,
    required this.controller,
    required this.results,
    required this.onChanged,
    required this.onPicked,
  });

  final TextEditingController controller;
  final List<Party> results;
  final VoidCallback onChanged;
  final ValueChanged<Party> onPicked;

  @override
  Widget build(BuildContext context) {
    final t = QsTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('qs_voucher_search'),
          controller: controller,
          decoration: InputDecoration(
            hintText: tr('ابحث بالاسم أو الهاتف أو رقم الحساب...'),
            prefixIcon: const Icon(PhosphorIconsBold.magnifyingGlass),
            border: const OutlineInputBorder(),
          ),
          onChanged: (_) => onChanged(),
        ),
        if (results.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 4),
            decoration: BoxDecoration(
              border: Border.all(color: t.hairline),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                children: [
                  for (final p in results)
                    ListTile(
                      key: ValueKey('qs_voucher_result_${p.id}'),
                      dense: true,
                      title: Text(p.name),
                      subtitle: Text([
                        if (p.code?.isNotEmpty ?? false) p.code!,
                        if (p.phone?.isNotEmpty ?? false) p.phone!,
                      ].join(' · ')),
                      trailing: Text(qsBalance(p.balance)),
                      onTap: () => onPicked(p),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// شريطُ «الرصيد الحالي»؛ [balance] `null` أثناء القراءة.
class QsVoucherBalance extends StatelessWidget {
  const QsVoucherBalance({super.key, required this.balance});
  final double? balance;

  @override
  Widget build(BuildContext context) {
    final t = QsTokens.of(context);
    return _NoteBox(
      tint: t.blue,
      child: Row(
        children: [
          Expanded(
            child: Text(tr('الرصيد الحالي'), style: TextStyle(color: t.ink)),
          ),
          Text(
            balance == null ? '…' : qsBalance(balance!),
            key: const Key('qs_voucher_balance'),
            style: TextStyle(fontWeight: FontWeight.w700, color: t.ink),
          ),
        ],
      ),
    );
  }
}

enum _NoteKind { info, warning, error }

class QsVoucherNote extends StatelessWidget {
  const QsVoucherNote.info(this.text, {super.key}) : _kind = _NoteKind.info;
  const QsVoucherNote.warning(this.text, {super.key})
      : _kind = _NoteKind.warning;
  const QsVoucherNote.error(this.text, {super.key}) : _kind = _NoteKind.error;

  final String text;
  final _NoteKind _kind;

  @override
  Widget build(BuildContext context) {
    final t = QsTokens.of(context);
    final tint = switch (_kind) {
      _NoteKind.info => t.blue,
      _NoteKind.warning => t.amber,
      _NoteKind.error => t.red,
    };
    final error = _kind == _NoteKind.error;
    return Semantics(
      liveRegion: error,
      child: _NoteBox(
        tint: tint,
        child: Text(
          text,
          key: Key('qs_voucher_${_kind.name}'),
          style: TextStyle(
            fontSize: FontScale.bodySmall,
            height: 1.6,
            fontWeight: error ? FontWeight.w700 : FontWeight.w500,
            color: _kind == _NoteKind.info
                ? t.ink
                : readableOn(context, tint, on: _NoteBox.fill(t, tint)),
          ),
        ),
      ),
    );
  }
}

class _NoteBox extends StatelessWidget {
  const _NoteBox({required this.tint, required this.child});
  final Color tint;
  final Widget child;

  static Color fill(QsTokens t, Color tint) =>
      Color.alphaBlend(tint.withValues(alpha: .10), t.card);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: fill(QsTokens.of(context), tint),
          borderRadius: BorderRadius.circular(8),
        ),
        child: child,
      );
}
