import 'dart:async';

// ignore: experimental_member_use
import 'package:drift/remote.dart' show DriftRemoteException;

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
      cause is PgSchemaParityException) {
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
    _ => null,
  };
  if (kind == null) return null;
  return ReconcileInconsistent(
    kind: kind,
    reasonAr: '$error',
    reasonCode: ReconcileReasonCode.dbReadError,
    dbMode: NetworkService.instance.mode,
    details: ['$error'],
  );
}

/// تشخيصُ فشلِ قراءة `network_mode` من قاعدة البيانات داخل المصالحة.
/// تشخيصٌ فقط: لا يغيّر النتيجةَ التي تُرجعها `reconcileWithDb`.
void logReconcileDbReadFailure(Object e, StackTrace st) {
  unawaited(DiagnosticLogger.log(
    'RECONCILE-FAIL',
    'DB_READ_ERROR: key=network_mode; ${describeFailureForLog(e, st)}',
  ));
}
