// D01: the shared technical field is always left-to-right (even inside a
// right-to-left screen), cleans what is typed or pasted, has paste/copy
// buttons, and never shows a secret unless the user asks.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/presentation/widgets/technical_text_field.dart';

/// Plain Text widgets only: find.text also matches an EditableText's raw value, which paints as bullets while obscured.
Finder _textWidgetsWith(String part) =>
    find.byWidgetPredicate((w) => w is Text && (w.data ?? '').contains(part));

void main() {
  late TextEditingController controller;
  String? clipboard;

  setUp(() {
    controller = TextEditingController();
    clipboard = null;
  });
  tearDown(() => controller.dispose());

  Future<void> pump(WidgetTester tester, {bool secret = false}) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') {
        return clipboard == null ? null : <String, dynamic>{'text': clipboard};
      }
      if (call.method == 'Clipboard.setData') {
        clipboard = (call.arguments as Map)['text'] as String?;
      }
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl, // an Arabic screen
          child: Scaffold(
            body: TechnicalTextField(
              controller: controller,
              label: 'عنوان السيرفر السحابي',
              secret: secret,
            ),
          ),
        ),
      ),
    );
  }

  EditableText editable(WidgetTester tester) =>
      tester.widget<EditableText>(find.byType(EditableText));

  testWidgets('inside an RTL screen the field is LTR and left-aligned', (tester) async {
    await pump(tester);
    expect(editable(tester).textDirection, TextDirection.ltr);
    expect(editable(tester).textAlign, TextAlign.left);
    expect(editable(tester).autocorrect, isFalse);
    expect(editable(tester).enableSuggestions, isFalse);
  });

  testWidgets('an English address typed in the RTL field is kept in order', (tester) async {
    await pump(tester);
    await tester.enterText(find.byType(TextField), 'https://a.b:8443');
    expect(controller.text, 'https://a.b:8443');
  });

  testWidgets('spaces, new lines and direction marks are removed as they arrive', (tester) async {
    await pump(tester);
    await tester.enterText(find.byType(TextField), ' \u200Ehttps://a.b:8443 \r\n\u202B');
    expect(controller.text, 'https://a.b:8443');
  });

  testWidgets('«لصق» pastes the clipboard cleaned', (tester) async {
    await pump(tester);
    clipboard = '  \u200Fhttps://a.b:8443\n ';
    await tester.tap(find.byKey(const Key('technical_field_paste')));
    await tester.pump();
    expect(controller.text, 'https://a.b:8443');
  });

  testWidgets('«نسخ» copies the value', (tester) async {
    await pump(tester);
    await tester.enterText(find.byType(TextField), 'https://a.b:8443');
    await tester.tap(find.byKey(const Key('technical_field_copy')));
    await tester.pump();
    expect(clipboard, 'https://a.b:8443');
  });

  group('a secret', () {
    const key = 'SeCrEtKeyValue1234567890abcdefghijklmnopqrs';

    testWidgets('is hidden: not in any text, copy is off, until revealed', (tester) async {
      await pump(tester, secret: true);
      await tester.enterText(find.byType(TextField), key);
      expect(editable(tester).obscureText, isTrue);
      expect(_textWidgetsWith(key), findsNothing);
      expect(_textWidgetsWith('SeCrEt'), findsNothing);
      final copy = tester.widget<IconButton>(find.byKey(const Key('technical_field_copy')));
      expect(copy.onPressed, isNull, reason: 'a hidden secret cannot be copied');

      await tester.tap(find.byKey(const Key('technical_field_reveal')));
      await tester.pump();
      expect(editable(tester).obscureText, isFalse);

      await tester.tap(find.byKey(const Key('technical_field_reveal')));
      await tester.pump();
      expect(editable(tester).obscureText, isTrue, reason: 'hidden again');
    });

    testWidgets('is also left-to-right', (tester) async {
      await pump(tester, secret: true);
      expect(editable(tester).textDirection, TextDirection.ltr);
    });

    testWidgets('a non-secret field has no reveal button', (tester) async {
      await pump(tester);
      expect(find.byKey(const Key('technical_field_reveal')), findsNothing);
    });
  });
}
