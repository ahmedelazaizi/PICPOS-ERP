import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:picpos_erp/core/design_system/type_scale.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../core/utils/technical_input.dart';

/// A text field for technical values (server address, link id, secret key).
///
/// Inside a right-to-left screen an ordinary field lets the bidi algorithm
/// reorder an English address, so a typed `https://a.b:8443` is stored
/// scrambled. This field is always left-to-right and left-aligned, cleans the
/// value on typing and on paste, offers paste/copy buttons, and — for a
/// [secret] — hides the value behind a reveal toggle. The label stays Arabic.
class TechnicalTextField extends StatefulWidget {
  const TechnicalTextField({
    super.key,
    required this.controller,
    required this.label,
    this.secret = false,
    this.errorText,
    this.helperText,
    this.onChanged,
  });

  final TextEditingController controller;
  final String label;

  /// A secret is hidden until the user presses the reveal button, and its copy
  /// button works only while it is revealed.
  final bool secret;
  final String? errorText;
  final String? helperText;
  final ValueChanged<String>? onChanged;

  @override
  State<TechnicalTextField> createState() => _TechnicalTextFieldState();
}

class _TechnicalTextFieldState extends State<TechnicalTextField> {
  bool _revealed = false;

  bool get _hidden => widget.secret && !_revealed;

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = sanitizeTechnicalInput(data?.text ?? '');
    if (!mounted || text.isEmpty) return;
    widget.controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    widget.onChanged?.call(text);
  }

  Future<void> _copy() async {
    final text = widget.controller.text;
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: TextField(
      controller: widget.controller,
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.left,
      obscureText: _hidden,
      autocorrect: false,
      enableSuggestions: false,
      enableIMEPersonalizedLearning: false,
      textCapitalization: TextCapitalization.none,
      keyboardType: TextInputType.visiblePassword,
      inputFormatters: [
        TextInputFormatter.withFunction((oldValue, newValue) {
          final clean = sanitizeTechnicalInput(newValue.text);
          if (clean == newValue.text) return newValue;
          final cursor = sanitizeTechnicalInput(
            newValue.text.substring(
              0,
              newValue.selection.baseOffset.clamp(0, newValue.text.length),
            ),
          ).length;
          return TextEditingValue(
            text: clean,
            selection: TextSelection.collapsed(offset: cursor),
          );
        }),
      ],
      style: const TextStyle(fontFamily: 'monospace'),
      onChanged: widget.onChanged,
      decoration: InputDecoration(
        labelText: widget.label,
        errorText: widget.errorText,
        helperText: widget.helperText,
        errorMaxLines: 3,
        suffixIcon: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.secret)
              IconButton(
                key: const Key('technical_field_reveal'),
                tooltip: _revealed ? tr('إخفاء') : tr('إظهار'),
                icon: Icon(
                  _revealed ? Icons.visibility_off : Icons.visibility,
                  size: IconScale.action,
                ),
                onPressed: () => setState(() => _revealed = !_revealed),
              ),
            IconButton(
              key: const Key('technical_field_paste'),
              tooltip: tr('لصق'),
              icon: const Icon(Icons.content_paste, size: IconScale.action),
              onPressed: _paste,
            ),
            IconButton(
              key: const Key('technical_field_copy'),
              tooltip: tr('نسخ'),
              icon: const Icon(Icons.copy, size: IconScale.action),
              onPressed: _hidden ? null : _copy,
            ),
          ],
        ),
      ),
    ),
  );
}
