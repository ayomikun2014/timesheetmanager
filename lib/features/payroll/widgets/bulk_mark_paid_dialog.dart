import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/custom_button.dart';
import '../models/payment_record_model.dart';
import '../models/payroll_models.dart';
import '../utils/payroll_format.dart';

class BulkMarkPaidResult {
  final List<PayrollEmployeeResult> selectedRows;
  final PaymentMethod method;
  final DateTime paymentDate;

  const BulkMarkPaidResult({
    required this.selectedRows,
    required this.method,
    required this.paymentDate,
  });
}

class BulkMarkPaidDialog extends StatefulWidget {
  final List<PayrollEmployeeResult> unpaidRows;

  /// ISO code the amounts are shown in — the same one the payslips will print.
  final String currency;

  const BulkMarkPaidDialog({
    super.key,
    required this.unpaidRows,
    this.currency = 'NGN',
  });

  static Future<BulkMarkPaidResult?> show(
    BuildContext context, {
    required List<PayrollEmployeeResult> unpaidRows,
    String currency = 'NGN',
  }) {
    return showDialog<BulkMarkPaidResult>(
      context: context,
      builder: (_) =>
          BulkMarkPaidDialog(unpaidRows: unpaidRows, currency: currency),
    );
  }

  @override
  State<BulkMarkPaidDialog> createState() => _BulkMarkPaidDialogState();
}

class _BulkMarkPaidDialogState extends State<BulkMarkPaidDialog> {
  late final Set<String> _selectedWorkerIds;
  PaymentMethod _method = PaymentMethod.transfer;
  DateTime _paymentDate = DateTime.now();

  @override
  void initState() {
    super.initState();
    // Default to selecting all unpaid workers
    _selectedWorkerIds = widget.unpaidRows.map((r) => r.workerId).toSet();
  }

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
    final selectedRows = widget.unpaidRows
        .where((r) => _selectedWorkerIds.contains(r.workerId))
        .toList();

    if (selectedRows.isEmpty) return;

