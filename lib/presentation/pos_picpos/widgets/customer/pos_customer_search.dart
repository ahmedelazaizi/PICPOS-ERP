import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../data/providers/party_name_search_provider.dart';
import '../../../../data/providers/providers.dart';

final _digit = RegExp('[0-9]');

/// هل يطابق العميلُ نصَّ البحث: الاسم أو الهاتف أو رقم العميل أو رقم حسابه؟
///
/// يُنادى من `build`. أرقامُ الحسابات تُقرأ حين يكون في النصّ رقمٌ فقط، فالبحثُ
/// بالاسم لا يقرأ الدليل.
bool Function(Party) posCustomerMatcher(WidgetRef ref, String query) {
  final q = query.trim().toLowerCase();
  final accounts = _digit.hasMatch(q)
      ? ref.watch(partyAccountCodesProvider).value ?? const <int, String>{}
      : const <int, String>{};
  return (p) =>
      p.name.toLowerCase().contains(q) ||
      (p.phone?.contains(q) ?? false) ||
      (p.code?.toLowerCase().contains(q) ?? false) ||
      (accounts[p.id]?.contains(q) ?? false);
}
