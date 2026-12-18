import 'package:flutter/material.dart';

class HelpScreen extends StatelessWidget {
  const HelpScreen({super.key});

  static const _topics = [
    (
      'Where is my data stored?',
      'Shop settings are stored in a SQLite database in this device’s private application data directory. Phase 1 does not sync data to a cloud service.',
    ),
    (
      'What do the PIN roles do?',
      'Owner PIN unlocks owner-only financial visibility. Staff PIN hides purchase cost and profit margins. Lock the app to switch roles.',
    ),
    (
      'How do I change the appearance?',
      'Open Settings and choose Light, Dark, or System under Appearance.',
    ),
    (
      'How are upgrades handled?',
      'The database starts at schema version 1. Future schema changes are additive; existing tables are preserved.',
    ),
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Help & Troubleshooting')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            for (final topic in _topics)
              Card(
                child: ExpansionTile(
                  title: Text(topic.$1),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(topic.$2)),
                    ),
                  ],
                ),
              ),
          ],
        ),
      );
}
