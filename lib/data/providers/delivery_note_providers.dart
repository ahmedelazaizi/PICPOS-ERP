import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/repositories/delivery_note_port.dart';
import '../../services/host_schema_feature_guard.dart';
import '../../services/network_service.dart';
import '../repositories/delivery_note_repository_impl.dart';
import 'providers.dart';

/// منفِّذُ ميناء إذن التسليم: محلياً على المضيف/المستقل، وعلى عميل الشبكة عبر
/// HTTP إلى المضيف (الكتابة على المضيف فقط، بلا صندوق صادر).
final deliveryNotePortProvider = Provider<DeliveryNotePort>((ref) {
  final db = ref.watch(databaseProvider);
  final user = ref.watch(authProvider).user;
  return DeliveryNoteRepositoryImpl(
    db,
    actorId: user?.id ?? 0,
    viaHost: NetworkService.instance.isClient,
  );
});

/// قائمةُ الأذون بتصفيةٍ نصية.
final deliveryNotesListProvider = FutureProvider.autoDispose
    .family<List<DeliveryNoteListItem>, String>((ref, query) {
  return ref.watch(deliveryNotePortProvider).listNotes(query: query);
});

/// «تتطلب ترقية الخادم إلى 201» أو `null` إن كانت الميزة متاحة. على العميل:
/// مخطط المضيف المرصود؛ على المضيف/المستقل: مخطط القاعدة المحلية.
final deliveryNotesDisabledReasonProvider = Provider<String?>((ref) {
  final db = ref.watch(databaseProvider);
  return HostSchemaFeatureGuard.instance.disabledReason(
    HostSchemaFeature.deliveryNotes,
    isClientMode: NetworkService.instance.isClient,
    localSchema: db.schemaVersion,
  );
});
