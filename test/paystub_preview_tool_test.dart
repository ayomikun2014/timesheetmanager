@Tags(['preview'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:timesheetmanager/features/admin/models/company_profile_model.dart';
import 'package:timesheetmanager/features/payroll/models/payment_record_model.dart';
import 'package:timesheetmanager/features/payroll/models/payroll_models.dart';
import 'package:timesheetmanager/features/payroll/models/paystub_model.dart';
import 'package:timesheetmanager/features/payroll/services/paystub_pdf_service.dart';

/// Not an assertion — a rendering tool.
///
/// Writes a filled-in sample payslip to disk so the layout can actually be
/// looked at, rather than inferred from widget code. Tagged `preview` so it
/// stays out of ordinary runs; render one with:
///
///     flutter test --tags preview test/paystub_preview_tool_test.dart
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('render a sample paystub for visual inspection', () async {
    const company = CompanyProfileModel(
      name: 'Funtech Nigeria Limited',
      address: 'Okeodo Area Odeomu',
      city: 'Osogbo',
      state: 'Osun',
      country: 'Nigeria',
      postalCode: '2023212',
      taxIdentificationNumber: '32-3232323',
      currency: 'NGN',
    );

    const employee = PaystubEmployeeSnapshot(
      workerId: 'w1',
      employeeCode: '005633',
      fullLegalName: 'Ogunfolajin Funsho Ojo',
      address: 'Okeodo Oodeomu',
      city: 'Osogbo',
      state: 'Osun',
      postalCode: '323253',
      country: 'Nigeria',
      accountName: 'Ogunfolajin Funsho Ojo',
      accountNumber: '0123456618',
      bankName: 'Access Bank',
    );

    const payroll = PaystubPayrollSnapshot(
      actualHours: 80,
      lostHours: 6,
      netHours: 74,
      hourlyValue: 20,
      grossPay: 1480,
      lostHourDeduction: 120,
      deductionFee: 500,
      netPay: 980,
      calculationMode: PayrollCalculationMode.totalAmount,
    );

    final paystub = PaystubModel(
      paystubId: 'preview',
      payrollId: '2026-W31',
      weekId: '2026-W31',
      workerId: 'w1',
      generatedAt: DateTime(2026, 8, 1, 9),
      generatedBy: 'Administrator',
      companySnapshot: company,
      employeeSnapshot: employee,
      payrollSnapshot: payroll,
      ytdSnapshot: const PaystubYtdSnapshot(
        grossPay: 22200,
        deductions: 7500,
        netPay: 14700,
      ),
      paymentSnapshot: PaymentRecordModel(
        workerId: 'w1',
        weekId: '2026-W31',
        status: PayrollPaymentStatus.paid,
        paymentDate: DateTime(2026, 8, 1),
        paymentMethod: PaymentMethod.transfer,
        referenceNumber: 'TXN-9911',
        paidBy: 'Administrator',
        paidAt: DateTime(2026, 8, 1, 10, 30),
      ),
    );

    final bytes = await PaystubPdfService.buildPdf(paystub);
    final out = File('build/paystub_preview.pdf');
    await out.parent.create(recursive: true);
    await out.writeAsBytes(bytes);

    // ignore: avoid_print
    print('Wrote ${bytes.length} bytes to ${out.absolute.path}');
    expect(bytes, isNotEmpty);
  });
}
