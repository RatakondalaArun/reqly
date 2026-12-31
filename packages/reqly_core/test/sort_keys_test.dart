import 'dart:math';

import 'package:reqly_core/reqly_core.dart';
import 'package:test/test.dart';

void main() {
  test('between empty bounds and at the ends', () {
    expect(SortKeys.between(null, null), 'm');
    final first = SortKeys.between(null, 'm');
    final last = SortKeys.between('m', null);
    expect(first.compareTo('m'), lessThan(0));
    expect(last.compareTo('m'), greaterThan(0));
  });

  test('many inserts into the same gap stay ordered', () {
    var lo = 'a';
    const hi = 'b';
    for (var i = 0; i < 200; i++) {
      final k = SortKeys.between(lo, hi);
      expect(lo.compareTo(k), lessThan(0), reason: '$lo < $k');
      expect(k.compareTo(hi), lessThan(0), reason: '$k < $hi');
      lo = k;
    }
    var up = 'b';
    for (var i = 0; i < 200; i++) {
      final k = SortKeys.between('a', up);
      expect('a'.compareTo(k), lessThan(0));
      expect(k.compareTo(up), lessThan(0));
      up = k;
    }
  });

  test('adjacent and prefix keys', () {
    for (final (a, b) in [('a', 'a1'), ('a0z', 'a1'), ('az', 'b'), ('m', 'm01'), ('', 'z'), ('y', 'z')]) {
      final k = SortKeys.between(a.isEmpty ? null : a, b);
      expect(k.compareTo(b), lessThan(0), reason: '$a | $k | $b');
      if (a.isNotEmpty) expect(a.compareTo(k), lessThan(0), reason: '$a | $k | $b');
      expect(k.endsWith('0'), isFalse);
    }
  });

  test('random inserts keep a consistent order', () {
    final rnd = Random(7);
    final keys = <String>[SortKeys.initial];
    for (var i = 0; i < 500; i++) {
      final at = rnd.nextInt(keys.length + 1);
      final k = SortKeys.between(at == 0 ? null : keys[at - 1], at == keys.length ? null : keys[at]);
      keys.insert(at, k);
    }
    expect([...keys]..sort(), keys);
    expect(keys.toSet().length, keys.length);
  });

  test('sequence and bad bounds', () {
    final seq = SortKeys.sequence(5);
    expect([...seq]..sort(), seq);
    expect(() => SortKeys.between('b', 'a'), throwsArgumentError);
  });
}
