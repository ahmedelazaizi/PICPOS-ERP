import 'package:flutter/painting.dart';

/// DEFECT-059: turns **emphasis** markers in catalog text into bold spans so
/// the raw asterisks never reach the screen. Unbalanced markers are dropped.
List<InlineSpan> boldMarkupSpans(String text) {
  final parts = text.split('**');
  return [
    for (var i = 0; i < parts.length; i++)
      if (parts[i].isNotEmpty)
        TextSpan(
          text: parts[i],
          style: i.isOdd ? const TextStyle(fontWeight: FontWeight.w800) : null,
        ),
  ];
}