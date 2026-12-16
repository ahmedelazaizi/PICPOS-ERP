import 'package:picpos_api_client/picpos_api_client.dart';

/// What the cashier tablet does with a 403 that names a permission.
enum PosApprovalVerdict {
  /// Not a permission refusal this gate handles: the error goes on unchanged.
  passThrough,

  /// A manager's approval can lift it: show the approval dialog.
  askManager,

  /// The user's role does not grant the operation at all (no grant, not even a
  /// conditional one): the office refuses a manager's proof for such a user, so
  /// the dialog would only lead to a dead end. Show a plain message instead.
  roleDenied,
}

/// Machine code of the refusal the phone raises for [PosApprovalVerdict.roleDenied];
/// its text is `err_role_not_permitted` in the tablet's string table.
const posRoleDeniedCode = 'role_not_permitted';

final _permissionInCode = RegExp(r'(?:permission_denied:|lacks permission: )([a-z_]+)');

/// The permission an API error code asks for (`permission_denied:<perm>` or
/// `... lacks permission: <perm>`), or null when the code is not about one.
String? permissionFromErrorCode(String code) => _permissionInCode.firstMatch(code)?.group(1);

/// Decides whether a refusal gets the approval dialog.
///
/// The office words a refusal for a CONDITIONAL grant as
/// `{"error":"User #N lacks permission: <code> (manager approval required)",
/// "code":"approval_required"}` and one for a user with NO grant as
/// `{"error":"User #N lacks permission: <code>"}` (no `code`).
///
///  * `bodyCode == approval_required` ⇒ ask a manager (the machine code wins);
///  * an older office without the field: the documented fallback is the
///    wording `manager approval required` in the error text;
///  * `lacks permission:` without either marker ⇒ [PosApprovalVerdict.roleDenied];
///  * any other permission shape (e.g. `permission_denied:<code>` from the
///    payment guard, which does not say which kind of grant is missing) keeps
///    the old behaviour: ask a manager.
PosApprovalVerdict posApprovalVerdict(M1PosApiError error) {
  if (error.error.status != 403 || permissionFromErrorCode(error.code) == null) {
    return PosApprovalVerdict.passThrough;
  }
  if (error.error.bodyCode == 'approval_required' ||
      error.code.contains('manager approval required')) {
    return PosApprovalVerdict.askManager;
  }
  if (error.code.contains('lacks permission:') && error.error.bodyCode == null) {
    return PosApprovalVerdict.roleDenied;
  }
  return PosApprovalVerdict.askManager;
}

/// The refusal thrown for [PosApprovalVerdict.roleDenied]: still a 403 (callers
/// read the status), with a code the tablet has plain text for.
M1PosApiError posRoleDeniedError(M1PosApiError original) => M1PosApiError(ApiError(
      kind: ApiErrorKind.forbidden,
      code: posRoleDeniedCode,
      status: 403,
      message: original.error.message ?? original.code,
    ));
