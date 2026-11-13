// مزوّداتُ تفاصيل مرتجع المبيعات ومرتجعاتِ فاتورةٍ بعينها ومرجعيّاتِ المرشِّحات.
//
// ⚠️ الحصرُ بالفروع يُغلَق عند الخطأ (كـ`return_records_providers`).
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/sales_return_details.dart';
import '../repositories/sales_return_details_repository.dart';
import 'branch_scope_provider.dart';
import 'providers.dart' show databaseProvider;
import 'return_records_providers.dart';

export '../repositories/sales_return_details_repository.dart'
    show ReturnRecordLookups, SalesReturnDetailsRepository;

final salesReturnDetailsRepositoryProvider =
    Provider<SalesReturnDetailsRepository>(
      (ref) => SalesReturnDetailsRepository(ref.watch(databaseProvider)),
    );

final salesReturnDetailsProvider = FutureProvider.autoDispose
    .family<SalesReturnDetails, SalesReturnDetailsKey>(
      (ref, key) =>
          ref.watch(salesReturnDetailsRepositoryProvider).details(key),
    );

final returnRecordLookupsProvider =
    FutureProvider.autoDispose<ReturnRecordLookups>(
      (ref) => ref.watch(salesReturnDetailsRepositoryProvider).lookups(),
    );

/// مرتجعاتُ الفاتورة [invoiceId] — لرابط «عرض المرتجعات» في شاشة الفاتورة.
final salesReturnsForInvoiceProvider = FutureProvider.autoDispose
    .family<List<SalesReturnRecordEntry>, int>((ref, invoiceId) async {
      final Set<int>? branchIds;
      try {
        branchIds = (await ref.watch(
          branchScopeProvider.future,
        )).allowedBranchIds;
      } catch (_) {
        return const [];
      }
      return ref
          .watch(salesReturnDetailsRepositoryProvider)
          .forInvoice(
            ref.watch(returnDraftsRepositoryProvider),
            invoiceId,
            branchIds: branchIds,
          );
    });
