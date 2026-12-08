// مفاتيحُ إعدادِ عنوانِ مُصدِر فواتير ETA (مصر).
//
// الدليلُ الرسميّ يوجب على المُصدِر (النوع `B`) عنواناً منظَّماً: المحافظةُ
// والمدينةُ والشارعُ ورقمُ المبنى (+`branchId` الذي في `EInvoiceConfigs`).
// و`company_address` نصٌّ حرٌّ واحد، فلا يصلح. وبلا عمودٍ جديدٍ (قيدُ الدفعة أ)
// تُحفَظ هذه القيمُ مفاتيحَ في جدول الإعدادات القائم — بنمط مفاتيح الفوترة
// الأخرى (يكتبها مديرُ النظام محلّياً وتهبط بالمزامنة ولا تصعد عبر API).
//
// الاسمُ يُقرأ من `company_name` القائم. **لا واجهةَ لهذه المفاتيح بعد**
// (`lib/presentation` خارج الدفعة): غيابُها يُفشل البناءَ بوضوح
// (`issuer_address_incomplete`) ولا يُرسَل شيء.
library;

const String kEtaIssuerGovernateSettingKey = 'eta_issuer_governate';
const String kEtaIssuerRegionCitySettingKey = 'eta_issuer_region_city';
const String kEtaIssuerStreetSettingKey = 'eta_issuer_street';
const String kEtaIssuerBuildingNumberSettingKey = 'eta_issuer_building_number';
const String kEtaIssuerPostalCodeSettingKey = 'eta_issuer_postal_code';

/// كلُّ مفاتيح عنوان المُصدِر — تُسجَّل ضمن `kEInvoiceControlSettingKeys`.
const List<String> kEtaIssuerSettingKeys = <String>[
  kEtaIssuerGovernateSettingKey,
  kEtaIssuerRegionCitySettingKey,
  kEtaIssuerStreetSettingKey,
  kEtaIssuerBuildingNumberSettingKey,
  kEtaIssuerPostalCodeSettingKey,
];
