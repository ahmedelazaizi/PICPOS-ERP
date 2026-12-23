part of 'expenses_report_screen.dart';

extension _ExpensesReportScreenSectionsX on _ExpensesReportScreenState {
  Widget _buildContent() {
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // On narrow screens, stack vertically.
          if (constraints.maxWidth < 900) {
            return ListView(
              children: [
                _buildBreakdownCard(),
                const SizedBox(height: 12),
                _buildDetailsCard(),
              ],
            );
          }
          // Wide screens: 2 columns (details on right since RTL).
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(flex: 3, child: _buildDetailsCard()),
              const SizedBox(width: 12),
              SizedBox(width: 360, child: _buildBreakdownCard()),
            ],
          );
        },
      ),
    );
  }
}
