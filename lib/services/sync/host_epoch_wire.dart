// خ-1: ما يتفق عليه الرئيسي والجهاز عن هوية بيانات الرئيسي. بلا `dart:io`، لأن
// جانب الجهاز يُبنى للويب أيضاً.

/// هوية بيانات الرئيسي في جدول الإعدادات عنده (`HostDataEpoch`).
const String kHostDataEpochSettingKey = 'host_data_epoch_v1';

/// الهوية التي يعرفها هذا الجهاز لرئيسيّه.
const String kKnownHostEpochSettingKey = 'host_data_epoch_known';

/// هوية جديدة ظهرت وتنتظر موافقة المدير على هذا الجهاز.
const String kPendingHostEpochSettingKey = 'host_data_epoch_pending';

/// ترويسة يرسل بها الجهاز الهوية التي يعرفها مع كل طلب.
const String kHostEpochHeader = 'x-host-data-epoch';

/// رمز ردّ الرئيسي حين لا تطابق الترويسة هويته (HTTP 425): الطلب لم يُنفَّذ،
/// و425 عند الجهاز عطل عابر لا رفض، فيبقى المستند في الصادر.
const String kHostDataRestoredCode = 'host_data_restored';
const int kHostDataRestoredStatus = 425;

/// مسار يسأل به الجهاز: أيّ ما أرسلتُه موجود عندك؟
const String kHostEpochReviewPath = '/api/sync/epoch-review';
