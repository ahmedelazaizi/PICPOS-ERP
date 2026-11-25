// DEFECT-026 / decision 7 (class A) — service-layer permission gate for
// repository methods that carry no actor argument.
//
// Many management actions (offers, loyalty, delivery, distribution, modifiers,
// product lock/import, e-invoice submit/cancel, …) were checked only by the
// screen's `PermissionGuard`. The repository is the one choke point every
// screen and script goes through, so it asks the signed-in user here
// (`SyncInterceptor.currentUserId`, set at login/pairing). A manager approval
// the UI collected for this requester and code (`ManagerApprovalLedger`) stands
// in; the system admin passes like in every sibling check. With NO signed-in
// user (background job / headless internals / test fixture) there is no person
// to check and the call passes — every interactive session has an actor.
// A denial throws `PermissionDeniedException('permission_denied:<code> …')`
// BEFORE any write.
import '../database/database.dart';
import '../database/sync_interceptor.dart';

extension AmbientPermissionGate on AppDatabase {
  Future<void> requireAmbientPermission(String code, String what) =>
      permissionEnforcer.requireAmbient(
        ambientUserId: SyncInterceptor.currentUserId,
        code: code,
        what: what,
      );
}
