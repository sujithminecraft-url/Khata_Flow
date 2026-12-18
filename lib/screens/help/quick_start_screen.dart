import 'package:flutter/material.dart';

class QuickStartScreen extends StatelessWidget {
  const QuickStartScreen({super.key, this.onContinue});

  final VoidCallback? onContinue;

  static const _steps = [
    (
      'Enter parts once',
      'Use the exact part number when adding stock. KhataFlow’s inventory schema keeps a unique normalized part number so later duplicate prevention can build on it.',
      Icons.inventory_2_outlined,
    ),
    (
      'Start billing with the part number',
      'Part-number-first billing is the quickest way to identify the right spare part. Billing workflows will be added in a later phase.',
      Icons.receipt_long_outlined,
    ),
    (
      'Keep an eye on credit',
      'Record due dates and review overdue balances regularly. Credit alarms are part of a later billing phase.',
      Icons.notifications_active_outlined,
    ),
    (
      'Work offline; sync later',
      'Your Phase 1 shop profile and settings are stored locally. Cloud sync is planned for a later phase; no data is uploaded by this version.',
      Icons.cloud_sync_outlined,
    ),
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Quick-Start Guide')),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text('A quick tour of KhataFlow',
                style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 12),
            for (var index = 0; index < _steps.length; index++)
              Card(
                child: ListTile(
                  leading: CircleAvatar(child: Icon(_steps[index].$3)),
                  title: Text('${index + 1}. ${_steps[index].$1}'),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(_steps[index].$2),
                  ),
                ),
              ),
            if (onContinue != null) ...[
              const SizedBox(height: 12),
              FilledButton(
                  onPressed: onContinue,
                  child: const Text('Continue to PIN lock')),
            ],
          ],
        ),
      );
}
