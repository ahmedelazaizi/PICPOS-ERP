// التقاطُ الباركود (keyboard wedge) من **أيّ حقلٍ** في نموذج الفاتورة.
//
// قرارُ المالك 8: «المسح الضوئي من أي حقل». القارئُ يكتب الحروفَ كلوحة مفاتيح
// بفاصلٍ زمنيٍّ مجهريٍّ بينها ثمّ Enter. والآليةُ نفسُها المستعملةُ في البيع
// السريع (`PosBarcodeInput`): `BarcodeBurstAssembler` — حدٌّ زمنيٌّ بين
// الأحرف (٨٠ms) وإنهاءٌ بـEnter/Tab، ويُوثَّق الباركودُ بمطابقةٍ **حرفيّةٍ**
// لصنفٍ معروف.
//
// ⚠️ **لا إفسادَ للكتابة العاديّة** — ثلاثةُ حرّاس:
//   ١) لا يعمل إلّا حين يتطابق الباركودُ المُلتقَط تماماً مع باركود صنفٍ
//      موجود ([onBarcode] تُرجع `false` لما سواه فيُترك Enter يأخذ مجراه).
//   ٢) البشريُّ لا يبلغ ٨٠ms بين حرفَين متتاليَين عادةً، فالكتابةُ العاديّةُ
//      لا تكوّن دفعةً أصلاً.
//   ٣) لا يتدخّل والتركيزُ على حقل البحث نفسِه (مساره القائمُ يعالج الباركود).
//
// وما كُتب من الحروف في الحقل الحاليّ قبل أن تُعرَف الدفعةُ **يُنزَع** من
// آخره ويُخطَر الحقلُ بقيمته الأصليّة (`onChanged`) فلا يبقى في كمّيّةٍ أو خصمٍ
// أو ملاحظةٍ أثرٌ للباركود.
//
// والقارئُ يكتب **حيث المؤشّر** لا في آخر النصّ دائماً. فمن ينادي [rewind]
// (نموذجُ الفاتورة) يُعاد حقلُه المركَّزُ إلى نصّه ومؤشّره وحالةِ «غير مكتوب»
// قبل أوّل حرفٍ من الدفعة، ولا يُنزَع بعدها من آخره.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:picpos_api_client/picpos_api_client.dart';

import 'picpos_line_number_field.dart';

/// يلتقط الباركودَ من أيّ حقل. يُنشأ ويُربَط ثمّ يُفكّ في `dispose`.
class PicPosScanCapture {
  PicPosScanCapture({
    required this.isActive,
    required this.ownsFocus,
    required this.onBarcode,
    BarcodeBurstAssembler? burst,
  }) : _burst = burst ?? BarcodeBurstAssembler();

  /// هل النموذجُ هو المسارُ الأعلى (لا حوارَ مفتوحٌ فوقه)؟
  final bool Function() isActive;

  /// هل التركيزُ على حقلٍ يعالج الباركودَ بنفسه (حقلُ البحث)؟
  final bool Function() ownsFocus;

  /// يُنادى بالباركود؛ يُرجع `true` إن أُضيف صنفٌ مطابق.
  final bool Function(String barcode) onBarcode;

  final BarcodeBurstAssembler _burst;
  Timer? _retry;
  bool _attached = false;
  Duration? _last;

  /// لقطةُ الحقل المركَّز قبل أوّل حرفٍ من الدفعة الجارية.
  void Function(String barcode)? _snapshot;
  bool _rewound = false;

  /// يُعيد الحقلَ المركَّز كما كان قبل المسح. يُنادى من داخل [onBarcode]
  /// **قبل** إضافة الصنف: الإضافةُ تنقل التركيزَ فيُثبَّت ما في الحقل.
  void rewind(String barcode) {
    _snapshot?.call(barcode);
    _rewound = true;
  }

