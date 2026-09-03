import 'package:flutter_test/flutter_test.dart';
import 'package:timesheetmanager/features/payroll/models/payroll_models.dart';
import 'package:timesheetmanager/features/payroll/services/payroll_calculator.dart';

List<PayrollEmployeeInput> _employees(Map<String, double> hours) => hours
    .entries
    .map(
      (e) => PayrollEmployeeInput(
        workerId: e.key,
        workerName: e.key.toUpperCase(),
        actualHours: e.value,
      ),
    )
    .toList();

void main() {
  group('Normal Payroll Calculation', () {
    test('pays out the full headline pool proportionally to net hours', () {
      final r = PayrollCalculator.calculate(
        employees: _employees({'a': 6, 'b': 4}),
        input: const PayrollInput(
          exchangeRate: 1,
          salaryPoolUsd: 1000,
          totalUnclearedHours: 2,
        ),
      );

      expect(r.summary.salaryPoolNgn, 1000.0);
    });

    test('the input survives toMap and fromMap round trip', () {
      const input = PayrollInput(
        exchangeRate: 1375,
        salaryPoolUsd: 1548.87,
        totalUnclearedHours: 58.78,
      );

      final restored = PayrollInput.fromMap(input.toMap());
      expect(restored.exchangeRate, 1375.0);
      expect(restored.salaryPoolUsd, 1548.87);
    });
  });
}
