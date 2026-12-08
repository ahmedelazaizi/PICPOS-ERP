// قراءةُ JSON وكتابتُه لمستندات ETA **بلا فقدان نصِّ الأرقام**.
//
// `jsonDecode` يحوّل `10.50` إلى `10.5` ويفقد النصَّ الأصليّ، والتسلسلُ
// القانونيّ يشترط أخذَ القيم «كما هي» (`0.0` لا تُنقَل `0`). فهذه قراءةٌ تُبقي
// كلَّ رقمٍ [EtaRawNumber] بنصّه الحرفيّ، وتُبقي ترتيبَ المفاتيح كما ورد.
//
// الشجرةُ: `Map<String, Object?>` (بترتيب الإدراج) · `List<Object?>` · `String`
// · `bool` · [EtaJsonNumber]. و`null` غيرُ مدعوم عمداً (لا وصفَ رسميَّ لتسلسله).
library;

import 'dart:convert';

import 'eta_decimal.dart';

/// قراءةُ/كتابةُ JSON بنصِّ أرقامٍ محفوظ.
abstract final class EtaJson {
  /// يقرأ [text] إلى شجرة.
  static Object? parse(String text) {
    final p = _Parser(text);
    try {
      p._skipWs();
      final v = p._value();
      p._skipWs();
      if (p._i != text.length) throw p._err('محتوًى زائدٌ بعد الجذر');
      return v;
    } on RangeError {
      throw p._err('نهايةٌ مبكّرة');
    }
  }

  /// يكتب الشجرةَ JSON مضغوطاً **بالنصِّ نفسِه الذي يُسلسَل**.
  static String encode(Object? value) {
    final b = StringBuffer();
    _write(b, value);
    return b.toString();
  }

  static void _write(StringBuffer b, Object? v) {
    if (v is Map) {
      b.write('{');
      var first = true;
      v.forEach((k, val) {
        if (!first) b.write(',');
        first = false;
        b..write(jsonEncode(k as String))..write(':');
        _write(b, val);
      });
      b.write('}');
    } else if (v is List) {
      b.write('[');
      for (var i = 0; i < v.length; i++) {
        if (i > 0) b.write(',');
        _write(b, v[i]);
      }
      b.write(']');
    } else if (v is String) {
      b.write(jsonEncode(v));
    } else if (v is EtaJsonNumber) {
      b.write(v.literal);
    } else if (v is bool) {
      b.write(v ? 'true' : 'false');
    } else {
      throw ArgumentError.value(
          v, 'value', 'نوعٌ غيرُ مدعومٍ في مستند ETA (استعمل EtaDecimal)');
    }
  }
}

class _Parser {
  _Parser(this._s);

  final String _s;
  int _i = 0;

  FormatException _err(String m) => FormatException(m, _s, _i);

  void _skipWs() {
    while (_i < _s.length) {
      final c = _s.codeUnitAt(_i);
      if (c == 0x20 || c == 0x0A || c == 0x0D || c == 0x09) {
        _i++;
      } else {
        break;
      }
    }
  }

  Object? _value() {
    if (_i >= _s.length) throw _err('نهايةٌ مبكّرة');
    final c = _s[_i];
    if (c == '{') return _object();
    if (c == '[') return _array();
    if (c == '"') return _string();
    if (_s.startsWith('true', _i)) {
      _i += 4;
      return true;
    }
    if (_s.startsWith('false', _i)) {
      _i += 5;
      return false;
    }
    if (_s.startsWith('null', _i)) throw _err('null غيرُ مدعوم');
    return _number();
  }

  Map<String, Object?> _object() {
    final out = <String, Object?>{};
    _i++; // {
    _skipWs();
    if (_s[_i] == '}') {
      _i++;
      return out;
    }
    while (true) {
      _skipWs();
      if (_i >= _s.length || _s[_i] != '"') throw _err('اسمُ حقلٍ متوقَّع');
      final k = _string();
      _skipWs();
      if (_i >= _s.length || _s[_i] != ':') throw _err('«:» متوقَّعة');
      _i++;
      _skipWs();
      out[k] = _value();
      _skipWs();
      if (_i >= _s.length) throw _err('نهايةٌ مبكّرة');
      if (_s[_i] == ',') {
        _i++;
        continue;
      }
      if (_s[_i] == '}') {
        _i++;
        return out;
      }
      throw _err('«,» أو «}» متوقَّعة');
    }
  }

  List<Object?> _array() {
    final out = <Object?>[];
    _i++; // [
    _skipWs();
    if (_s[_i] == ']') {
      _i++;
      return out;
    }
    while (true) {
      _skipWs();
      out.add(_value());
      _skipWs();
      if (_i >= _s.length) throw _err('نهايةٌ مبكّرة');
      if (_s[_i] == ',') {
        _i++;
        continue;
      }
      if (_s[_i] == ']') {
        _i++;
        return out;
      }
      throw _err('«,» أو «]» متوقَّعة');
    }
  }

  String _string() {
    _i++; // "
    final b = StringBuffer();
    while (true) {
      if (_i >= _s.length) throw _err('نصٌّ غيرُ مغلق');
      final c = _s[_i++];
      if (c == '"') return b.toString();
      if (c != r'\') {
        b.write(c);
        continue;
      }
      if (_i >= _s.length) throw _err('هروبٌ غيرُ مكتمل');
      final e = _s[_i++];
      switch (e) {
        case '"':
        case r'\':
        case '/':
          b.write(e);
        case 'b':
          b.write('\b');
        case 'f':
          b.write('\f');
        case 'n':
          b.write('\n');
        case 'r':
          b.write('\r');
        case 't':
          b.write('\t');
        case 'u':
          if (_i + 4 > _s.length) throw _err('\\u غيرُ مكتمل');
          final code = int.tryParse(_s.substring(_i, _i + 4), radix: 16);
          if (code == null) throw _err('\\u غيرُ صالح');
          b.writeCharCode(code);
          _i += 4;
        default:
          throw _err('هروبٌ غيرُ معروف');
      }
    }
  }

  EtaRawNumber _number() {
    final m = RegExp(r'-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?').matchAsPrefix(_s, _i);
    if (m == null) throw _err('قيمةٌ غيرُ معروفة');
    _i = m.end;
    return EtaRawNumber(m.group(0)!);
  }
}
