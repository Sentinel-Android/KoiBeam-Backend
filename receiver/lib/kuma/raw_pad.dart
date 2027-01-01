// SPDX-License-Identifier: GPL-3.0-or-later
// Normalize unlabelled Gamepad API controls before the native neutral gate.
class RawFrame {
  final List<double> buttons, axes;
  RawFrame(this.buttons, this.axes);
  factory RawFrame.decode(Map data) {
    List<double> values(List list) => [
      for (final n in list) (n as num).toDouble(),
    ];
    return RawFrame(values(data['buttons']), values(data['axes']));
  }
  String get shape => '${buttons.length}.${axes.length}';
}

class Source {
  final String kind;
  final int index;
  final double rest, end;
  final int fallback;
  const Source(
    this.kind,
    this.index, [
    this.rest = 0,
    this.end = 1,
    this.fallback = -1,
  ]);
  List<Object> encode() => [kind, index, rest, end, fallback];
  factory Source.decode(List data, RawFrame frame) {
    final s = Source(
      data[0],
      data[1],
      (data[2] as num).toDouble(),
      (data[3] as num).toDouble(),
      data[4],
    );
    if (!['b', 'a', 'h'].contains(s.kind) ||
        s.index < 0 ||
        s.index >= (s.kind == 'b' ? frame.buttons : frame.axes).length ||
        s.fallback < -1 ||
        s.fallback >= frame.buttons.length ||
        !s.rest.isFinite ||
        !s.end.isFinite ||
        (s.kind == 'a' && (s.end - s.rest).abs() < .2) ||
        (s.kind == 'h' && ![0, 2, 4, 6].contains(s.end))) {
      throw const FormatException('Invalid controller input');
    }
    return s;
  }
  String get label => switch (kind) {
    'b' => 'Button ${index + 1}',
    'h' =>
      'Hat ${index + 1} · ${['Up', 'Right', 'Down', 'Left'][end.toInt() ~/ 2]}',
    _ => 'Axis ${index + 1} ${end > rest ? "+" : "−"}',
  };
  double read(RawFrame f) {
    if (kind == 'b') return f.buttons[index];
    final v = f.axes[index];
    if (kind == 'h') {
      // Chromium maps the eight compass directions to [-1,1].
      if (v.abs() > 1.001 || (v - rest).abs() < .02) return 0;
      final delta = (((v + 1) * 3.5).round() - end.toInt()) % 8;
      return delta == 7 || delta <= 1 ? 1 : 0;
    }
    final amount = ((v - rest) / (end - rest)).clamp(0.0, 1.0);
    if (fallback < 0) return amount;
    final digital = f.buttons[fallback];
    if (amount == 0) return digital;
    if (digital == 0 && amount > .5 && amount <= 128 / 255 + 1e-7) return .5;
    return amount;
  }
}

class RawLayout {
  static const names = [
    'South',
    'East',
    'West',
    'North',
    'L1',
    'R1',
    'L2',
    'R2',
    'Select',
    'Start',
    'L3',
    'R3',
    'Up',
    'Down',
    'Left',
    'Right',
    'Home',
    'Capture',
    'Left stick left',
    'Left stick right',
    'Left stick up',
    'Left stick down',
    'Right stick left',
    'Right stick right',
    'Right stick up',
    'Right stick down',
  ];
  final List<Source?> slots = List.filled(names.length, null);
  RawLayout();
  List<Object?> encode() => [for (final s in slots) s?.encode()];
  factory RawLayout.decode(List data, RawFrame frame) {
    if (data.length != names.length)
      throw const FormatException('Wrong slot count');
    final l = RawLayout();
    for (int i = 0; i < data.length; i++) {
      if (data[i] != null) l.slots[i] = Source.decode(data[i], frame);
    }
    return l;
  }
  List<double> sample(RawFrame f) {
    double value(int i) => slots[i]?.read(f) ?? 0;
    return [
      for (int i = 0; i < 17; i++) value(i),
      for (int i = 18; i < 26; i += 2) value(i + 1) - value(i),
      value(17),
    ];
  }

