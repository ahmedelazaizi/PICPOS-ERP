import 'package:flutter/widgets.dart';
import 'package:picpos_ui/picpos_ui.dart';

/// Arabic (default) + English strings of the Cashier printing settings and the
/// receipt print action. Kept apart from `strings.dart` (one table per feature).
abstract final class PrintStrings {
  static const table = L10nTable({
    'printSection': ('الطباعة', 'Printing'),
    'printWhere': (
      'اختر أين تُطبع إيصالات البيع من هذا الجهاز.',
      'Choose where this device prints sale receipts.',
    ),
    'printDestDesktop': ('طابعة الحاسوب', 'Desktop printer'),
    'printDestDesktopHelp': (
      'طابعة معرّفة في النظام على الحاسوب الرئيسي.',
      'A printer defined in the system on the main computer.',
    ),
    'printDestBluetooth': ('طابعة بلوتوث', 'Bluetooth printer'),
    'printDestBluetoothHelp': (
      'طابعة حرارية مقترنة بهذا الهاتف.',
      'A thermal printer paired with this phone.',
    ),
    'printDestPdf': ('ملف PDF / مشاركة', 'PDF / share'),
    'printDestPdfHelp': (
      'يفتح نافذة الطباعة أو المشاركة في الهاتف.',
      'Opens the phone print / share sheet.',
    ),
    'printPosName': ('نقطة البيع: {name}', 'Point of sale: {name}'),
    'printPosNone': (
      'نقطة البيع: غير محددة (تُستعمل طابعة الفرع الافتراضية)',
      'Point of sale: not set (the branch default printer is used)',
    ),
    'printDefaultOfPos': (
      'الطابعة الافتراضية لنقطة البيع',
      'This point of sale\'s default printer',
    ),
    'printDefaultOfBranch': (
      'الطابعة الافتراضية للفرع',
      'Branch default printer',
    ),
    'printNoDefault': (
      'لا توجد طابعة افتراضية مضبوطة على الحاسوب.',
      'No default printer is set on the computer.',
    ),
    'printNoPrinters': (
      'لا توجد طابعات معرّفة على الحاسوب.',
      'No printers are defined on the computer.',
    ),
    'printDefaultBadge': ('افتراضية', 'Default'),
    'printRefresh': ('تحديث القائمة', 'Refresh list'),
    'printLoading': ('جارٍ تحميل الطابعات…', 'Loading printers…'),
    'printFindBluetooth': ('البحث عن الطابعات المقترنة', 'Find paired printers'),
    'printNoBluetooth': (
      'لا توجد طابعات بلوتوث مقترنة. اقرن الطابعة من إعدادات بلوتوث في الهاتف ثم أعد البحث.',
      'No paired Bluetooth printers. Pair the printer in the phone\'s Bluetooth settings, then search again.',
    ),
    'printBluetoothSelected': ('الطابعة المحددة: {name}', 'Selected printer: {name}'),
    'printPaper': ('عرض الورق', 'Paper width'),
    'printPaper58': ('58 مم', '58 mm'),
    'printPaper80': ('80 مم', '80 mm'),
    'printSent': ('أُرسلت الطباعة إلى {name}.', 'Sent to {name}.'),
    'printAlready': (
      'طُبع هذا الإيصال للتو على {name}.',
      'This receipt was just printed on {name}.',
    ),
    'printPrinting': ('جارٍ الطباعة…', 'Printing…'),
    'err_print_unavailable': (
      'الطباعة من الحاسوب غير متاحة الآن: برنامج الحاسوب غير مفتوح.',
      'Desktop printing is unavailable: the PicPos program is not open on the computer.',
    ),
    'err_printer_unreachable': (
      'تعذّر الوصول إلى الطابعة من الحاسوب. تأكد أنها موصولة ومشغّلة.',
      'The computer cannot reach the printer. Check it is connected and on.',
    ),
    'err_print_failed': (
      'لم تخرج الورقة من طابعة الحاسوب.',
      'The desktop printer did not print the receipt.',
    ),
    'err_no_printer': (
      'لا توجد طابعة إيصالات مضبوطة لنقطة البيع هذه على الحاسوب.',
      'No receipt printer is set for this point of sale on the computer.',
    ),
    'err_printer_not_found': (
      'الطابعة المحددة لم تعد متاحة. اختر طابعة أخرى من الإعدادات.',
      'The chosen printer is no longer available. Pick another one in Settings.',
    ),
    'err_invoice_not_found': (
      'تعذّر العثور على الفاتورة على الحاسوب.',
      'The invoice was not found on the computer.',
    ),
    'err_network': (
      'تعذّر الاتصال بالحاسوب. تحقق من الشبكة وأعد المحاولة.',
      'Cannot reach the computer. Check the network and try again.',
    ),
    'err_unauthorized': (
      'انتهت الجلسة. سجّل الدخول من جديد.',
      'The session expired. Sign in again.',
    ),
    'err_permission_denied': (
      'ليست لديك صلاحية الطباعة على الحاسوب.',
      'You are not allowed to print on the computer.',
    ),
    'err_bluetoothoff': (
      'بلوتوث مغلق. شغّله ثم أعد المحاولة.',
      'Bluetooth is off. Turn it on and try again.',
    ),
    'err_permission': (
      'يلزم السماح بإذن «الأجهزة القريبة» للتطبيق من إعدادات الهاتف.',
      'Allow the "Nearby devices" permission for the app in the phone settings.',
    ),
    'err_permissionblocked': (
      'إذن البلوتوث محظور؛ فعّله من إعدادات التطبيق في الهاتف.',
      'Bluetooth permission is blocked; enable it in the app settings.',
    ),
    'err_connectfailed': (
      'تعذّر الاتصال بطابعة البلوتوث. تأكد أنها مشغّلة وقريبة.',
      'Could not connect to the Bluetooth printer. Make sure it is on and near.',
    ),
    'err_writefailed': (
      'انقطع الاتصال أثناء الإرسال إلى طابعة البلوتوث.',
      'The Bluetooth printer connection dropped while printing.',
    ),
    'err_timeout': (
      'انتهت مهلة الطباعة. أعد المحاولة.',
      'Printing timed out. Try again.',
    ),
    'err_noprinter': (
      'لم تُحدَّد طابعة بلوتوث. اخترها من الإعدادات.',
      'No Bluetooth printer is selected. Choose one in Settings.',
    ),
    'err_renderfailed': (
      'تعذّر تجهيز الإيصال للطباعة.',
      'The receipt could not be prepared for printing.',
    ),
    'err_unknown': (
      'تعذّرت الطباعة. حاول مرة أخرى.',
      'Printing failed. Try again.',
    ),
  });

  static Tr of(BuildContext context) => Tr.of(context, table);

  static String errorText(BuildContext context, String code) {
    final key = 'err_${code.toLowerCase()}';
    return of(context)(table.entries.containsKey(key) ? key : 'err_unknown');
  }
}
