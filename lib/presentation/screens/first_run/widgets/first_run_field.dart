// حقلٌ نصّيٌّ مرتبطٌ بقيمةٍ في المسودّة: يحتفظ بمتحكّمه ويتزامن عند تغيّر القيمة
// من الخارج (استئناف المسودّة) دون أن يقفز المؤشّر أثناء الكتابة.
//
// `errorText` اختياريٌّ: حين يكون غير فارغٍ يصير الحدُّ أحمرَ بسماكة 1.5 وتظهر
// الرسالةُ تحت الحقل بلون الخطأ مع دلالةٍ للقارئ الشاشيّ. وبلا `errorText`
// يبقى مظهرُ الحقل القديم كما هو حرفاً.
import 'dart:ui' show SemanticsValidationResult;

import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../picpos_shell/picpos_surface.dart';
import '../first_run_issue_fields.dart';

class FirstRunField extends StatefulWidget {
  const FirstRunField({
    super.key,
    required this.label,
    required this.value,
    this.onChanged,
    this.hint,
    this.readOnly = false,
    this.obscure = false,
    this.ltr = false,
    this.keyboardType,
    this.suffix,
    this.maxLength,
    this.textInputAction,
    this.errorText,
  });

  final String label;
  final String value;
  final ValueChanged<String>? onChanged;
  final String? hint;
  final bool readOnly;
  final bool obscure;

  /// حقولُ الأسماء التقنيّة (اسم الدخول · العنوان) تُكتَب LTR دائماً.
  final bool ltr;
  final TextInputType? keyboardType;
  final Widget? suffix;
  final int? maxLength;
  final TextInputAction? textInputAction;

  /// رسالةُ خطأ هذا الحقل تحته. `null` أو فارغةٌ ⇒ لا خطأ ويبقى المظهرُ القديم.
  final String? errorText;

  @override
  State<FirstRunField> createState() => _FirstRunFieldState();
}

class _FirstRunFieldState extends State<FirstRunField> {
  late final TextEditingController _c =
      TextEditingController(text: widget.value);

  @override
  void didUpdateWidget(FirstRunField old) {
    super.didUpdateWidget(old);
    if (widget.value != _c.text) {
      _c.value = TextEditingValue(
        text: widget.value,
        selection: TextSelection.collapsed(offset: widget.value.length),
      );
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // خطأٌ صريحٌ من الخطوة أوّلاً؛ وإلا خطأُ الإطار لهذا المفتاح (first_run_issue_fields).
    final errorText =
        widget.errorText ?? FirstRunFieldErrorScope.messageFor(context, widget.key);
    final hasError = (errorText ?? '').isNotEmpty;
    final hairline = BorderSide(color: context.picposHairline);
    OutlineInputBorder outline(BorderSide side) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(9),
          borderSide: side,
        );
    // حدُّ الخطأ: 1.5 عادةً و2 عند التركيز (كما في نموذج التصميم).
    final errorColor = context.picposIsDark ? AppColors.error : AppColors.errorDark;
    final idle = hasError ? const BorderSide(color: AppColors.error, width: 1.5) : hairline;

    final field = TextField(
      controller: _c,
      readOnly: widget.readOnly,
      obscureText: widget.obscure,
      maxLength: widget.maxLength,
      keyboardType: widget.keyboardType,
      textInputAction: widget.textInputAction,
      textDirection: widget.ltr ? TextDirection.ltr : null,
      onChanged: widget.onChanged,
      style: TextStyle(color: context.picposText, fontSize: 14),
      decoration: InputDecoration(
        isDense: true,
        counterText: '',
        hintText: widget.hint,
        suffixIcon: widget.suffix,
        filled: true,
        fillColor: context.picposField,
        border: outline(idle),
        enabledBorder: outline(idle),
        focusedBorder: hasError
            ? outline(BorderSide(color: errorColor, width: 2))
            : null,
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: context.picposSecondary,
          ),
        ),
        const SizedBox(height: 5),
        // aria-invalid: يُعلَن الحقلُ غيرَ صالحٍ. الغلافُ ثابتٌ في الحالتين كي لا
        // يُعاد بناءُ TextField (فيضيع التركيزُ) حين يظهر الخطأ أو يزول.
        Semantics(
          validationResult: hasError
              ? SemanticsValidationResult.invalid
              : SemanticsValidationResult.none,
          child: field,
        ),
        if (hasError)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Semantics(
              liveRegion: true,
              label: errorText,
              excludeSemantics: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(Icons.error_outline, size: 16, color: errorColor),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      errorText!,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        height: 1.5,
                        color: errorColor,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
