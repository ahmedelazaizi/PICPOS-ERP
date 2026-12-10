// توصيلُ تنبيه الاسم الحرّ (ب2): الاستدعاءُ القصيرُ في مسارَي الإتمام، والبطاقةُ في
// قسم البيع السريع، وبلا استيرادِ الواجهة لـ`data/database`.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _read(String p) => File(p).readAsStringSync().replaceAll('\r\n', '\n');

void main() {
  test('البيع السريع: الحوارُ قبل الحفظ، ومعرّفُ العميل المختار يُمرَّر لـprocessPayment', () {
    final s = _read('lib/presentation/pos_picpos/screens/picpos_pos_checkout.dart');
    expect(s, contains('promptWalkInNameMatch(context, ref,'));
    expect(s, contains('linkedId ?? resultCustomerId ?? cartState.selectedCustomerId'));
    expect(s.indexOf('promptWalkInNameMatch('),
        lessThan(s.indexOf('.processPayment(')));
  });

  test('فاتورة A4: الحوارُ قبل الحفظ، ومعرّفُ العميل المختار يُمرَّر لـ_saveInvoice', () {
    final s =
        _read('lib/presentation/sales_invoices_picpos/screens/sales_invoice_dialogs.dart');
    expect(s, contains('promptWalkInNameMatch(ctx, ref,'));
    expect(s, contains('customerId: linked ?? partyId,'));
  });

  test('البطاقةُ ضمن قسم البيع السريع', () {
    final s =
        _read('lib/presentation/settings_picpos/screens/settings_picpos_sections_core.dart');
    expect(s, contains('const WalkInCashLinkCard()'));
  });

  test('ملفّات الواجهة الجديدة لا تستورد lib/data/database', () {
    for (final f in [
      'lib/presentation/widgets/dialogs/walk_in_match_prompt.dart',
      'lib/presentation/settings_picpos/widgets/walk_in_cash_link_card.dart',
    ]) {
      expect(_read(f), isNot(contains('data/database/')), reason: f);
    }
  });
}
