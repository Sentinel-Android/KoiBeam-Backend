// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:convert';

import '../lib/kuma/raw_pad.dart';

void check(bool ok) {
  if (!ok) throw StateError('Unexpected mapping');
}

void main() {
  for (final pair in [
    [2, 5],
    [4, 5],
  ]) {
    final a = List.filled(10, 0.0)
      ..[pair[0]] = -1
      ..[pair[1]] = -1
      ..[9] = 9 / 7;
    final b = List.filled(16, 0.0);
    final f = RawFrame(b, a);
    final layout = RawLayout.defaults(f, 'raw/1/KumaKeys');
    final copy = RawLayout.decode(jsonDecode(jsonEncode(layout.encode())), f);
    check(copy.sample(f).every((n) => n == 0));
    for (int i = 0; i < 16; i++) {
      b[i] = 1;
      final v = copy.sample(f);
      final dest = [0, 1, -1, 2, 3, -1, 4, 5, 6, 7, 8, 9, 16, 10, 11, 21][i];
      check(dest < 0 ? v.every((n) => n == 0) : v[dest] == 1);
      b[i] = 0;
    }
    for (int h = 0; h < 8; h++) {
      a[9] = h * 2 / 7 - 1;
      final v = copy.sample(f);
      check(v.sublist(12, 16).reduce((x, y) => x + y) == (h.isEven ? 1 : 2));
    }
    a[9] = 9 / 7;
    a[pair[0]] = 1 / 255;
    a[pair[1]] = .5;
    a[0] = -.5;
    a[pair[0] == 2 ? 3 : 2] = 1;
    var v = copy.sample(f);
    check(v[6] == .5 && v[7] == .75 && v[17] == -.5 && v[19] == 1);
  }
  final f = RawFrame(List.filled(23, 0), [0, 0, -1, 0]);
  final now = RawFrame(List.filled(23, 0)..[22] = 1, [0, 0, 1, 0]);
  final custom = RawLayout();
  custom.slots[0] = RawLayout.detect(f, now, 0);
  custom.slots[7] = RawLayout.detect(f, now, 7);
  check(custom.sample(f).every((v) => v == 0));
  check(custom.sample(now)[0] == 1 && custom.sample(now)[7] == 1);
  print(
    'PASS raw layouts, face buttons, gaps, capture, hat, trigger order, sticks and manual binding',
  );
}
