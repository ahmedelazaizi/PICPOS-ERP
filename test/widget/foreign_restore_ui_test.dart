// ع-8: واجهةُ استعادة نسخة جهازٍ آخر من الزرّ نفسه، ورمزُ الاسترداد بجانب النسخ.
import 'dart:io';

import 'package:file_picker/file_picker.dart';
// ignore: implementation_imports
import 'package:file_picker/src/platform/file_picker_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/data/providers/foreign_restore_provider.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/second_backup_provider.dart';
import 'package:picpos_erp/domain/repositories/settings_repository.dart';
import 'package:picpos_erp/presentation/settings_picpos/widgets/database_encryption_block.dart';
import 'package:picpos_erp/presentation/widgets/settings/backup_restore_widget_io.dart';
import 'package:picpos_erp/services/db_encryption_actions.dart';

class _Repo implements ISettingsRepository {
  bool opensHere = false;
  int safetyBackups = 0;

  @override
  Future<String?> createBackup() async {
    safetyBackups++;
    return 'safety.db';
  }

  @override
  Future<bool> restoreBackup(String path) async => opensHere;

  @override
  Future<bool> exportBackup(String destinationFolder) async => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Actions implements DbEncryptionActions {
  String? code;
  DbEncryptionState state = DbEncryptionState.migrated;
  final audits = <String>[];

  @override
  Future<DbEncryptionStatus> status() async =>
      DbEncryptionStatus(state: state, recoveryCodePending: code != null);

  @override
  Future<String?> pendingRecoveryCode() async => code;

  @override
  Future<void> acknowledgeRecoveryCode() async => code = null;

  @override
  Future<void> audit(String action, String description) async =>
      audits.add(action);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _NoSecondFolder extends SecondBackupNotifier {
  @override
  Future<SecondBackupFolder> build() async => const SecondBackupFolder(null);
}

class _Picker extends FilePickerPlatform {
  _Picker(this.file);
  final String file;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
    bool cancelUploadOnWindowBlur = true,
  }) async =>
      FilePickerResult([
        PlatformFile(path: file, name: 'backup.db', size: 1),
      ]);

  @override
  Future<String?> getDirectoryPath({
    String? dialogTitle,
    bool lockParentWindow = false,
    String? initialDirectory,
  }) async =>
      r'E:\';
}

