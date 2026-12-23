part of 'e_invoicing_picpos_screen.dart';

/// يقرأ `taxTotals` من الحِمل — ويعيد فارغاً حين لا حِملَ أو حين يخالف الشكل.
///
/// ⚠️ لا يُرمى الاستثناءُ للأعلى: الحِملُ نصٌّ حرٌّ كتبه مسارُ إرسالٍ آخر،
/// وانهيارُ الشاشة لأنّ مستنداً واحداً حمل JSON معطوباً ثمنٌ غيرُ مقبول.
List<_TaxLine> _taxesOf(String? rawRequest) {
  if (rawRequest == null || rawRequest.trim().isEmpty) return const [];
  try {
    final decoded = jsonDecode(rawRequest);
    if (decoded is! Map) return const [];
    final totals = decoded['taxTotals'];
    if (totals is! List) return const [];
    return [
      for (final t in totals)
        if (t is Map)
          (
            code: '${t['taxType'] ?? '—'}',
            amount: (t['amount'] as num?)?.toDouble() ?? 0,
          ),
    ];
  } catch (_) {
    return const [];
  }
}
