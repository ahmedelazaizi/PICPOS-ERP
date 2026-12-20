import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../app/src/app_state.dart';
import '../app/src/ui/home_page.dart';
import 'support.dart';

const _machine = '0123456789ABCDEF';

void main() {
  late Directory dir;
  late String keyPath;
  late String ledgerPath;
  String? clipboard;

  setUp(() {
    dir = makeTempDir('ui');
    ledgerPath = p.join(dir.path, 'ledger.csv');
    clipboard = null;
  });
  tearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows may still hold a handle for a moment; the OS temp dir is cleaned later.
    }
  });

  void mockClipboard(WidgetTester tester) {
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard = (call.arguments as Map)['text'] as String?;
        return null;
      }
      if (call.method == 'Clipboard.getData') {
        return clipboard == null ? null : <String, dynamic>{'text': clipboard};
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
  }

  Future<IssuerController> pump(WidgetTester tester,
      {bool confirm = false, FakeDialogs? dialogs}) async {
    tester.view.physicalSize = const Size(1400, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    mockClipboard(tester);
    keyPath = (await tester.runAsync(() => writeTempPrivateKey(dir)))!;
    final controller = IssuerController(
      store: MemorySettingsStore(IssuerSettings(
        privateKeyPath: keyPath,
        ledgerPath: ledgerPath,
        confirmBeforeIssue: confirm,
      )),
      dialogs: dialogs ?? FakeDialogs(),
    );
    await controller.load();
    await tester.pumpWidget(IssuerApp(controller: controller));
    await tester.pumpAndSettle();
    return controller;
  }

  FilledButton issueButton(WidgetTester tester) => tester.widget<FilledButton>(
      find.byKey(const ValueKey('issue-button')));

  Future<void> fillForm(WidgetTester tester) async {
    await tester.enterText(find.byKey(const ValueKey('machine-field')), _machine);
    await tester.tap(find.byKey(const ValueKey('edition-lite')));
    await tester.enterText(
        find.byKey(const ValueKey('reference-field')), 'شركة النور');
    await tester.pump();
  }

  Future<void> issue(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('issue-button')));
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(() => Future<void>.delayed(
          const Duration(milliseconds: 50)));
      await tester.pump();
      if (find.byKey(const ValueKey('result-card')).evaluate().isNotEmpty ||
          find.byKey(const ValueKey('error-banner')).evaluate().isNotEmpty) {
        break;
      }
    }
  }

  testWidgets('issue button stays disabled until every field is complete',
      (tester) async {
    await pump(tester);
    expect(issueButton(tester).onPressed, isNull);

    await tester.enterText(find.byKey(const ValueKey('machine-field')), 'abc');
    await tester.pump();
    expect(find.textContaining('الصيغة غير صحيحة'), findsOneWidget);
    expect(issueButton(tester).onPressed, isNull);

    await tester.enterText(
        find.byKey(const ValueKey('machine-field')), '0123-4567 89ab-cdef');
    await tester.pump();
    // Cleaned automatically: upper case, no dashes or spaces.
    expect(find.text(_machine), findsOneWidget);
    expect(issueButton(tester).onPressed, isNull); // no edition yet

    await tester.tap(find.byKey(const ValueKey('edition-full')));
    await tester.pump();
    expect(issueButton(tester).onPressed, isNull); // no reference yet

    await tester.enterText(find.byKey(const ValueKey('reference-field')), 'عميل');
    await tester.pump();
    expect(issueButton(tester).onPressed, isNotNull);
  });

  testWidgets('paste button fills a cleaned machine id', (tester) async {
    await pump(tester);
    clipboard = 'ab12-cd34 ef56-7890';
    await tester.tap(find.byKey(const ValueKey('paste-button')));
    await tester.pump();
    expect(find.text('AB12CD34EF567890'), findsOneWidget);
  });

  testWidgets('an invalid extra module is refused, a valid one becomes a tag',
      (tester) async {
    await pump(tester);
    await tester.enterText(find.byKey(const ValueKey('module-field')), 'Bad-Tag');
    await tester.tap(find.byKey(const ValueKey('module-add')));
    await tester.pump();
    expect(find.textContaining('وحدة غير صالحة'), findsOneWidget);
    expect(find.byType(InputChip), findsNothing);

    await tester.enterText(find.byKey(const ValueKey('module-field')), 'good_tag');
    await tester.tap(find.byKey(const ValueKey('module-add')));
    await tester.pump();
    expect(find.byType(InputChip), findsOneWidget);
  });

  testWidgets('success shows the key card; copy puts the key on the clipboard',
      (tester) async {
    await pump(tester);
    await fillForm(tester);
    expect(find.byKey(const ValueKey('result-card')), findsNothing);
    await issue(tester);

    expect(find.byKey(const ValueKey('result-card')), findsOneWidget);
    final box = tester.widget<SelectableText>(
        find.descendant(
            of: find.byKey(const ValueKey('license-box')),
            matching: find.byType(SelectableText)));
    final shownKey = box.data!;
    expect(shownKey, startsWith('PP2-'));
    // The ledger row was written before the key was shown.
    expect(File(ledgerPath).existsSync(), isTrue);

    await tester.tap(find.byKey(const ValueKey('copy-button')));
    await tester.pump();
    expect(clipboard, shownKey);
    expect(find.textContaining('تم نسخ المفتاح'), findsWidgets);

    // Hide / show.
    await tester.tap(find.byKey(const ValueKey('reveal-button')));
    await tester.pump();
    expect(find.textContaining('PP2-'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('reveal-button')));
    await tester.pump();
    expect(find.textContaining('PP2-'), findsOneWidget);
  });

  testWidgets('save writes the key to the file the user chose',
      (tester) async {
    final dialogs = FakeDialogs()..savePath = p.join(dir.path, 'license.txt');
    await pump(tester, dialogs: dialogs);
    await fillForm(tester);
    await issue(tester);
    final shownKey = tester
        .widget<SelectableText>(find.descendant(
            of: find.byKey(const ValueKey('license-box')),
            matching: find.byType(SelectableText)))
        .data!;
    await tester.tap(find.byKey(const ValueKey('save-button')));
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      if (File(dialogs.savePath!).existsSync()) break;
    }
    expect(File(dialogs.savePath!).readAsStringSync(), shownKey);
  });

  testWidgets('the confirmation dialog lists machine, edition and reference',
      (tester) async {
    await pump(tester, confirm: true);
    await fillForm(tester);
    await tester.tap(find.byKey(const ValueKey('issue-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('confirm-dialog')), findsOneWidget);
    expect(find.textContaining('مرتبط بهذا الجهاز وحده'), findsOneWidget);
    expect(find.descendant(
        of: find.byKey(const ValueKey('confirm-dialog')),
        matching: find.text(_machine)), findsOneWidget);
    expect(find.descendant(
        of: find.byKey(const ValueKey('confirm-dialog')),
        matching: find.text('لايت')), findsOneWidget);
    expect(find.descendant(
        of: find.byKey(const ValueKey('confirm-dialog')),
        matching: find.text('شركة النور')), findsOneWidget);
    // Cancelling issues nothing.
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    expect(File(ledgerPath).existsSync(), isFalse);
    expect(find.byKey(const ValueKey('result-card')), findsNothing);
  });

  testWidgets('a ledger failure shows an Arabic error and no key',
      (tester) async {
    await pump(tester);
    Directory(ledgerPath).createSync(); // a directory blocks the ledger file
    await fillForm(tester);
    await issue(tester);
    expect(find.byKey(const ValueKey('result-card')), findsNothing);
    expect(find.byKey(const ValueKey('error-banner')), findsOneWidget);
    expect(find.textContaining('لم يُصدَر أي مفتاح'), findsOneWidget);
    expect(find.textContaining('PP2-'), findsNothing);
  });

  testWidgets('the ledger screen lists the rows and never shows the key',
      (tester) async {
    await pump(tester);
    await fillForm(tester);
    await issue(tester);
    final key = tester
        .widget<SelectableText>(find.descendant(
            of: find.byKey(const ValueKey('license-box')),
            matching: find.byType(SelectableText)))
        .data!;
    final fp = File(ledgerPath).readAsLinesSync().last.split(',').last;

    await tester.tap(find.byKey(const ValueKey('tab-ledger')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ledger-table')), findsOneWidget);
    expect(find.text(fp), findsOneWidget);
    expect(find.text(_machine), findsOneWidget);
    expect(find.text('شركة النور'), findsOneWidget);
    expect(find.text('لايت'), findsWidgets);
    expect(find.textContaining(key.substring(0, 20)), findsNothing);
    expect(find.textContaining('PP2-'), findsNothing);

    // Edition filter: "full" hides the lite row; search narrows too.
    await tester.tap(find.byKey(const ValueKey('filter-full')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ledger-table')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('filter-all')));
    await tester.enterText(find.byKey(const ValueKey('ledger-search')), 'zzz');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ledger-table')), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('ledger-search')), 'النور');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ledger-table')), findsOneWidget);
  });

  testWidgets('settings refuse a ledger path inside a git repository',
      (tester) async {
    final repo = Directory(p.join(dir.path, 'repo'))..createSync();
    Directory(p.join(repo.path, '.git')).createSync();
    final controller = await pump(tester);
    await tester.tap(find.byKey(const ValueKey('tab-settings')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('ledger-path-field')),
        p.join(repo.path, 'issued.csv'));
    await tester.pumpAndSettle();
    expect(find.textContaining('مسار سجل التراخيص داخل مستودع git'), findsOneWidget);
    expect(tester.widget<FilledButton>(
            find.byKey(const ValueKey('settings-save'))).onPressed, isNull);
    expect(controller.settings.ledgerPath, ledgerPath);
  });

  testWidgets('settings save only paths and the confirm flag', (tester) async {
    final store = MemorySettingsStore();
    tester.view.physicalSize = const Size(1400, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = IssuerController(store: store, dialogs: FakeDialogs());
    await controller.load();
    await tester.pumpWidget(IssuerApp(controller: controller));
    await tester.tap(find.byKey(const ValueKey('tab-settings')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('key-path-field')), r'D:\keys\private_key.txt');
    await tester.tap(find.byKey(const ValueKey('settings-save')));
    await tester.pumpAndSettle();
    expect(find.text('تم حفظ الإعدادات.'), findsOneWidget);
    expect(store.value.privateKeyPath, r'D:\keys\private_key.txt');
    expect(store.value.confirmBeforeIssue, isTrue);
  });

  group('key path suggestion', () {
    Future<(IssuerController, MemorySettingsStore, List<String>)> pumpSettings(
        WidgetTester tester,
        {required bool exists,
        String savedKey = ''}) async {
      tester.view.physicalSize = const Size(1400, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final store = MemorySettingsStore(IssuerSettings(privateKeyPath: savedKey));
      final probed = <String>[];
      final controller = IssuerController(
        store: store,
        dialogs: FakeDialogs(),
        fileExists: (path) {
          probed.add(path);
          return exists;
        },
      );
      await controller.load();
      await tester.pumpWidget(IssuerApp(controller: controller));
      await tester.tap(find.byKey(const ValueKey('tab-settings')));
      await tester.pumpAndSettle();
      return (controller, store, probed);
    }

    testWidgets('existing file shows the suggestion and saves nothing until used',
        (tester) async {
      final (controller, store, probed) =
          await pumpSettings(tester, exists: true);
      expect(find.byKey(const ValueKey('key-suggestion')), findsOneWidget);
      expect(find.text(IssuerController.suggestedKeyPath), findsOneWidget);
      expect(probed.toSet(), {IssuerController.suggestedKeyPath});
      expect(store.value.privateKeyPath, isEmpty);
      expect(controller.settings.privateKeyPath, isEmpty);

      await tester.tap(find.byKey(const ValueKey('key-suggestion-use')));
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<TextField>(find.byKey(const ValueKey('key-path-field')))
              .controller!
              .text,
          IssuerController.suggestedKeyPath);
      expect(store.value.privateKeyPath, isEmpty,
          reason: 'filling the field is not saving');
      expect(find.byKey(const ValueKey('key-suggestion')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('settings-save')));
      await tester.pumpAndSettle();
      expect(store.value.privateKeyPath, IssuerController.suggestedKeyPath);
    });

    testWidgets('missing file shows no suggestion', (tester) async {
      await pumpSettings(tester, exists: false);
      expect(find.byKey(const ValueKey('key-suggestion')), findsNothing);
      expect(find.byKey(const ValueKey('key-suggestion-use')), findsNothing);
    });

    testWidgets('a saved key path hides the suggestion', (tester) async {
      await pumpSettings(tester, exists: true, savedKey: r'D:\other\key.txt');
      expect(find.byKey(const ValueKey('key-suggestion')), findsNothing);
    });
  });
}
