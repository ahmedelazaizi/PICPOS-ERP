final inlinePrintTokenPattern = RegExp(r'\{([a-zA-Z_][a-zA-Z0-9_]*)\}');

/// رموزٌ **معروفةٌ** قد تكون فارغةً بحقّ على مستندٍ بعينه: عميلٌ بلا رقمٍ
/// ضريبيّ، وفاتورةُ بيعٍ ليست مرتجعاً، ومستندٌ بلا أسطر ضريبة.
///
/// فارغُها يُمحى من النصّ الحرّ ولا يُترك `{customer_tax_number}` حرفيّاً على
/// الورق. أمّا الرمزُ المجهول — أو المعروفُ القديمُ الفارغ — فيبقى كما هو
/// ليُرى الخطأ الإملائيّ.
const kOptionalInlinePrintTokens = <String>{
  'customer_tax_number',
  'original_invoice_number',
  'tax_breakdown',
  'amount_in_words',
  'total_in_words',
  'items_count',
  'total_quantity',
};

/// البديل غير المعروف يبقى مقروءاً ولا يُنفَّذ كتعبير.
String substitutePrintTokens(String text, Map<String, String> values) =>
    text.replaceAllMapped(inlinePrintTokenPattern, (match) {
      final key = match[1]!;
      final replacement = values[key];
      if (replacement == null) return match[0]!;
      if (replacement.isEmpty) {
        return kOptionalInlinePrintTokens.contains(key) ? '' : match[0]!;
      }
      return replacement;
    });