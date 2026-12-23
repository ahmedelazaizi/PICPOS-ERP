import 'package:shelf/shelf.dart';

import 'api_errors.dart';

Response salesPaymentRejection(String code, {bool supplier = false}) {
  final what = supplier ? 'السداد' : 'التحصيل';
  final message = code == 'PAYMENT_NOT_POSITIVE'
      ? 'يجب أن يكون مبلغ $what أكبر من صفر.'
      : 'مبلغ $what يتجاوز المتبقي على الفاتورة.';
  return ApiErrors.fail(
    StateError(message),
    '',
    statusCode: 422,
    code: code,
  );
}

Response? salesPaymentRejectionFor(Object error, {bool supplier = false}) {
  final text = error.toString();
  if (text.contains('PAYMENT_EXCEEDS_REMAINING')) {
    return salesPaymentRejection('PAYMENT_EXCEEDS_REMAINING',
        supplier: supplier);
  }
  if (text.contains('PAYMENT_NOT_POSITIVE')) {
    return salesPaymentRejection('PAYMENT_NOT_POSITIVE', supplier: supplier);
  }
  return null;
}
