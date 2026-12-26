// غلافُ أيّ أمرِ طاولةٍ على الرئيسي: معاملةٌ واحدة، ومفتاحُ تكرار، وأخطاءُ
// السلك. تشترك فيه أوامرُ الطاولة والدفع والمطبخ.
import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/logging/diagnostic_logger.dart';
import '../../data/database/database.dart';
import '../table_session_service.dart' show TableTransitionException;
import 'table_locks.dart';
import 'table_wire.dart';

class TableCommandRunner {
  TableCommandRunner(this._db, {this.onCommitted});

  final AppDatabase _db;

  /// يُنادى بعد التزامِ أمرٍ نُفِّذ فعلاً (لا بعد إعادةِ نتيجةٍ مخزَّنة) لبثّ
  /// الجداول. فشلُه لا يُفشل أمراً التزم.
  final void Function(List<String> tables)? onCommitted;

  /// ينفّذ [body] مرّةً واحدةً لكلّ `command.idempotencyKey` ويخزّن نتيجتَه في
  /// `processed_messages` داخل المعاملة نفسِها. المفتاحُ نفسُه بالأمر نفسِه يعيد
  /// المخزَّن، وبأمرٍ آخر `idempotency_key_reused`. أمرٌ فشل لا يُخزَّن فتصحّ
  /// إعادتُه بمفتاحه.
  Future<Map<String, dynamic>> run(
    TableCommand command,
    Future<Map<String, dynamic>> Function() body,
  ) async {
    var executed = false;
    final Map<String, dynamic> result;
    try {
      result = await _db.transaction(() async {
        final stored = await _claim(command);
        if (stored != null) return stored;
        final fresh = await body();
        await _store(command, fresh);
        executed = true;
        return fresh;
      });
    } catch (e, stack) {
      Error.throwWithStackTrace(await _toApiException(command, e), stack);
    }
    if (executed) {
      try {
        onCommitted?.call(kTableNetTables);
      } catch (e) {
        await DiagnosticLogger.log(
            'TABLE-CMD', '${command.actionType}: broadcast failed: $e');
      }
    }
    return result;
  }

  /// يستبدل نتيجةً التزمت بما عُرف بعدها (نتيجةُ الطباعة)، فتعيدها إعادةُ
  /// المفتاح. فشلُه لا يُفشل أمراً التزم.
  Future<void> amend(TableCommand command, Map<String, dynamic> result) async {
    try {
      await _store(command, result);
    } catch (e) {
      await DiagnosticLogger.log(
          'TABLE-CMD', '${command.actionType}: result not amended: $e');
    }
  }

  Future<void> _store(TableCommand command, Map<String, dynamic> result) =>
      (_db.update(_db.processedMessages)
            ..where((p) => p.idempotencyKey.equals(command.idempotencyKey)))
          .write(ProcessedMessagesCompanion(
        responsePayload: Value(jsonEncode(
            {'fingerprint': command.fingerprint, 'result': result})),
      ));

  /// يحجز المفتاحَ بإدراج صفِّه، أو يعيد النتيجةَ المخزَّنة.
  ///
  /// الإدراجُ قبل العمل لا بعده: أمران متزامنان بالمفتاح نفسِه يتسلسلان عليه،
  /// فينتظر الثاني التزامَ الأوّل ثم يقرأ نتيجتَه بدل أن يصطدم بحارس الحالة.
  /// والقراءةُ قبله لازمةٌ لخادمٍ قديمٍ وُلد جدولُه بلا مفتاحٍ أساسيّ (اقرأ
  /// `ApiHandlerBase.checkIdempotency`).
  Future<Map<String, dynamic>?> _claim(TableCommand command) async {
    Future<ProcessedMessageItem?> existing() =>
        (_db.select(_db.processedMessages)
              ..where((p) => p.idempotencyKey.equals(command.idempotencyKey))
              ..limit(1))
            .getSingleOrNull();

    var row = await existing();
    if (row == null) {
      final claimed =
          await _db.into(_db.processedMessages).insertReturningOrNull(
                ProcessedMessagesCompanion.insert(
                  idempotencyKey: command.idempotencyKey,
                  responsePayload: '{}',
                  actionType: Value(command.actionType),
                ),
                onConflict: DoNothing(target: []),
              );
      if (claimed != null) return null;
      row = await existing();
    }
    final payload = row == null
        ? const <String, dynamic>{}
        : jsonDecode(row.responsePayload) as Map<String, dynamic>;
    if (payload['fingerprint'] != command.fingerprint) {
      throw TableApiException(TableErrorCode.idempotencyKeyReused);
    }
    return Map<String, dynamic>.from(payload['result'] as Map);
  }

  Future<TableApiException> _toApiException(
      TableCommand command, Object error) async {
    if (error is TableApiException) return error;
    if (error is TableTransitionException) {
      return TableApiException(TableErrorCode.transitionRejected,
          serverMessage: error.message);
    }
    if (isTableLockConflict(error)) {
      return TableApiException(TableErrorCode.busy);
    }
    await DiagnosticLogger.log(
        'TABLE-CMD', '${command.actionType} failed: $error');
    return TableApiException(TableErrorCode.internal);
  }
}
