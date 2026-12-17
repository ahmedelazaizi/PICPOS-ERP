import 'package:picpos_permissions/picpos_permissions.dart';

/// CON-V (defect 375): the cashier app shows the returns button and tab only to
/// a user who holds `pos_return` or `sales_return_create` — fully or
/// conditionally (a conditional grant is shown and still asks a manager at the
/// action, as today). The office stays the guard: this only decides display.
///
/// [grants] is `bootstrap.policy['permissions']`. A list of codes marks a
/// conditional grant as `[X, cond:X]` (the form the payment dialog reads); a map
/// of code → state is accepted too. When the office sent no list at all (older
/// office), or a shape this code does not understand, the answer is `true`: what
/// was visible before stays visible.
bool posReturnsVisible(Object? grants) {
  const codes = [Perm.posReturn, Perm.salesReturnCreate];
  if (grants is List) {
    return codes.any((c) => grants.contains(c) || grants.contains('cond:$c'));
  }
  if (grants is Map) {
    for (final c in codes) {
      for (final key in [c, 'cond:$c']) {
        if (!grants.containsKey(key)) continue;
        final owned = _stateOwned(grants[key]);
        if (owned == null || owned) return true; // held, or unknown: no hiding
      }
    }
    return false; // a map of grants that names neither code
  }
  return true;
}

/// true = held (or conditional), false = refused, null = not understood.
bool? _stateOwned(Object? state) {
  if (state is bool) return state;
  if (state is String) {
    final s = state.toLowerCase();
    if (const {'allowed', 'granted', 'allow', 'conditional', 'cond', 'true'}
        .contains(s)) {
      return true;
    }
    if (const {'denied', 'deny', 'none', 'false', 'refused'}.contains(s)) {
      return false;
    }
  }
  return null;
}
