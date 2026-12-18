import 'package:flutter_test/flutter_test.dart';
import 'package:khata_flow/data/part_number_normalizer.dart';

void main() {
  test('trims input, uppercases letters, and removes separators', () {
    expect(normalizePartNumber('  ab-12 / c  '), 'AB12C');
  });

  test('rejects values containing no ASCII letters or digits', () {
    expect(
      () => normalizePartNumber(' - / '),
      throwsA(isA<FormatException>()),
    );
  });
}
