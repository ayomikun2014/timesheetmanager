import 'package:flutter/material.dart';

import '../../../core/services/abstract_db_service.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/utils/week_helper.dart';
import '../../../shared/widgets/custom_card.dart';
import '../../../shared/widgets/web_alert_dialog.dart';
import '../../payroll/models/paystub_model.dart';
import '../../payroll/services/paystub_pdf_service.dart';
import '../../payroll/utils/payroll_format.dart';

/// A worker's own payments, newest first, each with its paystub as a PDF.
///
/// Written for the person being paid rather than the person running payroll:
/// the amount received leads, the payroll mechanics (gross, processing fee,
/// uncleared hours) sit behind a "Breakdown" toggle so the default view stays
/// scannable and none of it reads as an accusation.
///
/// Read-only by design — every entry here is an immutable snapshot from the
/// week it was issued, so nothing on this card can go stale the way a live
/// figure could.
///
/// Paystubs cannot be removed from here. The profile's lifetime earnings are
/// the sum of these records, so deleting one erased money the worker had
/// actually been paid.
class PaymentHistoryCard extends StatefulWidget {
  final String workerId;

  const PaymentHistoryCard({super.key, required this.workerId});

  @override
  State<PaymentHistoryCard> createState() => _PaymentHistoryCardState();
}

class _PaymentHistoryCardState extends State<PaymentHistoryCard> {
  final AbstractDatabaseService _db = FirestoreService();
  late Stream<List<PaystubModel>> _stream;

  @override
  void initState() {
    super.initState();
    _stream = _db.streamWorkerPaystubs(widget.workerId);
  }

  @override
  Widget build(BuildContext context) {
    return CustomCard(
      padding: const EdgeInsets.all(20),
      child: StreamBuilder<List<PaystubModel>>(
        stream: _stream,
        builder: (context, snapshot) {
          final paystubs = snapshot.data ?? const <PaystubModel>[];
          final isLoading =
              snapshot.connectionState == ConnectionState.waiting;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _CardHeader(
                count: isLoading || snapshot.hasError ? null : paystubs.length,
              ),
              const SizedBox(height: 16),

              if (isLoading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.2),
                    ),
                  ),
                )
              else if (snapshot.hasError)
                const _EmptyState(
                  icon: Icons.cloud_off_rounded,
                  title: "Couldn't load your payments",
                  message:
                      'Check your connection and try again. Nothing has been '
                      'lost — your payment records are safe.',
                )
              else if (paystubs.isEmpty)
                const _EmptyState(
                  icon: Icons.savings_outlined,
                  title: 'No payments yet',
                  message:
                      'Once a week is paid, it appears here with the amount '
                      'you received and a paystub to download.',
                )
              else ...[
                _TotalReceivedBanner(paystubs: paystubs),
                const SizedBox(height: 16),
                for (int i = 0; i < paystubs.length; i++) ...[
                  if (i > 0) const SizedBox(height: 12),
                  PaymentHistoryRow(paystub: paystubs[i]),
                ],
              ],
            ],
          );
        },
      ),
    );
  }
}

class _CardHeader extends StatelessWidget {
  /// Null while loading or on error — a count of zero would read as "you have
  /// never been paid", which is a different claim from "not loaded yet".
  final int? count;

  const _CardHeader({required this.count});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: AppTheme.primary.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Icon(
            Icons.receipt_long_rounded,
            size: 17,
            color: AppTheme.primary,
          ),
        ),
        const SizedBox(width: 11),
        const Expanded(
          child: Text(
            'Payment History',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 16.5,
              color: AppTheme.textPrimary,
              letterSpacing: -0.3,
            ),
          ),
        ),
        if (count != null && count! > 0)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: AppTheme.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(AppTheme.pillRadius),
            ),
            child: Text(
              '$count ${count == 1 ? 'payment' : 'payments'}',
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: AppTheme.primary,
              ),
            ),
          ),
      ],
    );
  }
}

/// Lifetime total across every payment on this card.
///
/// The first thing most people want from a payment history is "how much have
/// I been paid in total", which previously required adding the rows up by
/// hand.
class _TotalReceivedBanner extends StatelessWidget {
  final List<PaystubModel> paystubs;

  const _TotalReceivedBanner({required this.paystubs});

