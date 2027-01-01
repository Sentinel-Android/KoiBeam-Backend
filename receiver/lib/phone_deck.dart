// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'kuma/keyboard_deck.dart';

/// A lease belongs to one visible deck. A stale dispose, including a change
/// between full screen and a side panel, cannot release the next deck.
class PhoneDeck extends StatefulWidget {
  const PhoneDeck({
    super.key,
    required this.session,
    required this.close,
    required this.send,
    required this.attach,
    required this.detach,
    required this.status,
    required this.route,
  });
  final int session, status, route;
  final VoidCallback close;
  final void Function(Object, Uint8List) send;
  final ValueChanged<Object> attach, detach;
  @override
  State<PhoneDeck> createState() => _PhoneDeckState();
}

class _PhoneDeckState extends State<PhoneDeck> {
  final lease = Object();
  @override
  void initState() {
    super.initState();
    widget.attach(lease);
  }

  @override
  void dispose() {
    widget.detach(lease);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final message = switch (widget.status) {
      1 => 'Select a text field on your phone.',
      2 => 'This action is unavailable in the current app.',
      3 => 'Allow brightness changes in KoiBeam on your phone first.',
      4 => 'Adaptive brightness is on. Use the phone for manual adjustment.',
      5 => 'Unlock the phone to use these controls.',
      6 => 'Enter passwords on the phone.',
      7 => 'Select KoiBeam keyboard on your phone, then tap a text field.',
      _ => '',
    };
    return KeyboardDeck(
      key: ValueKey(widget.route),
      session: widget.session,
      connected: widget.route != 1,
      onFrame: (frame) => widget.send(lease, frame),
      close: widget.close,
      feedback: switch (widget.route) {
        1 => 'Connecting USB keyboard…',
        2 => 'USB keyboard connected',
        3 when message.isEmpty =>
          'USB keyboard unavailable. Using Android controls.',
        _ => message,
      },
    );
  }
}

/// On connections without native HID, translate the shared KumaKeys report
/// into complete strokes, so a wireless disconnect cannot leave a key down.
/// The deck refreshes held frames every 200ms. Only repeat continuous keys.
class PhoneKeyEdges {
  final _next = <int, int>{};
  void clear() => _next.clear();
  List<Uint8List> commands(Uint8List frame, int now) {
    final out = <Uint8List>[];
    final mask = frame[8] | (frame[9] << 8);
    final modifiers = (frame[0] & 15) | (frame[0] >> 4);
    final present = <int>{};
    void edge(int key, List<int> command, bool repeat) {
      if (!present.add(key)) return;
      final next = _next[key];
      if (next != null && (!repeat || now < next)) return;
      _next[key] = now + (next == null ? 400 : 160);
      out.add(Uint8List.fromList(command));
    }

    for (final button in deviceBank) {
      if (button.stroke.consumer & mask != 0) {
        edge(256 + button.id, [
          1,
          button.id,
        ], const {1, 2, 14, 15}.contains(button.id));
      }
    }
    for (final usage in frame.skip(2).take(6)) {
      if (usage < 4 || usage > 82) continue;
      final shortcut = deviceBank
          .where(
            (button) =>
                button.stroke.usage == usage &&
                button.stroke.modifiers == modifiers,
          )
          .firstOrNull;
      if (shortcut != null) {
        edge(usage, [1, shortcut.id], false);
      } else {
        edge(
          usage,
          [2, usage, modifiers],
          (modifiers & 13) == 0 &&
              (usage <= 39 || usage == 42 || usage == 44 || usage >= 79),
        );
      }
    }
    _next.removeWhere((key, _) => !present.contains(key));
    return out;
  }
}
