// سجلُّ أسئلة المساعد المحلّيّ (د-5) — فقط حين يكون مفتاحُ `assistant_log_enabled`
// فعّالاً (الافتراضيّ: مطفأ).
//
// * سطرُ JSON لكلّ سؤال: `{ts, screenId, dialect, mode, question, answerKind,
//   topCardId, confidence}`. لا أسماءَ مستخدمين ولا بياناتِ شركة.
// * ملفٌّ محلّيّ في مجلّد دعم التطبيق (`DataDir.support`) ويُقصّ إلى آخر
//   [maxLines] سطراً. **لا يُرسَل إلى أيّ مكان.**
// * أيُّ فشلٍ في الكتابة يُبتلَع: السجلُّ لا يُعطّل المساعد أبداً.
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:picpos_assistant/picpos_assistant.dart';

import '../../core/config/data_dir.dart';

/// نوعُ الجواب كما يُسجَّل.
enum AssistantAnswerKind {
  answer,
  unknown,
  outOfScope,
  needsPermission,

  /// «ربما تقصد» (بديلان بلا جواب): تعايَر به عتبات القرار لاحقاً.
  tentative,

  /// بطاقة محجوبة (م-ح-46): أُعيد نص الحياد؛ يُسجَّل معرّفها في `topCardId` ليُعرف
  /// ما يُسأل عنه ولم يُعتمد شرحه.
  withheld,
}

AssistantAnswerKind assistantAnswerKindOf(AssistantAnswer a) {
  if (a.withheldCardId != null) return AssistantAnswerKind.withheld;
  if (a.outOfScope) return AssistantAnswerKind.outOfScope;
  if (a.isUnknown) return AssistantAnswerKind.unknown;
  if (a.tentative) return AssistantAnswerKind.tentative;
  final m = a.missingPermission;
  if (m != null && m.isNotEmpty) return AssistantAnswerKind.needsPermission;
  return AssistantAnswerKind.answer;
}

/// سطرُ سجلٍّ واحد (نقيّ، للاختبار).
Map<String, Object?> buildAssistantLogEntry({
  required DateTime now,
  required String question,
  required AssistantContext context,
  required AssistantAnswer answer,
}) =>
    <String, Object?>{
      'ts': now.toUtc().toIso8601String(),
      'screenId': context.currentScreenId,
      'dialect': context.dialect.name,
      'mode': context.mode.name,
      'question': question,
      'answerKind': assistantAnswerKindOf(answer).name,
      'topCardId': answer.withheldCardId ??
          (answer.citations.isEmpty ? null : answer.citations.first.cardId),
      'confidence': answer.confidence,
      // البديل الذي اختاره المستخدم من «ربما تقصد» (إن وُجد): بيانات المعايرة.
      if (context.pinnedCardId != null) 'pinnedCardId': context.pinnedCardId,
    };

class AssistantQuestionLog {
  AssistantQuestionLog({
    Future<File> Function()? file,
    this.maxLines = 2000,
    this.trimEvery = 100,
  }) : _file = file ?? _defaultFile;

  /// اسمُ الملفّ داخل `<support>/assistant/`.
  static const String fileName = 'assistant_questions.jsonl';

  final Future<File> Function() _file;
  final int maxLines;

  /// يُفحَص القصُّ عند أوّل كتابةٍ ثمّ كلَّ [trimEvery] كتابة.
  final int trimEvery;
  int _sinceTrim = 1 << 30;

  static Future<File> _defaultFile() async {
    final dir = await DataDir.support();
    final folder = Directory(p.join(dir.path, 'assistant'));
    if (!folder.existsSync()) folder.createSync(recursive: true);
    return File(p.join(folder.path, fileName));
  }

  /// يضيف [entry] سطراً. لا يرمي أبداً.
  Future<void> append(Map<String, Object?> entry) async {
    try {
      final f = await _file();
      await f.writeAsString('${jsonEncode(entry)}\n',
          mode: FileMode.append, flush: true);
      if (++_sinceTrim >= trimEvery) {
        _sinceTrim = 0;
        await _trim(f);
      }
    } catch (_) {}
  }

  Future<void> _trim(File f) async {
    final lines = (await f.readAsLines()).where((l) => l.isNotEmpty).toList();
    if (lines.length <= maxLines) return;
    final keep = lines.sublist(lines.length - maxLines);
    await f.writeAsString('${keep.join('\n')}\n', flush: true);
  }
}
