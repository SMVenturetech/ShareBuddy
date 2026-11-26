import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_split/utils/split_utils.dart';

void main() {
  test('calculateEqualSplits distributes remainder cents deterministically', () {
    final splits = calculateEqualSplits(1000, ['u1', 'u2', 'u3']);
    expect(splits['u1'], 334);
    expect(splits['u2'], 333);
    expect(splits['u3'], 333);
    expect(splits.values.reduce((a, b) => a + b), 1000);
  });

  test('calculatePercentageSplits sums exactly to total cents', () {
    final splits = calculatePercentageSplits(1001, {'u1': 50.0, 'u2': 30.0, 'u3': 20.0});
    expect(splits.values.reduce((a, b) => a + b), 1001);
  });
}
