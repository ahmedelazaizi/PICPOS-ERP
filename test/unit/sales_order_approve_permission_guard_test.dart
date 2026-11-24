// حارس صلاحية اعتماد طلب البيع على المضيف (قرار م-12، مخطط 201 §8).
//
// اليوم: `sales_edit` لأنّ `sales_orders_approve` غير معرَّف في
// `PermissionCodes` ولا البذرة. هذا الحارس:
//  • يثبّت أنّ ثابت lib يساوي الثابت المتوقَّع الوحيد في test/support؛
//  • يفشل عمداً إن عُرِّف الكود الجديد ولم يُبدَّل الثابتان (فلا تبقى الثغرة
//    مفتوحة بصمت)؛
//  • يثبّت أنّ معالج PUT يستعمل الثابت لا كوداً حرفياً منتشراً.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/services/api/data/api_sales_order_status.dart';

import '../support/sales_order_approve_permission.dart';

void main() {
  test('ثابت lib = الثابت المتوقَّع الوحيد', () {
    expect(kSalesOrderApprovePermission, kExpectedSalesOrderApprovePermission);
  });

  test('إن عُرِّف sales_orders_approve فيجب تبديل الثابتين إليه', () {
    final defined = PermissionCodes.masterList
        .any((m) => m['code'] == 'sales_orders_approve');
    if (defined) {
      expect(kExpectedSalesOrderApprovePermission, 'sales_orders_approve',
          reason: 'الكود صار معرَّفاً: بدّل ثابت test/support وثابت lib '
              '(api_sales_order_status.dart) وأضف اختبار 403 لمدير فرع/كاشير.');
    } else {
      expect(kExpectedSalesOrderApprovePermission, 'sales_edit');
    }
  });

  test('معالج PUT يمرّ على الثابت لا على كود حرفي', () {
    final src =
        File('lib/services/api/data/api_data_documents.dart').readAsStringSync();
    final start = src.indexOf('Future<Response> putSalesOrderStatus');
    expect(start, greaterThan(0));
    final end = src.indexOf('Future<Response> deleteSalesOrder', start);
    final body = src.substring(start, end);
    expect(body, contains('kSalesOrderApprovePermission'));
    expect(body, isNot(contains('PermissionCodes.salesEdit')));
  });
}
