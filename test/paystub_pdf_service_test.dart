import 'package:flutter_test/flutter_test.dart';
import 'package:timesheetmanager/features/admin/models/company_profile_model.dart';
import 'package:timesheetmanager/features/payroll/models/payment_record_model.dart';
import 'package:timesheetmanager/features/payroll/models/payroll_models.dart';
import 'package:timesheetmanager/features/payroll/models/paystub_model.dart';
import 'package:timesheetmanager/features/payroll/services/paystub_pdf_service.dart';

/// `logoPath` is left empty in these fixtures on purpose, so
/// [PaystubPdfService] never touches Firebase Storage in a test environment
/// — an empty path means `_tryLoadImage` short-circuits before it would call
/// the SDK.

CompanyProfileModel _company({bool complete = true, String currency = 'NGN'}) =>
    CompanyProfileModel(
      name: complete ? 'Acme Logistics Ltd' : '',
      address: '12 Marina Road',
      city: 'Lagos',
      state: 'Lagos',
      country: 'Nigeria',
      postalCode: '100001',
      taxIdentificationNumber: '12-3456789',
      currency: currency,
    );

PaystubEmployeeSnapshot _employee({String name = 'Bishop Okafor'}) =>
    PaystubEmployeeSnapshot(
      workerId: 'w1',
      fullLegalName: name,
      address: '4 Allen Avenue',
      city: 'Ikeja',
      state: 'Lagos',
      country: 'Nigeria',
      postalCode: '101233',
      accountName: name,
      accountNumber: '0123456789',
      bankName: 'Test Bank',
    );

PaystubPayrollSnapshot _payroll({
  double netPay = 125000,
  double deductionFee = 0,
  PayrollCalculationMode mode = PayrollCalculationMode.fixedSalaryPool,
}) => PaystubPayrollSnapshot(
  actualHours: 42,
  lostHours: 2,
  netHours: 40,
  hourlyValue: mode == PayrollCalculationMode.totalAmount ? 3125 : 0,
  grossPay: netPay + deductionFee,
  // Deliberately non-zero while the identity assertions below ignore it:
  // uncleared hours are recorded on the run but reduce what was *earned*,
  // so they must never appear as a deduction from gross.
  lostHourDeduction: 6250,
  deductionFee: deductionFee,
  netPay: netPay,
  calculationMode: mode,
);

PaymentRecordModel _payment() => PaymentRecordModel(
  workerId: 'w1',
  weekId: '2026-W31',
  status: PayrollPaymentStatus.paid,
  paymentDate: DateTime(2026, 8, 1),
  paymentMethod: PaymentMethod.transfer,
  referenceNumber: 'TXN-9911',
  paidBy: 'Administrator',
  paidAt: DateTime(2026, 8, 1, 10, 30),
);

PaystubModel _paystub({
  String employeeName = 'Bishop Okafor',
  double netPay = 125000,
  double deductionFee = 0,
  PayrollCalculationMode mode = PayrollCalculationMode.fixedSalaryPool,
  CompanyProfileModel? company,
  PaystubYtdSnapshot? ytd,
}) {
  final payroll = _payroll(
    netPay: netPay,
    deductionFee: deductionFee,
    mode: mode,
  );
  return PaystubModel(
    paystubId: 'stub-1',
    payrollId: '2026-W31',
    weekId: '2026-W31',
    workerId: 'w1',
    generatedAt: DateTime(2026, 8, 1, 9, 0),
    generatedBy: 'Administrator',
    companySnapshot: company ?? _company(),
    employeeSnapshot: _employee(name: employeeName),
    payrollSnapshot: payroll,
    ytdSnapshot:
        ytd ??
        PaystubYtdSnapshot(
          grossPay: payroll.grossPay * 4,
          deductions: payroll.totalDeductions * 4,
          netPay: payroll.netPay * 4,
        ),
    paymentSnapshot: _payment(),
  );
}

/// Counts `/Type /Page` object entries in the raw PDF bytes — good enough to
/// tell a single-page payslip from one that silently spilled onto a second.
int _pageCount(List<int> bytes) {
  final text = String.fromCharCodes(bytes);
  return RegExp(r'/Type\s*/Page[^s]').allMatches(text).length;
}

