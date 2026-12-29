import 'dart:async';

// ignore: experimental_member_use
import 'package:drift/remote.dart' show DriftRemoteException;

import '../../core/i18n/tr.dart';
import '../../core/logging/diagnostic_logger.dart';
import '../../data/database/database.dart'
    show PgSchemaParityException, PreMigrationBackupFailedException;
import '../network_service.dart' show NetworkMode, NetworkService;
import '../security_service.dart' show DatabaseKeyUnavailableException;
import 'provisioning_applier.dart' show describeFailureForLog;
import 'reconcile_result.dart';

/// حكم `reconcileWithDb` حين تفشل أول قراءة. قاعدةٌ رفض البرنامجُ فتحَها لسببٍ
/// يعرفه ليست تالفة: يُرمى السببُ كما هو، ولـ`main` شاشتُه (ن2).
ReconcileInconsistent judgeDbReadFailure(Object e, StackTrace st) {
  logReconcileDbReadFailure(e, st);
  // قاعدة SQLite تُفتح في الخلفية، فيصل ما رماه الفتح مغلّفاً.
  var cause = e;
  while (cause is DriftRemoteException) {
    cause = cause.remoteCause;
  }
  if (cause is PreMigrationBackupFailedException ||
      cause is DatabaseKeyUnavailableException ||
      cause is PgSchemaParityException ||
      isPostgresInsufficientPrivilege(cause)) {
    Error.throwWithStackTrace(cause, st);
  }
  return const ReconcileInconsistent(
    reasonAr: 'تعذّر قراءة إعدادات النظام. قد تكون قاعدة البيانات تالفة. '
        'تواصل مع الدعم الفنى مع تصوير هذه الشاشة.',
    reasonCode: ReconcileReasonCode.dbReadError,
    dbMode: NetworkMode.standalone,
  );
}

/// ما تعرضه شاشة الإقلاع لقاعدة رفض البرنامج فتحها. `null` = عطل آخر.
ReconcileInconsistent? databaseNotOpened(Object error) {
  final kind = switch (error) {
    PreMigrationBackupFailedException() =>
      ReconcileFatalKind.upgradeBackupFailed,
    DatabaseKeyUnavailableException() => ReconcileFatalKind.databaseKeyMissing,
    // Its own screen, with the parity retry button.
    PgSchemaParityException() => null,
    _ when isPostgresInsufficientPrivilege(error) =>
      ReconcileFatalKind.databasePrivilegeMissing,
    _ => null,
  };
  if (kind == null) return null;
  final privilege = kind == ReconcileFatalKind.databasePrivilegeMissing;
  return ReconcileInconsistent(
    kind: kind,
    reasonAr: privilege
        ? tr('صلاحيات مستخدم PostgreSQL غير كافية (42501).')
        : '$error',
    reasonCode: ReconcileReasonCode.dbReadError,
    dbMode: NetworkService.instance.mode,
    details: ['$error'],
  );
}

/// True when [e] is PostgreSQL's `42501 insufficient_privilege`.
///
/// Matched on the SQLSTATE code and the server's message text rather than a
/// typed check, because the startup path sees this error in more than one
/// shape: raw `ServerException` from package:postgres when it escapes drift's
/// migration machinery, and drift-wrapped forms elsewhere. A typed catch would
/// silently miss whichever shape it wasn't written for.
///
/// Deliberately narrow: `42501` is emitted by PostgreSQL only for privilege
/// denial.
bool isPostgresInsufficientPrivilege(Object e) {
  final s = e.toString();
  return s.contains('42501') || s.contains('permission denied for schema');
}

/// تشخيصُ فشلِ قراءة `network_mode` من قاعدة البيانات داخل المصالحة.
/// تشخيصٌ فقط: لا يغيّر النتيجةَ التي تُرجعها `reconcileWithDb`.
void logReconcileDbReadFailure(Object e, StackTrace st) {
  unawaited(DiagnosticLogger.log(
    'RECONCILE-FAIL',
    'DB_READ_ERROR: key=network_mode; ${describeFailureForLog(e, st)}',
  ));
}
