import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/party_name_match.dart';
import 'package:picpos_erp/presentation/parties_picpos/dialogs/party_name_warning.dart';

void main() {
  const supplier = PartyNameMatch(id: 1, name: 'أحمد', isCustomer: false,
      isSupplier: true, accountCode: '2111-00001', balance: 42, phone: null);
  testWidgets('007: opposite role warning offers save and cancel', (tester) async {
    bool? answer;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(
      builder: (context) => TextButton(onPressed: () async {
        answer = await showPartyNameWarning(context, [supplier], isCustomer: true);
      }, child: const Text('open')),
    ))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2111-00001'), findsWidgets);
    expect(find.textContaining('سيُنشأ حساب مستقل للعميل'), findsOneWidget);
    expect(find.textContaining('42'), findsOneWidget);
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    expect(answer, false);
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ كطرف جديد'));
    await tester.pumpAndSettle();
    expect(answer, true);
  });
}
