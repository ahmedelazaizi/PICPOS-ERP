part of 'opex_picpos_screen.dart';

Map<String, (String, Color)> get _periodLabels => <String, (String, Color)>{
  'monthly': (tr('شهري'), AppColors.primary),
  'weekly': (tr('أسبوعي'), _blue),
  'daily': (tr('يومي'), _ok),
  'one_time': (tr('لمرة واحدة'), _purple),
};
