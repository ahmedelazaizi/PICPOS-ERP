import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:picpos_api_client/picpos_api_client.dart';

import '../l10n/strings.dart';

/// Re-groups an activation code in blocks of 4 while typing or pasting:
/// ignores case, spaces and dashes and reads Arabic/Persian digits as ASCII.
/// It never drops or replaces a wrong symbol (no auto-correction): the
/// canonical check refuses it when the user presses «ربط».
class ActivationCodeFormatter extends TextInputFormatter {
  const ActivationCodeFormatter();

  static String _flat(String text) =>
      normalizeCredential(text).replaceAll(RegExp(r'[\s-]'), '').toUpperCase();

  static String _group(String flat) => [
    for (var i = 0; i < flat.length; i += 4)
      flat.substring(i, i + 4 > flat.length ? flat.length : i + 4),
  ].join('-');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = _group(_flat(newValue.text));
    final end = newValue.selection.end.clamp(0, newValue.text.length);
    final before = _flat(newValue.text.substring(0, end)).length;
    final offset = before == 0 ? 0 : before + (before - 1) ~/ 4;
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: offset.clamp(0, text.length)),
    );
  }
}

/// The «رمز التفعيل» field of manual pairing: always LTR, accepts a paste,
/// never suggests or learns (the code is the phone's mobile password).
class ActivationCodeField extends StatelessWidget {
  const ActivationCodeField({super.key, required this.controller});
  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    return TextField(
      key: const Key('admin.activationCode'),
      controller: controller,
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.left,
      textCapitalization: TextCapitalization.characters,
      keyboardType: TextInputType.visiblePassword,
      autocorrect: false,
      enableSuggestions: false,
      inputFormatters: const [ActivationCodeFormatter()],
      decoration: InputDecoration(
        labelText: t('activationCode'),
        helperText: t('activationCodeHelp'),
        helperMaxLines: 3,
        hintText: 'XXXX-XXXX-XXXX-XXXX',
      ),
    );
  }
}
