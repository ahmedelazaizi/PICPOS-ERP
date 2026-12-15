// D01 on the screen «ربط الشركة بالسحابة»: the three technical fields are
// LTR, a wrong form is refused with a simple Arabic message under its field
// and NOTHING reaches the controller's save; the key is never on screen.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/presentation/settings_picpos/screens/cloud_link_settings_screen.dart';
import 'package:picpos_erp/services/cloud_sync/cloud_link_controller.dart';
import 'package:picpos_erp/services/cloud_sync/cloud_link_validation.dart';

const _id = '3f2a9c1e-7b4d-4e0a-9d51-2c8f6a0b1e34';
final _key = 'A1b2C3d4' * 5 + 'Efg';

class _Fake implements CloudLinkController {
  final saved = <Map<String, String>>[];

  @override
  Future<CloudLinkView> load({bool includeSecret = true}) async => const CloudLinkView(
    enabled: false,
    url: '',
    linkId: '',
    hasSecret: false,
    intervalMinutes: 5,
    posted: 0,
    conflicts: [],
  );

  @override
  Future<CloudLinkFormErrors> validate({
    required bool enabled,
    required String url,
    required String linkId,
    required String secret,
  }) async => validateCloudLinkForm(
    enabled: enabled, url: url, linkId: linkId, secret: secret, hasStoredSecret: false,
  );

  @override
  Future<void> save({
    required bool enabled,
    required String url,
    required String linkId,
    required String secret,
    required int intervalMinutes,
    required int? postingUserId,
  }) async => saved.add({'url': url, 'linkId': linkId, 'secret': secret});

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Plain Text widgets only (an obscured EditableText still reports its raw value to find.text).
Finder _textWidgetsWith(String part) =>
    find.byWidgetPredicate((w) => w is Text && (w.data ?? '').contains(part));

void main() {
  late _Fake fake;

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    fake = _Fake();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [cloudLinkControllerProvider.overrideWithValue(fake)],
        child: const MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: CloudLinkSettingsScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The link is switched on so empty fields count as missing.
    await tester.tap(find.byType(Switch));
    await tester.pump();
  }

  Finder field(String key) => find.descendant(
    of: find.byKey(Key(key)),
    matching: find.byType(TextField),
  );

  Future<void> fill(WidgetTester tester, {String? url, String? id, String? key}) async {
    await tester.enterText(field('cloud_link_url'), url ?? 'https://a.b:8443');
    await tester.enterText(field('cloud_link_id'), id ?? _id);
    await tester.enterText(field('cloud_link_secret'), key ?? _key);
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5)); // let the toast go
  }

  testWidgets('the three fields are LTR inside the RTL screen', (tester) async {
    await pump(tester);
    for (final k in ['cloud_link_url', 'cloud_link_id', 'cloud_link_secret']) {
      final e = tester.widget<EditableText>(
        find.descendant(of: find.byKey(Key(k)), matching: find.byType(EditableText)),
      );
      expect(e.textDirection, TextDirection.ltr, reason: k);
      expect(e.textAlign, TextAlign.left, reason: k);
    }
  });

  testWidgets('an English address saved from the RTL screen keeps its order', (tester) async {
    await pump(tester);
    await fill(tester, url: 'https://a.b:8443');
    await save(tester);
    expect(fake.saved, hasLength(1));
    expect(fake.saved.single['url'], 'https://a.b:8443');
    expect(fake.saved.single['linkId'], _id);
  });

  testWidgets('a pasted address with spaces and marks is saved clean', (tester) async {
    await pump(tester);
    await fill(tester, url: ' \u200Ehttps://a.b:8443 \n');
    await save(tester);
    expect(fake.saved.single['url'], 'https://a.b:8443');
  });

  testWidgets('http:// is refused: message shown, nothing saved', (tester) async {
    await pump(tester);
    await fill(tester, url: 'http://a.b:8443');
    await save(tester);
    expect(find.text('يجب أن يبدأ العنوان بـ https://'), findsOneWidget);
    expect(fake.saved, isEmpty);
  });

  testWidgets('8080 as the link id is refused with the Arabic hint', (tester) async {
    await pump(tester);
    await fill(tester, id: '8080');
    await save(tester);
    expect(find.text('هذا ليس معرّف ربط. المعرّف يشبه: 3f2a…-…'), findsOneWidget);
    expect(fake.saved, isEmpty);
  });

  testWidgets('a 31-character key is refused: «ناقص: 31 من 43»', (tester) async {
    await pump(tester);
    await fill(tester, key: 'k' * 31);
    await save(tester);
    expect(find.text('المفتاح ناقص: 31 حرفاً من 43. الصقه بدل كتابته'), findsOneWidget);
    expect(fake.saved, isEmpty);
  });

  testWidgets('editing a wrong field clears its message', (tester) async {
    await pump(tester);
    await fill(tester, id: '8080');
    await save(tester);
    expect(find.textContaining('هذا ليس معرّف ربط'), findsOneWidget);
    await tester.enterText(field('cloud_link_id'), _id);
    await tester.pump();
    expect(find.textContaining('هذا ليس معرّف ربط'), findsNothing);
  });

  testWidgets('the key is on no text of the screen, before or after saving', (tester) async {
    await pump(tester);
    await fill(tester);
    expect(_textWidgetsWith(_key), findsNothing);
    await save(tester);
    expect(_textWidgetsWith(_key), findsNothing);
    expect(_textWidgetsWith('A1b2C3d4'), findsNothing);
    expect(
      tester.widget<EditableText>(find.descendant(
        of: find.byKey(const Key('cloud_link_secret')),
        matching: find.byType(EditableText),
      )).obscureText,
      isTrue,
    );
  });

  testWidgets('«لصق» in the address field cleans the clipboard text', (tester) async {
    await pump(tester);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') {
        return <String, dynamic>{'text': ' https://a.b:8443\r\n'};
      }
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.tap(find.descendant(
      of: find.byKey(const Key('cloud_link_url')),
      matching: find.byKey(const Key('technical_field_paste')),
    ));
    await tester.pump();
    expect(
      tester.widget<TextField>(field('cloud_link_url')).controller!.text,
      'https://a.b:8443',
    );
  });
}