  @override
  Widget build(BuildContext context) {
    final total = paystubs.fold<double>(
      0,
      (sum, p) => sum + p.payrollSnapshot.netPay,
    );
    // Every paystub for one worker comes from the same company, so the first
    // one's currency is the currency for all of them.
    final currency = paystubs.first.companySnapshot.currency;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        gradient: AppTheme.primaryGradient,
        borderRadius: BorderRadius.circular(14),
        boxShadow: AppTheme.softGlow(AppTheme.primary),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(11),
            ),
            child: const Icon(
              Icons.account_balance_wallet_rounded,
              size: 18,
              color: Colors.white,
            ),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'TOTAL RECEIVED',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.0,
                    color: Colors.white.withValues(alpha: 0.8),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  PayrollFormat.money(total, currency),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    letterSpacing: -0.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One payment: what arrived, when, and where — with the payroll mechanics
/// available on demand rather than up front.
class PaymentHistoryRow extends StatefulWidget {
  final PaystubModel paystub;

  const PaymentHistoryRow({super.key, required this.paystub});

  /// Shows only the last four digits of an account number.
  ///
  /// A payment history is something people open in public, so the full
  /// number never renders — enough digits to recognise the account, not
  /// enough to use it.
  static String maskAccountNumber(String accountNumber) {
    final digits = accountNumber.trim();
    if (digits.length < 4) return '••••';
    return '••${digits.substring(digits.length - 4)}';
  }

  /// "27 Jul – 2 Aug 2026". The long form ("Mon 27 July to Sunday 2 Aug")
  /// wrapped onto three lines in a card this narrow.
  ///
  /// Takes the week id rather than a paystub so it can be checked directly;
  /// [periodLabelOf] is what the card actually calls, since a payslip knows
  /// how many weeks it paid for and this cannot.
  static String periodLabel(String weekId) {
    final monday = WeekHelper.dateFromWeekId(weekId);
    return '${WeekHelper.formatWeekRangeCompact(monday)} ${monday.year}';
  }

  /// The range [paystub] actually covers. A fortnightly payslip spans two
  /// weeks, so deriving the label from its week id alone would show the
  /// worker half the period they were paid for.
  static String periodLabelOf(PaystubModel paystub) =>
      paystub.periodLabelWithYear;

  @override
  State<PaymentHistoryRow> createState() => _PaymentHistoryRowState();
}

class _PaymentHistoryRowState extends State<PaymentHistoryRow> {
  bool _downloading = false;
  bool _expanded = false;

  Future<void> _download() async {
    setState(() => _downloading = true);
    try {
      await PaystubPdfService.download(widget.paystub);
    } catch (e) {
      if (mounted) {
        await showWebAlert(
          context,
          title: 'Download Failed',
          message: 'Could not generate the paystub PDF: $e',
          type: AlertType.error,
        );
      }
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final paystub = widget.paystub;
    final snapshot = paystub.payrollSnapshot;
    final employee = paystub.employeeSnapshot;
    final currency = paystub.companySnapshot.currency;

    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.cardBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // The amount leads: it is the one figure this screen exists
                // to answer.
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            PaymentHistoryRow.periodLabelOf(paystub),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            PayrollFormat.money(snapshot.netPay, currency),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                              color: AppTheme.textPrimary,
                              letterSpacing: -0.8,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    const _PaidBadge(),
                  ],
                ),
                const SizedBox(height: 14),

                // When it landed and where it went — the two follow-up
                // questions after "how much".
                _MetaLine(
                  icon: Icons.event_available_rounded,
                  text: 'Paid ${PayrollFormat.date(paystub.payDate)}',
                ),
                if (employee.bankName.trim().isNotEmpty ||
                    employee.accountNumber.trim().isNotEmpty) ...[
                  const SizedBox(height: 7),
                  _MetaLine(
                    icon: Icons.account_balance_rounded,
                    text: [
                      if (employee.bankName.trim().isNotEmpty)
                        employee.bankName.trim(),
                      if (employee.accountNumber.trim().isNotEmpty)
                        PaymentHistoryRow.maskAccountNumber(
                          employee.accountNumber,
                        ),
                    ].join('  '),
                  ),
                ],
              ],
            ),
          ),

          const Divider(height: 1, color: AppTheme.divider),

          // Actions
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: TextButton.icon(
                    onPressed: () => setState(() => _expanded = !_expanded),
                    style: TextButton.styleFrom(
                      foregroundColor: AppTheme.textSecondary,
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: Icon(
                      _expanded
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      size: 19,
                    ),
                    label: const Text(
                      'Breakdown',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: TextButton.icon(
                    onPressed: _downloading ? null : _download,
                    style: TextButton.styleFrom(
                      foregroundColor: AppTheme.primary,
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: _downloading
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.download_rounded, size: 18),
                    label: Text(
                      _downloading ? 'Preparing…' : 'Paystub',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          if (_expanded)
            _Breakdown(snapshot: snapshot, currency: currency),
        ],
      ),
    );
  }
}

