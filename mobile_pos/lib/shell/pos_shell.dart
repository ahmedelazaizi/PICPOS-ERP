import 'dart:async';

import 'package:flutter/material.dart';
import 'package:picpos_device/picpos_device.dart'
    show BluetoothThermalTransport, MemorySecretStore;
import 'package:picpos_permissions/picpos_permissions.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../l10n/strings.dart';
import '../printing/pos_printing.dart';
import '../screens/holds_page.dart';
import '../screens/returns_page.dart';
import '../screens/sale_page.dart';
import '../screens/settings_page.dart';
import '../screens/shift_page.dart';
import '../session/pos_session.dart';
import '../tables/tables_gate.dart';
import '../tables/tables_page.dart';
import 'pos_return_access.dart';

/// The shell's tabs, in their full order. [PosShell.initialIndex] counts in
/// this order; the bar shows only the tabs the user may see (CON-V). `tables`
/// is last so those indexes stay; the bar places it after the sale.
enum _Tab { sale, holds, shift, returns, settings, tables }

/// M-B screen map (ARCHITECTURE-M §3.2): tablet landscape first (rail),
/// phone allowed (bottom bar).
class PosShell extends StatefulWidget {
  const PosShell({
    super.key,
    this.initialIndex = 0,
    required this.onOpenPairing,
    this.session,
    this.printing,
  });
  final PosSession? session;

  /// Test seam; the shell builds the real one (desktop route + Bluetooth).
  final PosPrinting? printing;

  /// Position in the full tab order (sale, held, shift, returns, settings).
  final int initialIndex;
  final VoidCallback onOpenPairing;

  static const destinationCount = 5;

  @override
  State<PosShell> createState() => _PosShellState();
}

class _PosShellState extends State<PosShell> with WidgetsBindingObserver {
  late _Tab _tab = _Tab.values[widget.initialIndex.clamp(0, PosShell.destinationCount - 1)];

  /// `policy['permissions']` of the last bootstrap; null = not known (yet, or
  /// an older office): the returns tab stays visible, as it always was.
  Object? _grants;

  /// The tables tab needs the permission and the main's word; hidden until both.
  bool _tables = false;
  bool _askingTables = false;

  /// The main could not be asked; ask again, but only with the app in front.
  bool _tablesUnanswered = false;
  Timer? _tablesRetry;
  late final PosPrinting _printing =
      widget.printing ??
      PosPrinting(
        secrets: widget.session?.secrets ?? MemorySecretStore(),
        posApi: () => widget.session?.posApi,
        bluetooth: BluetoothThermalTransport(),
      );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _printing.load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tablesRetry?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _tablesRetry?.cancel();
    } else if (_tablesUnanswered) {
      unawaited(_checkTables());
    }
  }

  bool get _showReturns => posReturnsVisible(_grants);

  List<_Tab> get _visible => [
    _Tab.sale,
    if (_tables) _Tab.tables,
    _Tab.holds,
    _Tab.shift,
    if (_showReturns) _Tab.returns,
    _Tab.settings,
  ];

  void _open(_Tab tab) => setState(() => _tab = tab);

  void _onPermissions(Object? grants) {
    if (!mounted) return;
    setState(() => _grants = grants);
    unawaited(_checkTables());
  }

  Future<void> _checkTables() async {
    _tablesRetry?.cancel();
    final session = widget.session;
    if (session == null || !posHasGrant(_grants, Perm.tablesView)) {
      if (_tables) setState(() => _tables = false);
      return;
    }
    if (_askingTables) return;
    _askingTables = true;
    final offered = await hostOffersTables(session);
    _askingTables = false;
    if (!mounted) return;
    _tablesUnanswered = offered == null;
    if (offered == null) {
      // Could not ask: keep what is shown and try again.
      final state = WidgetsBinding.instance.lifecycleState;
      if (state == null || state == AppLifecycleState.resumed) {
        _tablesRetry = Timer(const Duration(seconds: 15), () => unawaited(_checkTables()));
      }
      return;
    }
    // The permission may have been taken back while the main was answering.
    setState(() => _tables = offered && posHasGrant(_grants, Perm.tablesView));
  }

  Widget _only(_Tab tab, Widget Function() page) =>
      _tab == tab ? page() : const SizedBox.shrink();

  PicPosDestination _destination(_Tab tab) {
    final t = S.of(context);
    return switch (tab) {
        _Tab.sale => PicPosDestination(
          icon: Icons.shopping_cart_outlined,
          selectedIcon: Icons.shopping_cart,
          label: t('navSale'),
        ),
        _Tab.tables => PicPosDestination(
          icon: Icons.table_restaurant_outlined,
          selectedIcon: Icons.table_restaurant,
          label: t('navTables'),
        ),
        _Tab.holds => PicPosDestination(
          icon: Icons.pause_circle_outline,
          selectedIcon: Icons.pause_circle,
          label: t('navHeld'),
        ),
        _Tab.shift => PicPosDestination(
          icon: Icons.point_of_sale_outlined,
          selectedIcon: Icons.point_of_sale,
          label: t('navShift'),
        ),
        _Tab.returns => PicPosDestination(
          icon: Icons.assignment_return_outlined,
          selectedIcon: Icons.assignment_return,
          label: t('navReturns'),
        ),
        _Tab.settings => PicPosDestination(
          icon: Icons.settings_outlined,
          selectedIcon: Icons.settings,
          label: t('navSettings'),
        ),
    };
  }

  Widget _page(_Tab tab) => switch (tab) {
    _Tab.sale => SalePage(
      session: widget.session,
      printing: _printing,
      isVisible: _tab == _Tab.sale,
      onOpenShift: () => _open(_Tab.shift),
      onOpenReturns: () => _open(_Tab.returns),
      onPermissions: _onPermissions,
    ),
    // Kept alive like the sale (picked items survive a tab change); it asks
    // the main only while it is the open tab.
    _Tab.tables => TablesPage(
      session: widget.session!,
      grants: _grants,
      isVisible: _tab == _Tab.tables,
    ),
    // Only the sale page keeps its state (cart, catalog, connection) while
    // another tab is open. The other tabs rebuild (and refresh) on each
    // visit, as before, and load nothing until opened.
    _Tab.holds => _only(tab, () => HoldsPage(session: widget.session)),
    _Tab.shift => _only(tab, () => ShiftPage(session: widget.session)),
    _Tab.returns => _only(tab, () => ReturnsPage(session: widget.session)),
    _Tab.settings => _only(
      tab,
      () => SettingsPage(
        onOpenPairing: widget.onOpenPairing,
        printing: _printing,
      ),
    ),
  };

  @override
  Widget build(BuildContext context) {
    final tabs = _visible;
    // The open tab was hidden by a refreshed permission list: back to the sale.
    if (!tabs.contains(_tab)) _tab = _Tab.sale;
    final index = tabs.indexOf(_tab);
    return PicPosAdaptiveScaffold(
      selectedIndex: index,
      onSelected: (i) => _open(tabs[i]),
      railLeading: Padding(
        padding: const EdgeInsets.symmetric(vertical: PicPosSpacing.md),
        child: Text(
          'PicPos',
          textDirection: TextDirection.ltr,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            color: context.picposBrandInk,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      destinations: [for (final tab in tabs) _destination(tab)],
      body: IndexedStack(
        index: index,
        children: [
          for (final tab in tabs) KeyedSubtree(key: ValueKey(tab), child: _page(tab)),
        ],
      ),
    );
  }
}
