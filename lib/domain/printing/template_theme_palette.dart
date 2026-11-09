/// ألوانُ الثيم المنتقاة — ثمانيةٌ داكنةٌ يُقرأ فوقها النصُّ الأبيض.
///
/// المفتاحُ عربيٌّ يمرّ على `tr()` عند العرض.
const List<({String name, String hex})> kThemePalette = [
  (name: 'تركوازي', hex: '#0F766E'),
  (name: 'كحلي', hex: '#1E3A5F'),
  (name: 'أزرق ملكي', hex: '#1D4ED8'),
  (name: 'أخضر', hex: '#15803D'),
  (name: 'عنّابي', hex: '#9F1239'),
  (name: 'برتقالي', hex: '#C2410C'),
  (name: 'بنفسجي', hex: '#6D28D9'),
  (name: 'فحمي', hex: '#1F2937'),
];

/// الورقُ الحراريُّ: يطبع الألوانَ الصلبةَ كتلاً سوداء، فله خيارُ التدرّج الرمادي.
bool isThermalPaperLabel(String paper) => paper == '80mm' || paper == '58mm';
