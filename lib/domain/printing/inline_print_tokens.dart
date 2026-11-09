final inlinePrintTokenPattern = RegExp(r'\{([a-zA-Z_][a-zA-Z0-9_]*)\}');

/// البديل غير المعروف يبقى مقروءاً ولا يُنفَّذ كتعبير.
String substitutePrintTokens(String text, Map<String, String> values) =>
    text.replaceAllMapped(inlinePrintTokenPattern, (match) {
      final replacement = values[match[1]];
      return replacement == null || replacement.isEmpty
          ? match[0]!
          : replacement;
    });