    Navigator.pop(
      context,
      BulkMarkPaidResult(
        selectedRows: selectedRows,
        method: _method,
        paymentDate: _paymentDate,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    String cash(double v) => PayrollFormat.money(v, widget.currency);

    final selectedRows = widget.unpaidRows
        .where((r) => _selectedWorkerIds.contains(r.workerId))
        .toList();

    final totalGross = selectedRows.fold<double>(0, (sum, r) => sum + r.salary);
    final totalDeductions = selectedRows.fold<double>(
      0,
      (sum, r) => sum + r.deductionFee,
    );
    final totalNet = selectedRows.fold<double>(
      0,
      (sum, r) => sum + r.netPayable,
    );

    final allSelected =
        _selectedWorkerIds.length == widget.unpaidRows.length &&
        widget.unpaidRows.isNotEmpty;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 580, maxHeight: 720),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppTheme.success.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.done_all_rounded,
                      color: AppTheme.success,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Bulk Mark Paid',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                        Text(
                          'Select workers and record payments for all',
                          style: TextStyle(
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
              const SizedBox(height: 16),

              // Scrollable content
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Select All Header
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.surfaceAlt,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppTheme.cardBorder),
                        ),
                        child: Row(
                          children: [
                            Checkbox(
                              value: allSelected,
                              activeColor: AppTheme.primary,
                              onChanged: (v) {
                                setState(() {
                                  if (v == true) {
                                    _selectedWorkerIds.addAll(
                                      widget.unpaidRows.map((r) => r.workerId),
                                    );
                                  } else {
                                    _selectedWorkerIds.clear();
                                  }
                                });
                              },
                            ),
                            Text(
                              'Select All Workers (${_selectedWorkerIds.length}/${widget.unpaidRows.length})',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),

                      // Worker List
                      Container(
                        constraints: const BoxConstraints(maxHeight: 180),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppTheme.cardBorder),
                        ),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: widget.unpaidRows.length,
                          separatorBuilder:
                              (_, _) => const Divider(
                                height: 1,
                                color: AppTheme.cardBorder,
                              ),
                          itemBuilder: (ctx, idx) {
                            final row = widget.unpaidRows[idx];
                            final selected = _selectedWorkerIds.contains(
                              row.workerId,
                            );

                            return CheckboxListTile(
                              dense: true,
                              value: selected,
                              activeColor: AppTheme.primary,
                              title: Text(
                                row.workerName,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                ),
                              ),
                              subtitle: Text(
                                '${PayrollFormat.hoursWithUnit(row.netHours)} • Gross: ${cash(row.salary)}',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                              secondary: Text(
                                cash(row.netPayable),
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                  color: AppTheme.success,
                                ),
                              ),
                              onChanged: (v) {
                                setState(() {
                                  if (v == true) {
                                    _selectedWorkerIds.add(row.workerId);
                                  } else {
                                    _selectedWorkerIds.remove(row.workerId);
                                  }
                                });
                              },
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Live Summary Box
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppTheme.primary.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: AppTheme.primary.withValues(alpha: 0.2),
                          ),
                        ),
                        child: Column(
                          children: [
                            _SummaryLine(
                              label: 'Selected Workers',
                              value: '${selectedRows.length}',
                            ),
                            const SizedBox(height: 6),
                            _SummaryLine(
                              label: 'Total Gross Salary',
                              value: cash(totalGross),
                            ),
                            const SizedBox(height: 6),
                            _SummaryLine(
                              label: 'Total Deductions',
                              value:
                                  '- ${cash(totalDeductions)}',
                              color: AppTheme.warningDark,
                            ),
                            const Divider(height: 16, color: AppTheme.divider),
                            _SummaryLine(
                              label: 'Total Net Payment',
                              value: cash(totalNet),
                              emphasise: true,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Form Fields
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final useWrap = constraints.maxWidth < 400;
                          if (useWrap) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Payment Method',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 12.5,
                                    color: AppTheme.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                DropdownButtonFormField<PaymentMethod>(
                                  initialValue: _method,
                                  isExpanded: true,
                                  items:
                                      PaymentMethod.values
                                          .map(
                                            (m) => DropdownMenuItem(
                                              value: m,
                                              child: Text(m.label),
                                            ),
                                          )
                                          .toList(),
                                  onChanged: (v) {
                                    if (v != null) setState(() => _method = v);
                                  },
                                ),
                                const SizedBox(height: 12),
                                const Text(
                                  'Payment Date',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 12.5,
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
                                        Expanded(
                                          child: Text(
                                            DateFormat(
                                              'dd MMM yyyy',
                                            ).format(_paymentDate),
                                            style: const TextStyle(
                                              fontSize: 13,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        const Icon(
                                          Icons.calendar_today_rounded,
                                          size: 16,
                                          color: AppTheme.textMuted,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            );
                          }
                          return Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Payment Method',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 12.5,
                                        color: AppTheme.textSecondary,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    DropdownButtonFormField<PaymentMethod>(
                                      initialValue: _method,
                                      isExpanded: true,
                                      items:
                                          PaymentMethod.values
                                              .map(
                                                (m) => DropdownMenuItem(
                                                  value: m,
                                                  child: Text(m.label),
                                                ),
                                              )
                                              .toList(),
                                      onChanged: (v) {
                                        if (v != null) setState(() => _method = v);
                                      },
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Payment Date',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 12.5,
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
                                            Expanded(
                                              child: Text(
                                                DateFormat(
                                                  'dd MMM yyyy',
                                                ).format(_paymentDate),
                                                style: const TextStyle(
                                                  fontSize: 13,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            const Icon(
                                              Icons.calendar_today_rounded,
                                              size: 16,
                                              color: AppTheme.textMuted,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),

              CustomButton(
                label:
                    'Confirm Payment for ${selectedRows.length} Worker${selectedRows.length == 1 ? '' : 's'}',
                icon: Icons.check_circle_rounded,
                onPressed: selectedRows.isEmpty ? null : _confirm,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SummaryLine extends StatelessWidget {
  final String label;
  final String value;
  final Color? color;
  final bool emphasise;

  const _SummaryLine({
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
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: emphasise ? 13.5 : 12.5,
              fontWeight: emphasise ? FontWeight.w700 : FontWeight.w500,
              color: color ?? AppTheme.textSecondary,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          style: TextStyle(
            fontSize: emphasise ? 15 : 12.5,
            fontWeight: emphasise ? FontWeight.w800 : FontWeight.w600,
            color:
                color ??
                (emphasise ? AppTheme.success : AppTheme.textPrimary),
          ),
        ),
      ],
    );
  }
}
