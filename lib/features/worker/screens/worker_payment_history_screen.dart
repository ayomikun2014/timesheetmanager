import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../auth/providers/auth_provider.dart';
import '../widgets/payment_history_card.dart';

/// Every payment the worker has received, each with its paystub to download.
///
/// A section of its own rather than a card buried in Settings: it is the
/// record of money received, which is what a worker actually comes looking
/// for, and it is where the payment notification now sends them.
class WorkerPaymentHistoryScreen extends StatelessWidget {
  const WorkerPaymentHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final worker = context.watch<AuthProvider>().currentWorker;

    if (worker == null) {
      return const Center(child: CircularProgressIndicator());
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: PaymentHistoryCard(workerId: worker.workerId),
        ),
      ),
    );
  }
}
