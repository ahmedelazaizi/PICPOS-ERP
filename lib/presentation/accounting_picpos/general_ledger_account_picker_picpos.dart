import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../core/design_system/type_scale.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/arabic_utils.dart';
import '../../data/providers/providers.dart' show Account;
import '../party_statement_picpos/party_assistant_match.dart';
import '../picpos_shell/picpos_dialog.dart';
import '../picpos_shell/picpos_empty_state.dart';

/// هل [a] يطابق نصَّ الحساب الذي كتبه المستخدمُ للمساعد؟ (الاسمُ أو الرمز،
/// بتطبيع الألف والياء والتاء المربوطة وبترتيبٍ حرٍّ للكلمات.) تستعمله شاشةُ
/// دفتر الأستاذ للاختيار التلقائيّ وللحوار حين يفتحه المساعد.
bool ledgerAccountMatchesQuery(Account a, String query) =>
    assistantPartyMatches(name: a.name, code: a.code, query: query);

/// منتقي الحساب في دفتر الأستاذ (نُقل كما هو من الشاشة، وهي عند سقف الحجم).
///
/// [initialQuery] غيرُ فارغٍ ⇒ فتحه المساعدُ: الحقلُ مملوءٌ بالنصّ والتطبيعُ
/// العربيُّ الأوسع للحوار هذا وحدَه. فارغٌ ⇒ بحثُ المستخدم كما كان تماماً.
Future<Account?> showLedgerAccountPicker(
  BuildContext context,
  List<Account> accounts, {
  String initialQuery = '',
}) =>
    showDialog<Account>(
      context: context,
      builder: (ctx) =>
          _AccountPickerDialog(accounts: accounts, initialQuery: initialQuery),
    );

class _AccountPickerDialog extends StatefulWidget {
  const _AccountPickerDialog({
    required this.accounts,
    required this.initialQuery,
  });

  final List<Account> accounts;
  final String initialQuery;

  @override
  State<_AccountPickerDialog> createState() => _AccountPickerDialogState();
}

class _AccountPickerDialogState extends State<_AccountPickerDialog> {
  late final TextEditingController _ctrl =
      TextEditingController(text: widget.initialQuery);
  late String _filter = widget.initialQuery;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  bool _matches(Account a) {
    if (_filter.isEmpty) return true;
    if (widget.initialQuery.isNotEmpty) {
      return ledgerAccountMatchesQuery(a, _filter);
    }
    final q = ArabicUtils.normalize(_filter.toLowerCase());
    return ArabicUtils.normalize(a.name.toLowerCase()).contains(q) ||
        a.code.contains(q);
  }

  @override
  Widget build(BuildContext ctx) {
    final accounts = widget.accounts;
    final matches = accounts.where(_matches).toList();

    return PicPosDialog(
      icon: PhosphorIconsBold.listMagnifyingGlass,
      title: tr('اختر الحساب'),
      subtitle: tr('{p0} من {p1} حساباً',
          {'p0': matches.length, 'p1': accounts.length}),
      width: 560,
      onCancel: () => Navigator.pop(ctx),
      body: [
        TextField(
          key: const ValueKey('ledger_account_search'),
          controller: _ctrl,
          autofocus: true,
          onChanged: (v) => setState(() => _filter = v),
          decoration: InputDecoration(
            isDense: true,
            hintText: tr('بحث بالاسم أو الرمز...'),
            prefixIcon: const Icon(PhosphorIconsBold.magnifyingGlass, size: IconScale.small),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 380,
          child: matches.isEmpty
              ? PicPosEmptyState(
                  icon: PhosphorIconsBold.magnifyingGlass,
                  title: tr('لا حسابَ يطابق البحث'),
                )
              : ListView.builder(
                  itemCount: matches.length,
                  itemBuilder: (ctx, i) {
                    final acc = matches[i];
                    // التدرّجُ من طول الرمز — نفسُ قاعدةِ الأصل.
                    final level = (acc.code.length / 2).floor();
                    return ListTile(
                      key: ValueKey('ledger_account_row_${acc.id}'),
                      dense: true,
                      contentPadding: EdgeInsetsDirectional.only(
                        start: 12.0 + (level * 12.0),
                        end: 12,
                      ),
                      leading: CircleAvatar(
                        radius: 13,
                        backgroundColor:
                            AppColors.primary.withValues(alpha: 0.10),
                        child: Text(
                          acc.code.isNotEmpty ? acc.code.substring(0, 1) : '?',
                          style: const TextStyle(
                              fontSize: FontScale.micro, color: AppColors.primary),
                        ),
                      ),
                      title: Text(
                        '${acc.code} — ${trData(acc.name)}',
                        style: TextStyle(
                          fontSize: FontScale.bodySmall,
                          fontWeight:
                              level <= 2 ? FontWeight.w800 : FontWeight.normal,
                        ),
                      ),
                      subtitle: Text(
                        _accountTypeLabel(acc.accountType),
                        style: const TextStyle(fontSize: FontScale.micro),
                      ),
                      onTap: () => Navigator.pop(ctx, acc),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

/// تسميةُ نوع الحساب للعرض؛ سلسلةُ if لا switch (قاعدةُ 	r() في المشروع).
String _accountTypeLabel(String type) {
  if (type == 'asset') return tr('أصول');
  if (type == 'contra_asset') return tr('أصول مقابلة');
  if (type == 'liability') return tr('خصوم');
  if (type == 'equity') return tr('حقوق ملكية');
  if (type == 'revenue') return tr('إيرادات');
  if (type == 'contra_revenue') return tr('إيرادات مقابلة');
  if (type == 'expense') return tr('مصروفات');
  return type;
}