class _PaidBadge extends StatelessWidget {
  const _PaidBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: AppTheme.success.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(AppTheme.pillRadius),
        border: Border.all(color: AppTheme.success.withValues(alpha: 0.28)),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.check_circle_rounded, size: 13, color: AppTheme.success),
          SizedBox(width: 5),
          Text(
            'Paid',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: AppTheme.success,
            ),
          ),
        ],
      ),
    );
  }
}

class _MetaLine extends StatelessWidget {
  final IconData icon;
  final String text;

  const _MetaLine({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 14, color: AppTheme.textMuted),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12.5,
              color: AppTheme.textSecondary,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}

/// How the amount was arrived at.
///
/// Behind a toggle rather than always on: this is payroll mechanics, and a
/// worker checking that they were paid should not have to read past a line
/// about uncleared hours to find the number they came for.
class _Breakdown extends StatelessWidget {
  final PaystubPayrollSnapshot snapshot;
  final String currency;

  const _Breakdown({required this.snapshot, required this.currency});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: const BoxDecoration(
        color: AppTheme.surfaceAlt,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(15)),
        border: Border(top: BorderSide(color: AppTheme.divider)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _BreakdownHeading('EARNINGS'),
          const SizedBox(height: 9),
          _BreakdownLine(
            label: 'Earned this week',
            value: PayrollFormat.money(snapshot.grossPay, currency),
          ),
          if (snapshot.totalDeductions > 0) ...[
            const SizedBox(height: 7),
            _BreakdownLine(
              label: 'Processing fee',
              value:
                  '− ${PayrollFormat.money(snapshot.totalDeductions, currency)}',
              valueColor: AppTheme.textSecondary,
            ),
          ],
          const SizedBox(height: 9),
          const Divider(height: 1, color: AppTheme.cardBorder),
          const SizedBox(height: 9),
          _BreakdownLine(
            label: 'Amount paid to you',
            value: PayrollFormat.money(snapshot.netPay, currency),
            emphasise: true,
          ),

          const SizedBox(height: 16),
          const _BreakdownHeading('HOURS'),
          const SizedBox(height: 9),
          _BreakdownLine(
            label: 'Hours you logged',
            value: PayrollFormat.hoursWithUnit(snapshot.actualHours),
          ),
          if (snapshot.lostHours > 0) ...[
            const SizedBox(height: 7),
            _BreakdownLine(
              label: 'Lost Hours',
              value: PayrollFormat.hoursWithUnit(snapshot.lostHours),
              valueColor: AppTheme.textSecondary,
            ),
          ],
          const SizedBox(height: 7),
          _BreakdownLine(
            label: 'Hours paid',
            value: PayrollFormat.hoursWithUnit(snapshot.netHours),
          ),
          const SizedBox(height: 7),
          _BreakdownLine(
            label: 'Rate per hour',
            value: PayrollFormat.moneyRatePerHour(
              snapshot.effectiveHourlyRate,
              currency,
            ),
          ),
        ],
      ),
    );
  }
}

class _BreakdownHeading extends StatelessWidget {
  final String text;

  const _BreakdownHeading(this.text);

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 10,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.0,
        color: AppTheme.textMuted,
      ),
    );
  }
}

class _BreakdownLine extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;
  final bool emphasise;

  const _BreakdownLine({
    required this.label,
    required this.value,
    this.valueColor,
    this.emphasise = false,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: emphasise ? 13 : 12.5,
              fontWeight: emphasise ? FontWeight.w700 : FontWeight.w500,
              color: emphasise
                  ? AppTheme.textPrimary
                  : AppTheme.textSecondary,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Text(
          value,
          style: TextStyle(
            fontSize: emphasise ? 14.5 : 12.5,
            fontWeight: emphasise ? FontWeight.w800 : FontWeight.w700,
            color: valueColor ??
                (emphasise ? AppTheme.success : AppTheme.textPrimary),
            letterSpacing: emphasise ? -0.3 : 0,
          ),
        ),
      ],
    );
  }
}

class _EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;

  const _EmptyState({
    required this.icon,
    required this.title,
    required this.message,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 12),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppTheme.primary.withValues(alpha: 0.07),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 26, color: AppTheme.primary),
          ),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: AppTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 12.5,
              color: AppTheme.textSecondary,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}