void main() {
  // buildPdf loads Roboto through rootBundle.
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PaystubPdfService', () {
    test('renders a standard payslip on a single page', () async {
      final bytes = await PaystubPdfService.buildPdf(_paystub());

      expect(bytes, isNotEmpty);
      expect(_pageCount(bytes), 1);
    });

    test(
      'the total-amount mode deduction line does not break the layout',
      () async {
        final bytes = await PaystubPdfService.buildPdf(
          _paystub(
            mode: PayrollCalculationMode.totalAmount,
            deductionFee: 15000,
            netPay: 110000,
          ),
        );

        expect(bytes, isNotEmpty);
        expect(_pageCount(bytes), 1);
      },
    );

    test('an unusually long name does not overflow the page', () async {
      final bytes = await PaystubPdfService.buildPdf(
        _paystub(
          employeeName:
              'Oluwabamikeoluwaseyifunmiadeyemi Babatunde-Okonkwo-Adeleke',
        ),
      );

      expect(bytes, isNotEmpty);
      expect(_pageCount(bytes), 1);
    });

    test(
      'a company profile with blank optional fields still renders',
      () async {
        final bytes = await PaystubPdfService.buildPdf(
          _paystub(company: _company(complete: false)),
        );

        expect(bytes, isNotEmpty);
        expect(_pageCount(bytes), 1);
      },
    );

    test('the file name is safe for a filesystem', () {
      final name = PaystubPdfService.fileNameFor(_paystub());

      expect(name, endsWith('.pdf'));
      expect(name, isNot(contains(' ')));
      expect(RegExp(r'^[A-Za-z0-9_\-.]+$').hasMatch(name), isTrue);
    });
  });

  group('PaystubPdfService.numberToWords', () {
    test('zero and small numbers', () {
      expect(PaystubPdfService.numberToWords(0), 'Zero');
      expect(PaystubPdfService.numberToWords(7), 'Seven');
      expect(PaystubPdfService.numberToWords(19), 'Nineteen');
    });

    test('tens with and without a trailing digit', () {
      expect(PaystubPdfService.numberToWords(20), 'Twenty');
      expect(PaystubPdfService.numberToWords(25), 'Twenty-Five');
      expect(PaystubPdfService.numberToWords(99), 'Ninety-Nine');
    });

    test('hundreds', () {
      expect(PaystubPdfService.numberToWords(100), 'One Hundred');
      expect(PaystubPdfService.numberToWords(125), 'One Hundred Twenty-Five');
    });

    test('thousands compose with the hundreds below them', () {
      expect(
        PaystubPdfService.numberToWords(125000),
        'One Hundred Twenty-Five Thousand',
      );
      expect(PaystubPdfService.numberToWords(1001), 'One Thousand And One');
    });

    test('millions', () {
      expect(
        PaystubPdfService.numberToWords(2500000),
        'Two Million And Five Hundred Thousand',
      );
    });
  });

  group('PaystubPdfService.amountInWords', () {
    test('a whole naira amount has no kobo clause', () {
      expect(
        PaystubPdfService.amountInWords(125000),
        'One Hundred Twenty-Five Thousand Naira Only',
      );
    });

    test('a fractional amount spells out the kobo', () {
      expect(
        PaystubPdfService.amountInWords(125000.50),
        'One Hundred Twenty-Five Thousand Naira And Fifty Kobo Only',
      );
    });

    test('zero and negative amounts both read as zero, never negative', () {
      expect(PaystubPdfService.amountInWords(0), 'Zero Naira Only');
      expect(PaystubPdfService.amountInWords(-500), 'Zero Naira Only');
    });

    test('a non-finite amount reads as zero rather than throwing', () {
      expect(PaystubPdfService.amountInWords(double.nan), 'Zero Naira Only');
      expect(
        PaystubPdfService.amountInWords(double.infinity),
        'Zero Naira Only',
      );
    });

    test('the unit names follow the currency', () {
      expect(
        PaystubPdfService.amountInWords(
          12.34,
          unit: 'Dollars',
          subUnit: 'Cents',
        ),
        'Twelve Dollars And Thirty-Four Cents Only',
      );
    });
  });

  group('PaystubPdfService.money', () {
    test('naira gets its symbol', () {
      expect(PaystubPdfService.money(1314.82, 'NGN'), '₦1,314.82');
    });

    test(
      'a blank currency falls back to naira rather than printing nothing',
      () {
        expect(PaystubPdfService.money(1314.82, ''), '₦1,314.82');
      },
    );

    test(
      'an unknown currency prefixes its code instead of guessing a symbol',
      () {
        // Printing a ₦ next to an amount recorded in another currency would
        // misstate what was actually paid.
        expect(PaystubPdfService.money(1314.82, 'KES'), 'KES 1,314.82');
      },
    );
  });

  group('Statement arithmetic', () {
    test('net pay is gross earnings less gross deductions', () {
      final stub = _paystub(netPay: 110000, deductionFee: 15000);
      final p = stub.payrollSnapshot;

      expect(p.grossPay, 125000);
      expect(p.grossPay - p.totalDeductions, p.netPay);
    });

    test('the same identity holds for the year-to-date column', () {
      final stub = _paystub(netPay: 110000, deductionFee: 15000);
      final ytd = stub.ytdSnapshot;

      expect(ytd.grossPay - ytd.deductions, closeTo(ytd.netPay, 0.001));
    });

    test('year-to-date accumulates prior payslips plus the current one', () {
      final current = _payroll(netPay: 100, deductionFee: 20);
      final earlier = [
        _payroll(netPay: 200, deductionFee: 50),
        _payroll(netPay: 300, deductionFee: 30),
      ];

      final ytd = PaystubYtdSnapshot.accumulate(
        previous: earlier,
        current: current,
      );

      expect(ytd.netPay, 600);
      expect(ytd.deductions, 100);
      expect(ytd.grossPay, 700);
      expect(ytd.grossPay - ytd.deductions, ytd.netPay);
    });

    test('a paystub with no prior history reports this period as its YTD', () {
      final current = _payroll(netPay: 100, deductionFee: 20);

      final ytd = PaystubYtdSnapshot.accumulate(
        previous: const [],
        current: current,
      );

      expect(ytd.netPay, current.netPay);
      expect(ytd.grossPay, current.grossPay);
    });
  });

  group('Address formatting', () {
    test('an employee address stacks street, locality, then country', () {
      expect(_employee().addressLines, [
        '4 Allen Avenue',
        'Ikeja, Lagos 101233',
        'Nigeria',
      ]);
    });

    test('blank parts are skipped rather than leaving empty lines', () {
      const sparse = PaystubEmployeeSnapshot(
        workerId: 'w1',
        fullLegalName: 'Solo Name',
        city: 'Lagos',
      );

      expect(sparse.addressLines, ['Lagos']);
    });

    test('the company address stacks the same way', () {
      expect(_company().addressLines, [
        '12 Marina Road',
        'Lagos, Lagos 100001',
        'Nigeria',
      ]);
    });
  });

  group('Pay period', () {
    test('start and end are derived from the week id, not stored', () {
      final stub = _paystub();

      // 2026-W31 runs Monday 27 July to Sunday 2 August.
      expect(stub.periodStart, DateTime(2026, 7, 27));
      expect(stub.periodEnd, DateTime(2026, 8, 2));
      expect(stub.periodEnd.difference(stub.periodStart).inDays, 6);
    });

    test('the check date is the payment date, not the generation date', () {
      final stub = _paystub();

      expect(stub.payDate, DateTime(2026, 8, 1));
      expect(stub.payDate, isNot(stub.generatedAt));
    });
  });

  group('Legacy paystub documents', () {
    test('one saved before YTD existed falls back to its own figures', () {
      final stub = _paystub(netPay: 110000, deductionFee: 15000);
      final map = stub.toMap()..remove('ytdSnapshot');

      final restored = PaystubModel.fromMap(map, 'legacy-1');

      // Not zeroes: printing 0.00 in the YTD column next to a real payment
      // would read as "you have earned nothing this year".
      expect(restored.ytdSnapshot.netPay, 110000);
      expect(restored.ytdSnapshot.grossPay, 125000);
      expect(restored.ytdSnapshot.deductions, 15000);
    });

    test('a full round trip preserves the stored YTD', () {
      final stub = _paystub(netPay: 110000, deductionFee: 15000);

      final restored = PaystubModel.fromMap(stub.toMap(), 'stub-1');

      expect(restored.ytdSnapshot.netPay, stub.ytdSnapshot.netPay);
      expect(restored.employeeSnapshot.city, 'Ikeja');
      expect(restored.companySnapshot.taxIdentificationNumber, '12-3456789');
    });
  });
}