  void attach() {
    if (_attached) return;
    _attached = true;
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  void detach() {
    if (!_attached) return;
    _attached = false;
    HardwareKeyboard.instance.removeHandler(_onKey);
    _retry?.cancel();
    _burst.reset();
  }

  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    if (!isActive() || ownsFocus()) {
      _burst.reset();
      return false;
    }
    final kb = HardwareKeyboard.instance;
    if (kb.isControlPressed || kb.isAltPressed || kb.isMetaPressed) {
      _burst.reset();
      return false;
    }
    final key = event.logicalKey;
    final isTerminator = key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.tab;
    // الحدُّ الزمنيُّ بين الأحرف: فجوةٌ ≥ idleGap تُسقط ما تجمّع (كتابةٌ
    // بشريّةٌ) ولا تُحسب دفعةً أبداً — حتى عند Enter.
    final last = _last;
    if (last != null && event.timeStamp - last >= _burst.idleGap) {
      _burst.reset();
      if (isTerminator) {
        _last = null;
        return false;
      }
    }
    if (!isTerminator) {
      final ch = event.character;
      if (ch == null || ch.isEmpty) return false;
      // أوّلُ حرف: لم يصل الحقلَ بعد (الحدثُ يسبق إدخالَ النصّ).
      if (!_burst.hasPendingCharacters) _snapshot = _snapshotFocusedField();
      _burst.feed(ch, event.timeStamp);
      _last = event.timeStamp;
      return false;
    }
    _last = null;
    final done = _burst.feed('\n', event.timeStamp);
    if (done.isEmpty) return false;
    final barcode = done.last;
    // أخطِر الحقلَ بقيمته الأصليّة قبل أن يعرف المنادي، ثمّ أضِف الصنف.
    _rewound = false;
    if (!onBarcode(barcode)) return false;
    if (!_rewound) _stripFromFocusedField(barcode);
    return true; // Enter/Tab استُهلك فلا يضغط زرّاً ولا يُرسل حقلاً.
  }

  /// ينزع [barcode] من آخر الحقل المركَّز. وإن لم تكن الحروفُ وصلت الحقلَ بعدُ
  /// (ترتيبُ الأحداث غيرُ مضمونٍ) تُعاد المحاولةُ مرّةً واحدةً بعد لحظة.
  void _stripFromFocusedField(String barcode) {
    if (_tryStrip(barcode)) return;
    _retry?.cancel();
    _retry = Timer(const Duration(milliseconds: 60), () => _tryStrip(barcode));
  }

  bool _tryStrip(String barcode) {
    final editable = _focusedEditable();
    if (editable == null) return true; // لا حقلَ مركَّزاً: لا شيءَ يُنزَع.
    final c = editable.widget.controller;
    final text = c.text;
    if (!text.endsWith(barcode)) return false;
    final rest = text.substring(0, text.length - barcode.length);
    c.value = TextEditingValue(
      text: rest,
      selection: TextSelection.collapsed(offset: rest.length),
    );
    editable.widget.onChanged?.call(rest);
    return true;
  }

  EditableTextState? _focusedEditable() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return null;
    return ctx.findAncestorStateOfType<EditableTextState>() ??
        (ctx is StatefulElement && ctx.state is EditableTextState
            ? ctx.state as EditableTextState
            : null);
  }

  /// لقطةُ الحقل المركَّز — `null` إن لم يكن التركيزُ على حقلِ نصّ.
  void Function(String barcode)? _snapshotFocusedField() {
    final editable = _focusedEditable();
    if (editable == null) return null;
    final before = editable.widget.controller.value;
    final restoreDirty = PicPosLineNumberField.holdDirtyOfFocused();

    void restore() {
      if (!editable.mounted || editable.widget.controller.value == before) {
        return;
      }
      editable.widget.controller.value = before;
      editable.widget.onChanged?.call(before.text);
      restoreDirty?.call();
    }

    return (barcode) {
      final complete = editable.widget.controller.text.contains(barcode);
      restore();
      if (complete) return;
      // ترتيبُ الأحداث غيرُ مضمون: حروفٌ لم تصل بعدُ تُنزَع بعد لحظة.
      _retry?.cancel();
      _retry = Timer(const Duration(milliseconds: 60), () {
        if (editable.mounted &&
            editable.widget.controller.text.contains(barcode)) {
          restore();
        }
      });
    };
  }
}
