import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/custom_button.dart';
import '../models/payment_record_model.dart';
import '../models/paystub_model.dart';
import '../utils/payroll_format.dart';

/// Captures how a worker was actually paid, then hands the detail back to the
/// caller to confirm — this is what turns a bookkeeping checkbox into a real
/// payment record and, from there, an issued paystub.
class MarkPaidDialog extends StatefulWidget {
  final String workerName;
  final PaystubPayrollSnapshot breakdown;

  /// ISO code the amounts are shown in — the same one the payslip will print.
  final String currency;

  const MarkPaidDialog({
    super.key,
    required this.workerName,
    required this.breakdown,
    this.currency = 'NGN',
  });

  /// Returns the captured detail, or null if cancelled.
  static Future<MarkPaidResult?> show(
    BuildContext context, {
    required String workerName,
    required PaystubPayrollSnapshot breakdown,
    String currency = 'NGN',
  }) {
    return showDialog<MarkPaidResult>(
      context: context,
      builder: (_) => MarkPaidDialog(
        workerName: workerName,
        breakdown: breakdown,
        currency: currency,
      ),
    );
  }

  @override
  State<MarkPaidDialog> createState() => _MarkPaidDialogState();
}

class MarkPaidResult {
  final PaymentMethod method;
  final DateTime paymentDate;
  final String referenceNumber;
  final String notes;

  const MarkPaidResult({
    required this.method,
    required this.paymentDate,
    this.referenceNumber = '',
    this.notes = '',
  });
}

class _MarkPaidDialogState extends State<MarkPaidDialog> {
  PaymentMethod _method = PaymentMethod.transfer;
  DateTime _paymentDate = DateTime.now();

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _paymentDate,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (picked != null) setState(() => _paymentDate = picked);
  }

  void _confirm() {
    Navigator.pop(
      context,
      MarkPaidResult(
        method: _method,
        paymentDate: _paymentDate,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppTheme.success.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.payments_rounded,
                      color: AppTheme.success,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Confirm Payment',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                        Text(
                          widget.workerName,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // The exact figures that will be printed on the payslip.
              _EarningsBreakdown(
                breakdown: widget.breakdown,
                currency: widget.currency,
              ),
              const SizedBox(height: 14),

              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: AppTheme.info.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Row(
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      size: 16,
                      color: AppTheme.info,
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'A paystub carrying these figures is issued as soon '
                        'as you confirm, and cannot be edited afterwards.',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppTheme.info,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              const Text(
                'Payment Method',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                  color: AppTheme.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              DropdownButtonFormField<PaymentMethod>(
                initialValue: _method,
                isExpanded: true,
                items: PaymentMethod.values
                    .map(
                      (m) => DropdownMenuItem(value: m, child: Text(m.label)),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _method = v);
                },
              ),
              const SizedBox(height: 14),

              const Text(
                'Payment Date',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                  color: AppTheme.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              InkWell(
                onTap: _pickDate,
                borderRadius: BorderRadius.circular(10),
                child: InputDecorator(
                  decoration: const InputDecoration(),
                  child: Row(
                    children: [
                      Text(DateFormat('dd MMM yyyy').format(_paymentDate)),
                      const Spacer(),
                      const Icon(
                        Icons.calendar_today_rounded,
                        size: 16,
                        color: AppTheme.textMuted,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 22),

              CustomButton(
                label: 'Confirm Payment',
                icon: Icons.check_circle_rounded,
                onPressed: _confirm,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The payslip's arithmetic, laid out the way the PDF lays it out:
/// gross, less each deduction, equals net.
///
/// The net shown here is the amount that will actually be transferred and
/// printed on the payslip — the two must never disagree, which is the whole
/// reason this breakdown is on the confirm dialog at all.
class _EarningsBreakdown extends StatelessWidget {
  final PaystubPayrollSnapshot breakdown;
  final String currency;

  const _EarningsBreakdown({required this.breakdown, required this.currency});

  @override
  Widget build(BuildContext context) {
    String cash(double v) => PayrollFormat.money(v, currency);

    final hasFee = breakdown.deductionFee > 0;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.surfaceAlt,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.cardBorder),
      ),
      child: Column(
        children: [
          // The hours being paid for, not the hours submitted — uncleared
          // hours are already excluded from the gross below, so showing the
          // submitted total here would not reconcile with it.
          _Line(
            label: 'Hours paid',
            value: PayrollFormat.hoursWithUnit(breakdown.netHours),
          ),
          const SizedBox(height: 7),
          _Line(label: 'Gross earnings', value: cash(breakdown.grossPay)),
          if (hasFee) ...[
            const SizedBox(height: 7),
            _Line(
              label: 'Deduction fee',
              value: '- ${cash(breakdown.deductionFee)}',
              color: AppTheme.warningDark,
            ),
          ],
          const Divider(height: 18, color: AppTheme.divider),
          _Line(
            label: 'Net pay',
            value: cash(breakdown.netPay),
            emphasise: true,
          ),
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  final String label;
  final String value;
  final Color? color;
  final bool emphasise;

  const _Line({
    required this.label,
    required this.value,
    this.color,
    this.emphasise = false,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: emphasise ? 13.5 : 12.5,
            fontWeight: emphasise ? FontWeight.w700 : FontWeight.w500,
            color: color ?? AppTheme.textSecondary,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: emphasise ? 15 : 12.5,
            fontWeight: emphasise ? FontWeight.w800 : FontWeight.w600,
            color: color ?? (emphasise ? AppTheme.success : AppTheme.textPrimary),
          ),
        ),
      ],
    );
  }
}
