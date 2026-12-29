import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../core/i18n/tr.dart';
import '../../services/deployment/reconcile_db_read_log.dart';
import '../../services/deployment/reconcile_result.dart';
import '../../services/maintenance/postgres_tools.dart';
import '../screens/fatal_setup_error_screen.dart';

/// ن2: شاشة قاعدة رفض البرنامج فتحها وسببه معروف. لا زر إعادة إعداد فيها:
/// البيانات سليمة، ولا أمر يُنفَّذ على قاعدة لم تُفتح. `null` = عطل آخر.
FatalSetupErrorApp? databaseOpenFailureApp(Object error,
    {required bool isPostgres}) {
  final result = databaseNotOpened(error);
  if (result == null) return null;
  return FatalSetupErrorApp(
    result: result,
    action: isPostgres && result.kind == ReconcileFatalKind.upgradeBackupFailed
        ? const PostgresToolsFolderButton()
        : null,
  );
}

/// ن6: مجلد أدوات PostgreSQL حين لا يجدها البرنامج وحده.
class PostgresToolsFolderButton extends StatefulWidget {
  const PostgresToolsFolderButton({super.key, this.pick});

  /// للاختبار؛ الافتراضي نافذة اختيار المجلد.
  final Future<String?> Function()? pick;

  @override
  State<PostgresToolsFolderButton> createState() =>
      _PostgresToolsFolderButtonState();
}

class _PostgresToolsFolderButtonState extends State<PostgresToolsFolderButton> {
  String? _answer;

  Future<void> _choose() async {
    final folder = await (widget.pick ??
        () => FilePicker.getDirectoryPath(
            dialogTitle: tr('مجلد أدوات PostgreSQL')))();
    if (folder == null) return;
    final saved = await choosePostgresToolsFolder(folder);
    if (!mounted) return;
    setState(() => _answer = saved
        ? tr('حُفظ المجلد. أغلق البرنامج وافتحه لتؤخذ النسخة.')
        : tr('لا يوجد pg_dump وpg_restore في هذا المجلد. اختر مجلد bin في تثبيت PostgreSQL.'));
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton(
            onPressed: _choose,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(tr('تحديد مجلد أدوات PostgreSQL')),
            ),
          ),
          if (_answer case final answer?) ...[
            const SizedBox(height: 8),
            Text(answer, textAlign: TextAlign.center),
          ],
        ],
      );
}
