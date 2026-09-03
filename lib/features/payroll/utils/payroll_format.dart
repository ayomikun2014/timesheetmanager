import 'package:intl/intl.dart';

/// Display formatting for payroll figures.
///
/// Everything here is presentation-only — never feed a formatted string back
/// into a calculation.
class PayrollFormat {
  const PayrollFormat._();

  static final NumberFormat _money = NumberFormat('#,##0.00');
  static final NumberFormat _plain = NumberFormat('#,##0.00');
  static final NumberFormat _whole = NumberFormat('#,##0');
  static final DateFormat _dateTime = DateFormat('d MMM yyyy, h:mm a');
  static final DateFormat _date = DateFormat('d MMM yyyy');

  /// Naira with the currency symbol, always to 2dp — e.g. `₦2,129,696.25`.
  static String naira(double value) {
    if (!value.isFinite) return '₦0.00';
    return '₦${_money.format(value)}';
  }

  /// Naira with no symbol, for spreadsheet cells that should stay numeric.
  static String nairaPlain(double value) {
    if (!value.isFinite) return '0.00';
    return _plain.format(value);
  }

  /// Formats [value] in the company's own currency.
  ///
  /// The single place currency rendering is decided, shared by the payroll
  /// screens, the mark-as-paid dialogs and the paystub PDF — so an amount
  /// shown to the admin before confirming is written the same way as the
  /// amount printed on the payslip afterwards.
  ///
  /// Falls back to prefixing the raw ISO code rather than guessing a symbol:
  /// printing a ₦ next to an amount recorded in dollars would misstate what
  /// was paid.
  static String money(double value, String currencyCode) {
    return switch (currencyCode.trim().toUpperCase()) {
      'NGN' || '' => naira(value),
      'USD' => '\$${nairaPlain(value)}',
      'GBP' => '£${nairaPlain(value)}',
      'EUR' => '€${nairaPlain(value)}',
      final code => '$code ${nairaPlain(value)}',
    };
  }

  /// Formats an hourly rate with `/hr` suffix in the given currency.
  static String moneyRatePerHour(double value, String currencyCode) {
    return '${money(value, currencyCode)}/hr';
  }

  /// The major/minor unit names to spell an amount out in, for the payslip's
  /// "amount in words" line.
  static (String, String) unitsFor(String currencyCode) =>
      switch (currencyCode.trim().toUpperCase()) {
        'NGN' || '' => ('Naira', 'Kobo'),
        'USD' => ('Dollars', 'Cents'),
        'GBP' => ('Pounds', 'Pence'),
        'EUR' => ('Euros', 'Cents'),
        final code => (code, 'Cents'),
      };

  /// Hours to 2dp — e.g. `49.82`.
  static String hours(double value) {
    if (!value.isFinite) return '0.00';
    return value.toStringAsFixed(2);
  }

  /// Hours with a unit suffix — e.g. `49.82h`.
  static String hoursWithUnit(double value) => '${hours(value)}h';

  /// USD to 2dp — e.g. `$1,548.87`.
  static String usd(double value) {
    if (!value.isFinite) return '\$0.00';
    return '\$${_money.format(value)}';
  }

  /// Exchange rate, in the company's currency per USD — shown without forced
  /// decimals when it is a round number, since rates are usually quoted whole.
  static String rate(double value, [String currencyCode = 'NGN']) {
    if (!value.isFinite) return money(0, currencyCode);
    if (value != value.roundToDouble()) return money(value, currencyCode);

    // Same symbol logic as [money], but against the no-decimals format.
    final whole = _whole.format(value);
    return switch (currencyCode.trim().toUpperCase()) {
      'NGN' || '' => '₦$whole',
      'USD' => '\$$whole',
      'GBP' => '£$whole',
      'EUR' => '€$whole',
      final code => '$code $whole',
    };
  }

  static String dateTime(DateTime value) => _dateTime.format(value);
  static String date(DateTime value) => _date.format(value);
}
