import '../../../../core/i18n/tr.dart';
import '../../../../domain/models/hr_attendance.dart';
import '../../../../domain/models/hr_payroll.dart';
import '../../../database/database.dart';
import '../../engine/report_fact.dart';
import '../../engine/report_source.dart';
import '../sales/sales_book.dart';
import '../sales/sales_lookups.dart';
import '../sales/sales_queries.dart';
import 'adapter_common.dart';

ReportCell _employee(int id, String name) => ReportCell(name, key: id, id: id);

ReportCell _department(int? id, String? name) =>
    ReportCell(name ?? tr('بلا قسم'), key: id ?? '-', id: id);

/// أيام كل موظف كما يحسبها كشفه الشهري.
class AttendanceDaysSource implements ReportSource {
  AttendanceDaysSource(this.db);

  final AppDatabase db;

  @override
  Set<String> get datasetIds => const {'attendance_days'};

  @override
  Future<List<ReportFact>> load(ReportQuery query) async {
    final period = query.period!;
    final names = await SalesLookups.load(SalesQueries(db));
    final facts = <ReportFact>[];
    for (final p in await db.listEmployeeProfiles()) {
      final id = p.id!;
      if (!query.inBranchScope(p.branchId) ||
          !query.accepts('department', p.departmentId) ||
          !query.accepts('employee', id)) {
        continue;
      }
      for (final d
          in await db.employeeAttendanceDays(id, period.start, period.to)) {
        if (d.status == AttendanceStatus.notEmployed) continue;
        final day = ReportCell.day(d.day);
        final fact = ReportFact(
            order: '${sequence(id)}-${day.key}',
            cells: {
              'date': day,
              'employee': _employee(id, p.name),
              'department': _department(p.departmentId, p.departmentName),
              'branch': names.branch(p.branchId),
              'status': textCell(d.status),
            },
            sums: {
              'worked_minutes': scaled(d.workedMinutes),
              'late_minutes': scaled(d.lateMinutes),
            });
        if (d.status == AttendanceStatus.present ||
            d.status == AttendanceStatus.late) {
          fact.distinct['attended_days'] = fact.order;
        }
        if (d.status == AttendanceStatus.absent) {
          fact.distinct['absent_days'] = fact.order;
        }
        facts.add(fact);
      }
    }
    return facts;
  }

  @override
  void decorate(ReportQuery query, List<ReportGroup> groups) {}
}

/// أسطر المسيّرات القائمة (لا المعكوسة ولا المرفوضة) لأشهر الفترة.
class PayrollLinesSource implements ReportSource {
  PayrollLinesSource(this.db);

  final AppDatabase db;

  @override
  Set<String> get datasetIds => const {'payroll_lines'};

  @override
  Future<List<ReportFact>> load(ReportQuery query) async {
    final period = query.period!;
    final first = DateTime(period.from.year, period.from.month);
    final names = await SalesLookups.load(SalesQueries(db));
    final facts = <ReportFact>[];
    for (final run in await db.listPayrollRuns()) {
      final month = DateTime(run.year, run.month);
      if (!PayrollRunStatus.isActive(run.status) ||
          month.isBefore(first) ||
          month.isAfter(period.to)) {
        continue;
      }
      for (final line in await db.listPayrollLines(runId: run.id)) {
        if (!query.inBranchScope(line.branchId) ||
            !query.accepts('department', line.departmentId) ||
            !query.accepts('employee', line.employeeId)) {
          continue;
        }
        facts.add(ReportFact(order: sequence(line.id), cells: {
          'payroll_month': ReportCell.month(month),
          'employee': _employee(line.employeeId, line.employeeName),
          'department':
              _department(line.departmentId, line.departmentName),
          'branch': names.branch(line.branchId),
          'status': _status(run.status),
        }, sums: {
          'gross_salary': minorOf(line.gross),
          'salary_deductions': minorOf(line.deductions),
          'net_salary': minorOf(line.net),
        })
          ..distinct['paid_employees'] = line.id);
      }
    }
    return facts;
  }

  static ReportCell _status(String status) => ReportCell(
      switch (status) {
        PayrollRunStatus.draft => tr('مسودة'),
        PayrollRunStatus.reviewed => tr('مراجَع'),
        PayrollRunStatus.approved => tr('معتمد'),
        PayrollRunStatus.posted => tr('مرحّل'),
        PayrollRunStatus.paid => tr('مدفوع'),
        _ => status,
      },
      key: status);

  @override
  void decorate(ReportQuery query, List<ReportGroup> groups) {}
}
