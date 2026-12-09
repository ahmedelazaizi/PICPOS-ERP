// اختبار توصيف: يثبّت السلوك الحالي لمعنى المنح المشروط وليس ما يُراد؛ يتغير بقرار موثّق فقط.
//
// الطبقة (هـ): تطبيق الكاشير على الهاتف — `_methodLabel`
// (mobile_pos/lib/screens/pos_payment_dialog.dart:51-56): يضيف « — طلب موافقة
// مدير» إلى طريقة الدفع إن كانت `policy['permissions']` **لا تحوي الكود**
// (`!grants.contains(permission)`)، ولا يقرأ `cond:` إطلاقاً.
// المضيف يرسل `getUserPermissionCodes` كما هي (api_routes_m1_pos.dart:154,183):
// المنح المشروط يحمل الكود **و** `cond:<code>`، فيظهر كمنح كامل (بلا وسم).
// الكود التمثيلي: `pos_payment_credit` (طريقة «آجل»/Credit).
// الناتج: بلا وسم = allowed؛ وسمُ موافقة = needsApproval.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_permissions/picpos_permissions.dart';
import 'package:picpos_pos/screens/pos_payment_dialog.dart';
import 'package:picpos_ui/picpos_ui.dart';
import 'support.dart';

const _approval = 'Request manager approval';

void main() {
  setUpAll(loadTestFonts);

  /// يفتح الحوار بـ[permissions] (null = المفتاح غائب) ويُرجع نصّ عنصر «Credit».
  Future<String> creditLabel(WidgetTester tester, List<String>? permissions) async {
    setSurface(tester, kPhone);
    final bootstrap = M1PosBootstrap.fromJson({
      'paymentMethods': ['cash', 'credit'],
      'safes': [
        {'id': 1, 'name': 'Cash', 'safeType': 'cash'},
      ],
      if (permissions != null) 'policy': {'permissions': permissions},
    });
    await tester.pumpWidget(PicPosMaterialApp(
      settings: PicPosAppSettings(locale: const Locale('en')),
      title: (_) => 'Test',
      home: Scaffold(body: PosPaymentDialog(bootstrap: bootstrap, total: 10, online: true)),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    final texts = tester
        .widgetList<Text>(find.textContaining('Credit'))
        .map((t) => t.data ?? '')
        .toList();
    expect(texts, isNotEmpty);
    return texts.first;
  }

  const code = Perm.posPaymentCredit;

  testWidgets('منح كامل [X] ⇒ allowed (بلا وسم موافقة)', (tester) async {
    expect(await creditLabel(tester, [code]), 'Credit');
  });

  testWidgets('منح مشروط واقعي [X, cond:X] ⇒ يظهر كمنح كامل (بلا وسم)', (tester) async {
    expect(await creditLabel(tester, [code, 'cond:$code']), 'Credit');
  });

  testWidgets('علامة مشروطة وحدَها [cond:X] ⇒ needsApproval (يُعامَل كغير ممنوح)',
      (tester) async {
    expect(await creditLabel(tester, ['cond:$code']), 'Credit — $_approval');
  });

  testWidgets('بلا منح [] ⇒ needsApproval (الوسم نفسُه لغير الممنوح)', (tester) async {
    expect(await creditLabel(tester, const []), 'Credit — $_approval');
  });

  testWidgets('قائمة الصلاحيات غائبة ⇒ بلا وسم (لا حكم)', (tester) async {
    expect(await creditLabel(tester, null), 'Credit');
  });
}
