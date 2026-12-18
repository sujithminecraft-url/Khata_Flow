import 'package:flutter/material.dart';

import 'app.dart';
import 'data/app_database.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final database = await AppDatabase.open();
    runApp(KhataFlowApp(database: database));
  } catch (error) {
    runApp(_DatabaseStartupFailure(error: error));
  }
}

class _DatabaseStartupFailure extends StatelessWidget {
  const _DatabaseStartupFailure({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'KhataFlow',
        home: Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: SelectableText('KhataFlow could not open its local database: $error'),
            ),
          ),
        ),
      );
}
