// NUM-R6 — القاعدة الوحيدة لرقم الفاتورة المخزَّن على الخادم لبيعٍ قادمٍ من
// جهاز عميل. يستعملها **الجهاز** (ليطبع الرقم الذي سيُخزَّنه الخادم) و**الخادم**
// (ليخزّنه) — فالمطبوع = المخزَّن بالبناء، لا بالمطابقة اللاحقة.
//
// قبل هذا كان الجهاز يطبع `POS-1` والخادم يخزّن `<BRANCH>-POS-1` (أو
// `CLTCL-POS-1` بلا رمز فرع) فيختلف رقم الإيصال المطبوع عن رقم القيد/التقرير.
//
// التصادم الحقيقي (جهازان من الفرع نفسه أصدرا الرقم نفسه) يبقى تتولاّه
// `resolveServerInvoiceNumber` بإعادة ترقيمٍ مسجَّلةٍ ومُعادةٍ في الاستجابة
// (`invoiceNumberReassignedFrom`) — الحالة الوحيدة التي يختلف فيها المطبوع.

/// الرقم كما سيخزّنه الخادم لبيع عميل. [branchCode] رمز الفرع (إن وُجد)،
/// [ipSuffix] لاحقة الجهاز (تسقط إلى `CLT<suffix>-` بلا رمز فرع).
String stampClientInvoiceNumber(
  String clientNumber, {
  String? branchCode,
  String? ipSuffix,
  int? terminalId,
}) {
  if (branchCode != null && branchCode.isNotEmpty) {
    final terminalPrefix = terminalId == null
        ? '$branchCode-'
        : '$branchCode-T$terminalId-';
    return clientNumber.startsWith(terminalPrefix)
        ? clientNumber
        : '$terminalPrefix$clientNumber';
  }
  return clientNumber.startsWith('CLT')
      ? clientNumber
      : 'CLT${ipSuffix ?? '00'}-$clientNumber';
}
