import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khata_flow/data/shop_profile_repository.dart';
import 'package:khata_flow/screens/onboarding/shop_profile_screen.dart';
import 'package:khata_flow/security/pin_service.dart';

void main() {
  testWidgets('Shop Profile form renders with Material localizations', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ShopProfileScreen(
          pinService: PinService(),
          onSaved: (ShopProfile _) {},
        ),
      ),
    );

    expect(find.text('Shop Name'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
