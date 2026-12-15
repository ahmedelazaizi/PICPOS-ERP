import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:picpos_api_client/picpos_api_client.dart';

import '../l10n/strings.dart';

/// Re-groups a connection code in blocks of 4 while typing or pasting:
/// ignores case, spaces and dashes (pasted with or without them), keeps the
/// cursor where the user is. A wrong symbol is NOT dropped: it stays visible
/// so the decoder can say the code is wrong.
class ConnectionCodeFormatter extends TextInputFormatter {
  const ConnectionCodeFormatter();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final text = ConnectionCode.regroup(newValue.text);
    final end = newValue.selection.end.clamp(0, newValue.text.length);
    final before = ConnectionCode.normalize(newValue.text.substring(0, end)).length;
    final offset = before == 0 ? 0 : before + (before - 1) ~/ 4;
    return TextEditingValue(text: text, selection: TextSelection.collapsed(offset: offset.clamp(0, text.length)));
  }
}

/// The single "connection code" field of the pairing screen: always LTR,
/// accepts a paste, never suggests or auto-corrects (the code is a one-time
/// secret the keyboard must not learn).
class ConnectionCodeField extends StatelessWidget {
  const ConnectionCodeField({super.key, required this.controller, this.onSubmitted});
  final TextEditingController controller;
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    return TextField(
      key: const Key('onboarding.connectionCode'),
      controller: controller,
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.left,
      textCapitalization: TextCapitalization.characters,
      autocorrect: false,
      enableSuggestions: false,
      inputFormatters: const [ConnectionCodeFormatter()],
      onSubmitted: onSubmitted == null ? null : (_) => onSubmitted!(),
      decoration: InputDecoration(
        labelText: t('connectionCode'),
        helperText: t('connectionCodeHelp'),
        helperMaxLines: 3,
        hintText: 'XXXX-XXXX-XXXX-XXXX-…',
      ),
    );
  }
}