import 'package:flutter_test/flutter_test.dart';
import 'package:khata_flow/security/pin_service.dart';

void main() {
  test('PIN hashes are salted and verify only the matching PIN', () async {
    final service = PinService();
    final firstHash = await service.hashPin('1234');
    final secondHash = await service.hashPin('1234');

    expect(firstHash, isNot(secondHash));
    expect(await service.verifyPin('1234', firstHash), isTrue);
    expect(await service.verifyPin('4321', firstHash), isFalse);
    expect(await service.verifyPin('12', firstHash), isFalse);
  });

  test('PIN creation rejects values outside the supported numeric range', () async {
    expect(() => PinService().hashPin('abc1'), throwsFormatException);
    expect(() => PinService().hashPin('123'), throwsFormatException);
  });
}
