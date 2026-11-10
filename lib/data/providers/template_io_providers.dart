// مزوّداتُ استيراد/تصدير القوالب — الخدمةُ وملفّاتُها قابلتان للاستبدال.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/template_io/template_file_service.dart';
import '../../services/template_io/template_io_service.dart';
import 'repository_providers.dart';

/// حوارُ حفظ/اختيار الملفّات. الاختباراتُ تستبدله بزائفٍ فلا حوارَ نظامٍ حقيقيّ.
final templateFileServiceProvider = Provider<TemplateFileService>(
  (ref) => const FilePickerTemplateFileService(),
);

final templateIoServiceProvider = Provider<TemplateIoService>(
  (ref) => TemplateIoService(ref.watch(invoiceTemplatesRepositoryProvider)),
);
