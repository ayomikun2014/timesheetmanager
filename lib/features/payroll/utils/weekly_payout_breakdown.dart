import '../models/paystub_model.dart';

/// One week's share of the total paid out.
class WeekPayout {
  final String weekId;
  final double amount;

  const WeekPayout({required this.weekId, required this.amount});
}

/// How much has actually been paid out, split by week.
///
/// Two collections have to agree for a figure to be real, and they are
/// deliberately kept apart:
///
///  * `paymentStatus/{weekId}.paidWorkerIds` is the only authority on *whether*
///    someone is currently paid. Un-marking a payment leaves the paystub in
///    place on purpose (paystubs are a historical record), so the presence of a
///    paystub is not by itself evidence that money moved.
///  * The paystub is the only record of *how much* — [PaymentRecordModel] has
///    no amount field.
///
/// Weeks are taken from the payment records rather than from work submissions:
/// a week whose submissions were later deleted still had money leave the
/// account, and sourcing the week list from submissions silently dropped it.
class WeeklyPayoutBreakdown {
  /// Weeks that paid out something, newest first.
  final List<WeekPayout> weeks;

  final double grandTotal;

  /// Workers marked paid whose paystub is missing, so their amount is
  /// unknowable. Counted rather than treated as zero, because a zero would
  /// quietly understate [grandTotal] with nothing on screen to explain it.
  final int unaccountedWorkers;

  const WeeklyPayoutBreakdown({
    required this.weeks,
    required this.grandTotal,
    required this.unaccountedWorkers,
  });

  factory WeeklyPayoutBreakdown.from({
    required Map<String, Set<String>> paidWorkerIdsByWeek,
    required Iterable<PaystubModel> paystubs,
  }) {
    final byWorkerWeek = <String, PaystubModel>{
      for (final p in paystubs) '${p.weekId}|${p.workerId}': p,
    };

    final weeks = <WeekPayout>[];
    var grandTotal = 0.0;
    var unaccounted = 0;

    final weekIds = paidWorkerIdsByWeek.keys.toList()
      ..sort((a, b) => b.compareTo(a));

    for (final weekId in weekIds) {
      final workerIds = paidWorkerIdsByWeek[weekId] ?? const <String>{};
      if (workerIds.isEmpty) continue;

      var payout = 0.0;
      for (final workerId in workerIds) {
        final paystub = byWorkerWeek['$weekId|$workerId'];
        if (paystub == null) {
          unaccounted++;
          continue;
        }
        payout += paystub.payrollSnapshot.netPay;
      }

      if (payout <= 0) continue;

      weeks.add(WeekPayout(weekId: weekId, amount: payout));
      grandTotal += payout;
    }

    return WeeklyPayoutBreakdown(
      weeks: weeks,
      grandTotal: grandTotal,
      unaccountedWorkers: unaccounted,
    );
  }
}
