/// قرارُ الطباعة المرئيّ للمستخدم: متى يُبدَّل قالبٌ أو يُقسَّم على ورقات.
///
/// ── لماذا ───────────────────────────────────────────────────────────────
/// قرارُ «القالبُ المربوط لا يوافق الورقة» كان يُكتب في سجلّ التشخيص وحدَه،
/// فيرى المالكُ ورقةً بقالبٍ غيرِ الذي ربطه ولا يعرف السبب. الخدمةُ هنا تُصدر
/// [PrintDecisionNote] بنصٍّ عربيٍّ جاهز؛ والواجهةُ تسمعه وتعرضه toast/snackbar
/// غيرَ حاجب.
///
/// ── أين تستمع الواجهة (متابعةٌ لطبقة العرض) ────────────────────────────────
/// عند كلِّ نقطةِ طباعةٍ تعرض خطأَ القالب اليوم:
///  * `pos/screens/pos_main_operations.dart`
///  * `pos_picpos/screens/picpos_pos_invoice_actions.dart`
///  * `sales_invoices_picpos/screens/sales_invoice_dialogs.dart` و
///    `sales_invoice_actions.dart`
/// تُقرأ [PrintDecisions.last] بعد عودة `await print…` مباشرةً (أو يُشترك في
/// [PrintDecisions.stream])، فإن لم تكن `null` ظهرت رسالتُها ثم
/// [PrintDecisions.clear]. و[PrintDecisions.last] يُصفَّر عند بدء كلِّ طباعةٍ
/// فلا تظهر رسالةُ طباعةٍ سابقة.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/i18n/tr.dart';

/// نوعُ القرار.
enum PrintDecisionKind {
  /// قالبُ لفّةٍ من السلسلة الافتراضيّة (لا رابطةَ صريحة) أُبدل بقالب A4.
  swappedForSheet,

  /// رابطةٌ صريحةٌ: بقي قالبُ المستخدم كما هو وقُسِّم على ورقات.
  paginatedBound,

  /// قالبٌ افتراضيٌّ لا بديلَ A4 له: بقي وقُسِّم على ورقات.
  paginatedFallback,
}

/// ملاحظةُ قرارٍ واحد — غيرُ قابلةٍ للتغيّر.
@immutable
class PrintDecisionNote {
  const PrintDecisionNote({
    required this.kind,
    required this.boundTemplateName,
    required this.usedTemplateName,
    required this.explicitBinding,
    required this.target,
    required this.message,
  });

  /// يبني الملاحظةَ مع نصِّها العربيّ (ويُترجم بـ`tr`).
  factory PrintDecisionNote.of({
    required PrintDecisionKind kind,
    required String boundTemplateName,
    required String usedTemplateName,
    required bool explicitBinding,
    required String target,
  }) {
    final args = {'bound': boundTemplateName, 'used': usedTemplateName};
    final text = switch (kind) {
      PrintDecisionKind.swappedForSheet => tr(
        'طُبع القالب «{used}» بدل «{bound}» لأن الطابعة ورقها A4 ولا رابطة صريحة لهذا المستند',
        args,
      ),
      PrintDecisionKind.paginatedBound => tr(
        'طُبع القالب المربوط «{bound}» كما ربطته (ويُقسّم على عدة ورقات إن طال) مع أن الطابعة ورقها A4',
        args,
      ),
      PrintDecisionKind.paginatedFallback => tr(
        'قُسّم القالب «{bound}» على عدة ورقات لأن الطابعة ورقها A4 ولا يوجد قالب A4 بديل',
        args,
      ),
    };
    return PrintDecisionNote(
      kind: kind,
      boundTemplateName: boundTemplateName,
      usedTemplateName: usedTemplateName,
      explicitBinding: explicitBinding,
      target: target,
      message: text,
    );
  }

  final PrintDecisionKind kind;

  /// القالبُ الذي حسمته السلسلة (المربوط أو الافتراضيّ).
  final String boundTemplateName;

  /// القالبُ الذي طُبع فعلاً.
  final String usedTemplateName;

  /// هل جاء القالبُ من رابطةٍ صريحةٍ صنعها المستخدم؟
  final bool explicitBinding;

  /// وصفُ وجهةِ الطباعة (للسجلّ).
  final String target;

  /// رسالةٌ عربيّةٌ قصيرةٌ جاهزةٌ للعرض.
  final String message;

  @override
  String toString() => 'PrintDecisionNote($kind: $message)';
}

/// نقطةُ الإصدار الوحيدة — ساكنةٌ كباقي خدمات الطباعة.
abstract final class PrintDecisions {
  static final ValueNotifier<PrintDecisionNote?> _last = ValueNotifier(null);
  static final StreamController<PrintDecisionNote> _stream =
      StreamController<PrintDecisionNote>.broadcast();

  /// آخرُ قرارٍ في الطباعة الجارية/الأخيرة، أو `null` إن لم يقع شيء.
  static ValueListenable<PrintDecisionNote?> get lastPrintDecision => _last;

  /// الاسمُ المختصر.
  static PrintDecisionNote? get last => _last.value;

  /// كلُّ قرارٍ عند وقوعه.
  static Stream<PrintDecisionNote> get stream => _stream.stream;

  static void publish(PrintDecisionNote note) {
    _last.value = note;
    if (!_stream.isClosed) _stream.add(note);
  }

  /// يُنادى عند بدء كلِّ طباعة وبعد أن تعرض الواجهةُ الرسالة.
  static void clear() => _last.value = null;
}