  // Infer common layouts once. Movement must never rearrange the axes.
  factory RawLayout.defaults(RawFrame f, String key, {bool? kuma}) {
    final l = RawLayout(), s = l.slots, a = f.axes, n = f.buttons.length;
    final observedHat = a.lastIndexWhere((v) => v.abs() > 1.01);
    final hat =
        observedHat < 0 &&
            a.length == 10 &&
            n == 16 &&
            (kuma ?? key.toLowerCase().contains('kumakeys'))
        ? 9
        : observedHat;
    final axes = [
      for (int i = 0; i < a.length; i++)
        if (i != hat) i,
    ];
    final triggers = axes.take(6).where((i) => i >= 2 && a[i] < -.9).toList();
    final named = key
        .toLowerCase()
        .replaceAll(RegExp('[^a-z]'), '')
        .contains('kumakeys');
    final gaps =
        kuma ??
        (n == 16 &&
            (named || (hat >= 0 && triggers.length == 2 && axes.length >= 6)));
    void button(int dest, int src) {
      if (src < n) s[dest] = Source('b', src);
    }

    if (gaps) {
      const bits = [0, 1, 3, 4, 6, 7, 8, 9, 10, 11, 13, 14];
      for (int i = 0; i < bits.length; i++) {
        button(i, bits[i]);
      }
      button(16, 12);
      button(17, 15);
    } else {
      for (int i = 0; i < 18; i++) {
        button(i, i);
      }
    }
    if (axes.length >= 6 && (triggers.length == 2 || gaps)) {
      final pair = triggers.length == 2
          ? triggers
          : [a.length == 10 ? 2 : 4, 5];
      for (int i = 0; i < 2; i++) {
        final axis = pair[i];
        final rest = a[axis] < -.9 ? -1.0 : 0.0;
        s[6 + i] = Source('a', axis, rest, 1, s[6 + i]?.index ?? -1);
        axes.remove(axis);
      }
    }
    for (int i = 0; i < 4 && i < axes.length; i++) {
      s[18 + 2 * i] = Source('a', axes[i], 0, -1);
      s[19 + 2 * i] = Source('a', axes[i]);
    }
    if (hat >= 0) {
      for (int i = 0; i < 4; i++) {
        s[12 + i] = Source(
          'h',
          hat,
          observedHat < 0 ? 9 / 7 : a[hat],
          const [0.0, 4.0, 6.0, 2.0][i],
        );
      }
    } else if (axes.length >= 6 && (gaps || n < 16)) {
      s[12] = Source('a', axes[5], 0, -1);
      s[13] = Source('a', axes[5]);
      s[14] = Source('a', axes[4], 0, -1);
      s[15] = Source('a', axes[4]);
    }
    return l;
  }

  static Source? detect(RawFrame base, RawFrame now, int slot) {
    if (base.shape != now.shape) return null;
    Source? button, axis;
    for (int i = 0; i < base.buttons.length; i++) {
      if (now.buttons[i] - base.buttons[i] > .5) {
        button = Source('b', i);
        break;
      }
    }
    double strength = .48;
    for (int i = 0; i < base.axes.length; i++) {
      final b = base.axes[i], v = now.axes[i];
      if (b.abs() > 1.01 && v.abs() <= 1.001) {
        final step = ((v + 1) * 3.5).round();
        if (step.isEven) return Source('h', i, b, step.toDouble());
        continue;
      }
      if ((v - b).abs() <= strength) continue;
      strength = (v - b).abs();
      final rest = b.abs() < .12
          ? 0.0
          : b < -.9
          ? -1.0
          : b > .9
          ? 1.0
          : b;
      axis = Source('a', i, rest, v > b ? 1 : -1);
    }
    return slot == 6 || slot == 7 || slot >= 18
        ? axis ?? button
        : button ?? axis;
  }
}