void main() {
  late Directory dir;
  late _Repo repo;
  late _Actions actions;
  late List<String?> secrets;
  late RestoreAttempt Function(String? secret) answer;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('picpos_foreign_ui_');
    final file = File('${dir.path}${Platform.pathSeparator}backup.db')
      ..writeAsStringSync('x');
    FilePickerPlatform.instance = _Picker(file.path);
    repo = _Repo();
    actions = _Actions();
    secrets = [];
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<void> pump(WidgetTester tester, {bool admin = true}) async {
    tester.view.physicalSize = const Size(1366, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        settingsRepositoryProvider.overrideWithValue(repo),
        secondBackupProvider.overrideWith(_NoSecondFolder.new),
        dbEncryptionSupportedProvider.overrideWithValue(true),
        dbEncryptionActionsProvider.overrideWithValue(actions),
        currentUserPermissionsProvider.overrideWith(
            (ref) async => admin ? ['system_admin'] : ['settings_backup']),
        restoreForeignBackupProvider.overrideWithValue((path, {secret}) async {
          secrets.add(secret);
          return answer(secret);
        }),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const Scaffold(
          body: SingleChildScrollView(child: BackupRestoreWidget()),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  /// يضغط «استعادة» ويؤكّد بالكلمة. فحصُ وجود الملف قراءةُ قرصٍ حقيقية.
  Future<void> restore(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(OutlinedButton, 'استعادة'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'استعادة');
    await tester.pumpAndSettle();
    await tester.tap(find.text('استعادة النسخة'));
    await tester.pump();
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
  }

  final secretDialog = find.byKey(const Key('foreign_restore_dialog'));
  final secretField = find.byKey(const Key('foreign_restore_secret'));
  final resultDialog = find.byKey(const Key('foreign_restore_result'));

  Future<void> submit(WidgetTester tester, String secret) async {
    await tester.enterText(secretField, secret);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
        of: secretDialog, matching: find.text('استعادة النسخة')));
    await tester.pumpAndSettle();
  }

  testWidgets('رمز خاطئ ثم صحيح: خطأ في مكانه، ثم التفعيل ورمز هذا الجهاز',
      (tester) async {
    answer = (s) => switch (s) {
          null => RestoreAttempt.needsRecoveryCode,
          'RIGHT' => RestoreAttempt.scheduled,
          _ => RestoreAttempt.wrongSecret,
        };
    await pump(tester);
    await restore(tester);
    expect(secretDialog, findsOneWidget);
    expect(find.textContaining('مفتاح التفعيل لا ينتقل'), findsOneWidget);

    await submit(tester, 'WRONG');
    expect(find.textContaining('رمز الاسترداد لا يفتح هذه النسخة'),
        findsOneWidget);

    await submit(tester, 'RIGHT');
    expect(secretDialog, findsNothing);
    expect(resultDialog, findsOneWidget);
    expect(find.textContaining('أغلق البرنامج وأعد تشغيله'), findsOneWidget);
    expect(find.textContaining('مفتاحاً جديداً لهذا الجهاز'), findsOneWidget);
    expect(secrets, [null, 'WRONG', 'RIGHT']);
    expect(repo.safetyBackups, 1, reason: 'نسخة أمانٍ واحدة قبل المحاولات');
  });

  testWidgets('الإلغاء لا يجدول شيئاً ولا يقول إن شيئاً فشل', (tester) async {
    answer = (_) => RestoreAttempt.needsRecoveryCode;
    await pump(tester);
    await restore(tester);
    await tester.tap(
        find.descendant(of: secretDialog, matching: find.text('إلغاء')));
    await tester.pumpAndSettle();
    expect(secretDialog, findsNothing);
    expect(resultDialog, findsNothing);
    expect(find.textContaining('فشل تجهيز'), findsNothing);
    expect(secrets, [null]);
  });

  testWidgets('كل رفضٍ يقول سببه وأن البيانات لم تتغير', (tester) async {
    for (final (result, text) in [
      (RestoreAttempt.noKeyInfo, '.keyinfo.json'),
      (RestoreAttempt.deviceBound, 'ولا تُستعاد إلا عليه'),
      (RestoreAttempt.newerVersion, 'حدّث البرنامج'),
      (RestoreAttempt.damaged, 'ملف النسخة تالف'),
    ]) {
      answer = (_) => result;
      await pump(tester);
      await restore(tester);
      expect(secretDialog, findsNothing, reason: '$result');
      expect(
          find.descendant(of: resultDialog, matching: find.textContaining(text)),
          findsOneWidget,
          reason: '$result');
      expect(find.text('البيانات الحالية لم تتغيّر.'), findsOneWidget);
      await tester.tap(find.text('حسناً'));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('نسخة هذا الجهاز: لا سؤال ولا حوار', (tester) async {
    answer = (_) => fail('must not be asked');
    repo.opensHere = true;
    await pump(tester);
    await restore(tester);
    expect(secretDialog, findsNothing);
    expect(resultDialog, findsNothing);
    expect(find.text('تم تجهيز الاستعادة. أغلق البرنامج وأعد تشغيله لتطبيقها.'),
        findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 6));
  });

  group('رمز الاسترداد بجانب النسخ', () {
    final tile = find.byKey(const Key('recovery_code_tile'));
    final codeDialog = find.byKey(const Key('dbenc_code_dialog'));

    testWidgets('بعد نسخةٍ يدوية يُعرض الرمز غير المحفوظ، ويُؤكَّد مرة واحدة',
        (tester) async {
      actions.code = 'AAAA-BBBB';
      await pump(tester);
      expect(tile, findsOneWidget);
      await tester.tap(find.widgetWithText(ElevatedButton, 'نسخ'));
      await tester.pumpAndSettle();
      expect(codeDialog, findsOneWidget);
      expect(find.text('AAAA-BBBB'), findsOneWidget);
      await tester.tap(find.byKey(const Key('dbenc_code_saved')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('dbenc_code_done')));
      await tester.pumpAndSettle(const Duration(seconds: 6));
      expect(actions.code, isNull);
      expect(actions.audits, ['db_recovery_code_acknowledged']);
      expect(tile, findsNothing);
    });

    testWidgets('غير المدير يُنبَّه ولا يرى الرمز', (tester) async {
      actions.code = 'AAAA-BBBB';
      await pump(tester, admin: false);
      expect(find.textContaining('اطلب من مدير النظام'), findsOneWidget);
      expect(find.text('عرض الرمز'), findsNothing);
      await tester.tap(find.widgetWithText(ElevatedButton, 'نسخ'));
      await tester.pumpAndSettle(const Duration(seconds: 6));
      expect(codeDialog, findsNothing);
      expect(actions.code, isNotNull);
    });

    testWidgets('مفتاحٌ مشتقٌّ من الجهاز: تحذير؛ والمحفوظ: لا شيء',
        (tester) async {
      actions.state = DbEncryptionState.legacy;
      await pump(tester);
      expect(find.textContaining('ولا تُستعاد إلا عليه'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      actions.state = DbEncryptionState.migrated;
      await pump(tester);
      expect(tile, findsNothing);
    });
  });
}
