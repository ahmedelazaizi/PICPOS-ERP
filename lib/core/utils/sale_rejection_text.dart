/// رمزُ رفض البيع النقدي الناقص (يبدأ رسالةَ الفشل ليُميِّزه المستدعون).
const String kCustomerRequiredForCreditCode = 'customer_required_for_credit';

/// [error] كما يُعرض للمستخدم: بلا رمز الرفض الآلي الذي يسبق نصَّه.
String saleRejectionText(String error) =>
    error.replaceAll('$kCustomerRequiredForCreditCode — ', '');
