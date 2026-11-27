import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:picpos_erp/data/providers/party_name_search_provider.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/domain/models/party_name_match.dart';

Future<bool> confirmPartyName(BuildContext context, WidgetRef ref, String name,
    {required bool isCustomer, required bool isSupplier}) async {
  if (isCustomer && isSupplier) {
    throw Exception('أنشئ العميل والمورد كجهتين منفصلتين بالاسم نفسه');
  }
  ref.invalidate(partyNameMatchesProvider(name));
  // التحذيرُ **استشاريٌّ لا حارس** (قرار الشركة و-4: تكرارُ الاسم مسموحٌ
  // بتحذير): فشلُ البحث (قاعدةٌ غيرُ متاحة، خطأُ قراءة) **لا يمنع الحفظ** — يُحفظ
  // الطرفُ بلا تحذيرٍ بدل أن يضيع إدخالُ المستخدم.
  List<PartyNameMatch> matches;
  try {
    matches = await ref.read(partyNameMatchesProvider(name).future);
  } catch (_) {
    return true;
  }
  if (!context.mounted) return false;
  return showPartyNameWarning(context, matches, isCustomer: isCustomer);
}

Future<bool> showPartyNameWarning(
  BuildContext context,
  List<PartyNameMatch> matches, {
  required bool isCustomer,
}) async {
  if (matches.isEmpty) return true;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(tr('أسماء أطراف متطابقة')),
      content: SizedBox(
        width: 500,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final match in matches) ...[
                ListTile(
                  title: Text(match.name),
                  subtitle: Text('${_role(match)} · ${_ltr(match.accountCode)}'),
                  trailing: Text(match.balance.toStringAsFixed(2)),
                ),
                if (isCustomer && match.isSupplier && !match.isCustomer)
                  Text(tr('موجود كمورد برقم حساب {p0}: سيُنشأ حساب مستقل للعميل',
                      {'p0': _ltr(match.accountCode)})),
                if (!isCustomer && match.isCustomer && !match.isSupplier)
                  Text(tr('موجود كعميل برقم حساب {p0}: سيُنشأ حساب مستقل للمورد',
                      {'p0': _ltr(match.accountCode)})),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(tr('إلغاء'))),
        ElevatedButton(onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(tr('حفظ كطرف جديد'))),
      ],
    ),
  );
  return confirmed ?? false;
}

String _role(PartyNameMatch match) {
  if (match.isCustomer && match.isSupplier) return tr('عميل ومورد');
  if (match.isCustomer) return tr('عميل');
  if (match.isSupplier) return tr('مورد');
  return tr('طرف');
}

/// Keeps an account code like 2111-00001 readable inside right-to-left text.
String _ltr(String? code) => '\u2066${code ?? '—'}\u2069';
