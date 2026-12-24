// قراءةُ صيغة «الوقت القصير» من إعدادات ويندوز الإقليميّة.
// لا نعتمد `MediaQuery.alwaysUse24HourFormat`: محرّكُ ويندوز (Flutter 3.41.2)
// يقرأ «الوقت الطويل» (`LOCALE_STIMEFORMAT`) لا القصيرَ الذي تعرضه ساعةُ
// الجهاز، ولا يعيد قراءته حين يتغيّر؛ ولا يصل إلى الطباعة خارج شجرة الواجهة.
import 'dart:ffi';
import 'dart:io' show Platform;

import 'package:ffi/ffi.dart';

typedef _GetLocaleInfoExC = Int32 Function(
    Pointer<Utf16> locale, Uint32 type, Pointer<Utf16> data, Int32 length);
typedef _GetLocaleInfoExDart = int Function(
    Pointer<Utf16> locale, int type, Pointer<Utf16> data, int length);

const int _localeShortTime = 0x79; // LOCALE_SSHORTTIME
const int _bufferLength = 80;

_GetLocaleInfoExDart? _getLocaleInfoEx;

/// `h:mm tt` / `HH:mm` … كما في إعداد المستخدم الحاليّ، أو `null`.
String? readWindowsShortTimePattern() {
  if (!Platform.isWindows) return null;
  try {
    final read = _getLocaleInfoEx ??= DynamicLibrary.open('kernel32.dll')
        .lookupFunction<_GetLocaleInfoExC, _GetLocaleInfoExDart>(
            'GetLocaleInfoEx');
    final buffer = calloc<Uint16>(_bufferLength).cast<Utf16>();
    try {
      // `nullptr` = `LOCALE_NAME_USER_DEFAULT`، فيشمل تخصيصَ المستخدم.
      final written = read(nullptr, _localeShortTime, buffer, _bufferLength);
      return written > 1 ? buffer.toDartString(length: written - 1) : null;
    } finally {
      calloc.free(buffer);
    }
  } catch (_) {
    return null;
  }
}

/// ما تستعمله الواجهة: لا يتبع إعدادَ جهاز التطوير أثناء الاختبارات.
String? deviceShortTimePattern() =>
    Platform.environment.containsKey('FLUTTER_TEST')
        ? null
        : readWindowsShortTimePattern();
