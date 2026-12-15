// FYA-C / d5: the fiscal-year activation dialog.
//   - shows this device's id with a copy button;
//   - the code field is multi-line and NOT obscured;
//   - one Arabic message per refusal reason (design.md section 6), the dialog
//     stays open and never closes with `true` on a refusal (mutation M18);
//   - an accepted code says "valid for a year starting on ...";
//   - createDirectly: default name and end date, editable, then the year and
//     its periods are created through the accounting repository.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/fiscal_activation/fiscal_year_activation_gate.dart';
import 'package:picpos_erp/core/fiscal_activation/fy_activation_errors.dart';
import 'package:picpos_erp/presentation/widgets/fiscal_year_activation_dialog.dart';
import 'package:picpos_erp/services/fiscal_activation/fiscal_year_activation_service.dart';

import 'fy_activation_widget_kit.dart';

const _errKey = Key('fy_activation_error');

void main() {
  late FakeActivationService service;
  late FakeAccountingRepo repo;
  late FakeLicense license;
  bool? result;

  setUp(() {
    repo = FakeAccountingRepo();
    license = FakeLicense();
    service = FakeActivationService(FyPreflightResult.ok(fakePayload(DateTime(2041, 1, 1))));
    result = null;
    FiscalYearActivationGate.clear();
  });

  Future<void> open(WidgetTester tester, {bool direct = false}) async {
    await tester.binding.setSurfaceSize(const Size(900, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(activationApp(
      service: service,
      repo: repo,
      license: license,
      home: Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            key: const Key('open'),
            onPressed: () async {
              result = await FiscalYearActivationDialog.show(context, createDirectly: direct);
            },
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.byKey(const Key('open')));
    await tester.pumpAndSettle();
  }

  Future<void> typeCodeAndVerify(WidgetTester tester) async {
    await tester.enterText(find.byKey(const Key('fy_activation_code_field')), kTypedCode);
    await tester.tap(find.byKey(const Key('fy_activation_verify')));
    await tester.pumpAndSettle();
  }

  String errorText(WidgetTester tester) => tester.widget<Text>(find.byKey(_errKey)).data!;

  group('the device id', () {
    testWidgets('is shown from the licence service and can be copied', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));

      await open(tester);

      expect(find.text('رقم تعريف هذا الجهاز'), findsOneWidget);
      expect(find.text(kFakeMachineId), findsOneWidget);
      expect(license.calls, 1);

      await tester.tap(find.byKey(const Key('fy_activation_copy_machine_id')));
      await tester.pump();
      expect(copied, kFakeMachineId);
      await tester.pump(const Duration(seconds: 6)); // the toast leaves
    });
  });

  group('the code field', () {
    testWidgets('is multi-line and not obscured', (tester) async {
      await open(tester);
      final field = tester.widget<TextField>(find.byKey(const Key('fy_activation_code_field')));
      expect(field.obscureText, isFalse);
      expect(field.maxLines, greaterThan(1));
      expect(field.minLines, greaterThanOrEqualTo(2));
      // What was typed stays readable.
      await tester.enterText(find.byKey(const Key('fy_activation_code_field')), kTypedCode);
      expect(find.text(kTypedCode), findsOneWidget);
      expect(find.textContaining('كلمة مرور'), findsNothing);
    });

    testWidgets('an empty field asks for the code and does not call the service', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('fy_activation_verify')));
      await tester.pumpAndSettle();
      expect(errorText(tester), 'الصق رمز التفعيل الذي أرسلته Avalon.');
      expect(service.codes, isEmpty);
    });
  });

  group('one Arabic message per refusal reason (design 6)', () {
    final cases = <FyActivationFailure, ({String text, String Function(FyActivationFailure) build})>{
      FyActivationFailure.clientDevice: (
        text: 'تفعيل السنة المالية يتم من جهاز المضيف (الخادم) فقط.',
        build: (f) => fyActivationMessage(f),
      ),
      FyActivationFailure.webDevice: (
        text: 'تفعيل السنة المالية يتم من جهاز المضيف (الخادم) فقط.',
        build: (f) => fyActivationMessage(f),
      ),
      FyActivationFailure.pgOffline: (
        text: 'قاعدة البيانات الرئيسية غير متصلة؛ لا يمكن فتح سنة مالية الآن. أعد المحاولة بعد عودة الاتصال.',
        build: (f) => fyActivationMessage(f),
      ),
      FyActivationFailure.format: (
        text: 'الرمز غير مكتمل أو يحوي أحرفاً غير مسموحة. انسخه كاملاً (27 مجموعة من 5 أحرف).',
        build: (f) => fyActivationMessage(f),
      ),
      FyActivationFailure.typo: (
        text: 'يبدو أن في الرمز خطأ نسخ. راجع المجموعات حرفاً حرفاً أو الصقه من الرسالة مباشرة.',
        build: (f) => fyActivationMessage(f),
      ),
      FyActivationFailure.version: (
        text: 'هذا الرمز صادر لنسخة أحدث من البرنامج. حدِّث البرنامج ثم أعد المحاولة.',
        build: (f) => fyActivationMessage(f),
      ),
      FyActivationFailure.unknownKey: (
        text: 'هذا الرمز صادر لنسخة أحدث من البرنامج. حدِّث البرنامج ثم أعد المحاولة.',
        build: (f) => fyActivationMessage(f),
      ),
      FyActivationFailure.notConfigured: (
        text: 'ميزة تفعيل السنة غير مهيّأة في هذه النسخة. تواصل مع Avalon.',
        build: (f) => fyActivationMessage(f),
      ),
      FyActivationFailure.signature: (
        text: 'رمز التفعيل غير صالح. تأكد أنه صادر من Avalon.',
        build: (f) => fyActivationMessage(f),
      ),
      FyActivationFailure.wrongCompany: (
        text: 'هذا الرمز صادر لجهاز أو منشأة أخرى. أرسل إلى Avalon رقم تعريف هذا الجهاز: $kFakeMachineId.',
        build: (f) => fyActivationMessage(f, machineId: kFakeMachineId),
      ),
      FyActivationFailure.wrongYear: (
        text: 'هذا الرمز لسنة مالية تبدأ في 2041-01-01، لا لتاريخ 2026-01-01. اختر 2041-01-01 في «من تاريخ».',
        build: (f) => fyActivationMessage(f, fyStart: DateTime(2041, 1, 1), requested: DateTime(2026, 1, 1)),
      ),
      FyActivationFailure.expired: (
        text: 'انتهت صلاحية الرمز (صدر في 2040-12-20، وصلاحيته 7 أيام). اطلب رمزاً جديداً من Avalon.',
        build: (f) => fyActivationMessage(f, issuedAt: DateTime(2040, 12, 20)),
      ),
      FyActivationFailure.expiredClockRolledBack: (
        text: 'انتهت صلاحية الرمز. وتاريخ الجهاز يبدو أقدم من آخر تفعيل مسجَّل؛ تأكد من ضبط التاريخ.',
        build: (f) => fyActivationMessage(f),
      ),
      FyActivationFailure.clockBehind: (
        text: 'تاريخ الجهاز (2040-12-01) أقدم من تاريخ إصدار الرمز. صحّح تاريخ الجهاز وساعته ثم أعد المحاولة.',
        build: (f) => fyActivationMessage(f, now: DateTime(2040, 12, 1)),
      ),
      FyActivationFailure.alreadyUsed: (
        text: 'استُعمل هذا الرمز من قبل (2041-01-05 بواسطة admin). لكل سنة رمز واحد لمرة واحدة.',
        build: (f) => fyActivationMessage(f, usedAt: DateTime(2041, 1, 5), userName: 'admin'),
      ),
      FyActivationFailure.yearExists: (
        text: 'السنة المالية التي تبدأ في 2041-01-01 موجودة بالفعل.',
        build: (f) => fyActivationMessage(f, fyStart: DateTime(2041, 1, 1)),
      ),
      FyActivationFailure.noPendingYear: (
        text: 'لا توجد سنة مالية معلَّقة بانتظار التفعيل تبدأ في 2041-01-01.',
        build: (f) => fyActivationMessage(f, fyStart: DateTime(2041, 1, 1)),
      ),
    };

    test('the table covers every refusal reason', () {
      expect(cases.keys.toSet(), FyActivationFailure.values.toSet());
    });

    for (final entry in cases.entries) {
      testWidgets('${entry.key.name}: its message, the dialog stays open, no `true`', (tester) async {
        service.next = FyPreflightResult.refused(entry.key, entry.value.build(entry.key));
        await open(tester);

        await typeCodeAndVerify(tester);

        expect(errorText(tester), entry.value.text);
        expect(service.codes, [kTypedCode]);
        expect(find.byKey(const Key('fy_activation_code_field')), findsOneWidget, reason: 'still open');
        expect(find.byKey(const Key('fy_activation_success')), findsNothing);
        expect(result, isNull, reason: 'the dialog has not closed');

        await tester.tap(find.byKey(const Key('fy_activation_cancel')));
        await tester.pumpAndSettle();
        expect(result, isFalse, reason: 'a refusal never returns true');
      });
    }

    testWidgets('a thrown error is shown and the dialog stays open', (tester) async {
      service = _Throwing();
      await open(tester);
      await typeCodeAndVerify(tester);
      expect(errorText(tester), contains('boom'));
      expect(result, isNull);
    });
  });

  group('an accepted code', () {
    testWidgets('says the year it opens and continues with true', (tester) async {
      await open(tester);
      await typeCodeAndVerify(tester);

      expect(find.text('الرمز صالح لسنة تبدأ في 2041-01-01'), findsOneWidget);
      expect(find.byKey(_errKey), findsNothing);
      expect(find.byKey(const Key('fy_activation_name_field')), findsNothing,
          reason: 'the plain mode leaves the creation to the caller');

      await tester.tap(find.byKey(const Key('fy_activation_continue')));
      await tester.pumpAndSettle();
      expect(result, isTrue);
      expect(repo.created, isEmpty, reason: 'the plain mode creates nothing itself');
    });

    testWidgets('cancelling after acceptance returns false', (tester) async {
      await open(tester);
      await typeCodeAndVerify(tester);
      await tester.tap(find.byKey(const Key('fy_activation_cancel')));
      await tester.pumpAndSettle();
      expect(result, isFalse);
    });
  });

  group('createDirectly', () {
    testWidgets('default name and end date, then the year and its periods are created', (tester) async {
      await open(tester, direct: true);
      await typeCodeAndVerify(tester);

      expect(find.text('الرمز صالح لسنة تبدأ في 2041-01-01'), findsOneWidget);
      expect(tester.widget<TextField>(find.byKey(const Key('fy_activation_name_field'))).controller!.text,
          'السنة المالية 2041');
      expect(tester.widget<TextField>(find.byKey(const Key('fy_activation_end_field'))).controller!.text,
          '2041-12-31');
      expect(repo.created, isEmpty, reason: 'nothing is created before the user confirms');

      await tester.tap(find.byKey(const Key('fy_activation_create')));
      await tester.pumpAndSettle();

      expect(repo.created, hasLength(1));
      expect(repo.created.single.name, 'السنة المالية 2041');
      expect(repo.created.single.start, DateTime(2041, 1, 1));
      expect(repo.created.single.end, DateTime(2041, 12, 31, 23, 59, 59, 999));
      expect(repo.periods, hasLength(1));
      expect(repo.periods.single.yearId, 77);
      expect(repo.periods.single.start, DateTime(2041, 1, 1));
      expect(repo.periods.single.end, DateTime(2041, 12, 31, 23, 59, 59, 999));
      expect(result, isTrue);
      await tester.pump(const Duration(seconds: 6)); // the toast leaves
    });

    testWidgets('a year that does not start on 1 January ends one day before its anniversary', (tester) async {
      service.next = FyPreflightResult.ok(fakePayload(DateTime(2041, 7, 1)));
      await open(tester, direct: true);
      await typeCodeAndVerify(tester);
      expect(tester.widget<TextField>(find.byKey(const Key('fy_activation_end_field'))).controller!.text,
          '2042-06-30');
    });

    testWidgets('name and end date are editable', (tester) async {
      await open(tester, direct: true);
      await typeCodeAndVerify(tester);
      await tester.enterText(find.byKey(const Key('fy_activation_name_field')), 'سنة خاصة');
      await tester.enterText(find.byKey(const Key('fy_activation_end_field')), '2041-06-30');
      await tester.tap(find.byKey(const Key('fy_activation_create')));
      await tester.pumpAndSettle();
      expect(repo.created.single.name, 'سنة خاصة');
      expect(repo.created.single.end, DateTime(2041, 6, 30, 23, 59, 59, 999));
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('an end date not after the start is refused before any creation', (tester) async {
      await open(tester, direct: true);
      await typeCodeAndVerify(tester);
      await tester.enterText(find.byKey(const Key('fy_activation_end_field')), '2040-12-31');
      await tester.tap(find.byKey(const Key('fy_activation_create')));
      await tester.pumpAndSettle();
      expect(errorText(tester), 'تاريخ النهاية يجب أن يكون بعد تاريخ البداية.');
      expect(repo.created, isEmpty);
      expect(result, isNull);
    });

    testWidgets('an unreadable end date is refused', (tester) async {
      await open(tester, direct: true);
      await typeCodeAndVerify(tester);
      await tester.enterText(find.byKey(const Key('fy_activation_end_field')), 'غدا');
      await tester.tap(find.byKey(const Key('fy_activation_create')));
      await tester.pumpAndSettle();
      expect(errorText(tester), 'تاريخ النهاية غير صالح. اكتبه بالشكل 2027-12-31.');
      expect(repo.created, isEmpty);
    });

    testWidgets('a data-layer refusal is shown as it is and the dialog stays open', (tester) async {
      repo.createError = const FiscalYearActivationRefused(
        FyActivationFailure.alreadyUsed,
        'استُعمل هذا الرمز من قبل. لكل سنة رمز واحد لمرة واحدة.',
      );
      await open(tester, direct: true);
      await typeCodeAndVerify(tester);
      await tester.tap(find.byKey(const Key('fy_activation_create')));
      await tester.pumpAndSettle();
      expect(errorText(tester), 'استُعمل هذا الرمز من قبل. لكل سنة رمز واحد لمرة واحدة.');
      expect(repo.periods, isEmpty, reason: 'no periods without a year');
      expect(result, isNull);
      expect(find.byKey(const Key('fy_activation_create')), findsOneWidget);
    });
  });
}

class _Throwing extends FakeActivationService {
  _Throwing() : super(const FyPreflightResult.refused(FyActivationFailure.format, ''));

  @override
  Future<FyPreflightResult> preflight(String code,
          {required int userId, required String userName, bool activateExisting = false}) async =>
      throw StateError('boom');
}
