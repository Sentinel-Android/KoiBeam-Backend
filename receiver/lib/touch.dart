import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'kuma/channel.dart';
import 'web_support.dart' show transformVideo;

enum FingerMode { direct, trackpad, zoom }

Uint8List contacts(Map<int, Offset> points) {
  final b = ByteData(points.length * 5);
  int i = 0;
  for (final entry in points.entries) {
    b.setUint8(i, entry.key);
    b.setUint16(i + 1, (entry.value.dx.clamp(0, 1) * 65535).round());
    b.setUint16(i + 3, (entry.value.dy.clamp(0, 1) * 65535).round());
    i += 5;
  }
  return b.buffer.asUint8List();
}

Uint8List mouseReport(Offset delta, int wheel, int buttons) {
  return (ByteData(7)
        ..setInt16(0, delta.dx.round().clamp(-32767, 32767))
        ..setInt16(2, delta.dy.round().clamp(-32767, 32767))
        ..setInt16(4, wheel.clamp(-32767, 32767))
        ..setUint8(6, buttons))
      .buffer
      .asUint8List();
}

class TouchPlane extends StatefulWidget {
  const TouchPlane({
    super.key,
    required this.texture,
    required this.mode,
    required this.enabled,
    required this.send,
    required this.android,
  });
  final int texture;
  final FingerMode mode;
  final bool enabled, android;
  final Report send;
  @override
  State<TouchPlane> createState() => _TouchPlaneState();
}

class _TouchPlaneState extends State<TouchPlane> with WidgetsBindingObserver {
  final matrix = TransformationController();
  final active = <int, Offset>{};
  final slots = <int, int>{};
  final origin = <int, Offset>{};
  int maximum = 0, buttons = 0;
  bool moved = false;
  Timer? longPress, beat;
  Offset motion = Offset.zero;
  Duration? downTime;
  void clear() {
    longPress?.cancel();
    if (active.isNotEmpty || buttons != 0) {
      if (widget.mode == FingerMode.trackpad) {
        widget.send(70, mouseReport(Offset.zero, 0, 0));
      } else {
        widget.send(widget.android ? 69 : 68, Uint8List(0));
      }
    }
    active.clear();
    origin.clear();
    slots.clear();
    buttons = 0;
    maximum = 0;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    matrix.addListener(() {
      if (!mounted || !context.size!.isFinite) return;
      final m = matrix.value;
      final scale = m.storage[0];
      final size = context.size!;
      transformVideo(scale, m.storage[12] + (scale-1)*size.width/2,
        m.storage[13] + (scale-1)*size.height/2);
    });
    beat = Timer.periodic(const Duration(milliseconds: 180), (_) {
      if (!widget.enabled) return;
      if (widget.mode == FingerMode.direct && active.isNotEmpty) direct();
      if (buttons != 0) mouse();
    });
  }

  @override
  void didUpdateWidget(TouchPlane old) {
    super.didUpdateWidget(old);
    if (old.mode != widget.mode || old.enabled != widget.enabled) {
      longPress?.cancel();
      if (old.enabled && old.mode != FingerMode.zoom) {
        if (old.mode == FingerMode.trackpad) {
          old.send(70, mouseReport(Offset.zero, 0, 0));
        } else {
          old.send(old.android ? 69 : 68, Uint8List(0));
        }
      }
      active.clear();
      slots.clear();
      origin.clear();
      buttons = 0;
      maximum = 0;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) clear();
  }

  @override
  void didChangeMetrics() {
    clear();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    beat?.cancel();
    clear();
    matrix.dispose();
    super.dispose();
  }

  void mouse([Offset delta = Offset.zero, int wheel = 0]) =>
      widget.send(70, mouseReport(delta, wheel, buttons));
  void direct() {
    final size = context.size!;
    final points = <int, Offset>{};
    for (final e in active.entries) {
      final p = matrix.toScene(e.value);
      points[slots[e.key]!] = Offset(p.dx / size.width, p.dy / size.height);
    }
    widget.send(widget.android ? 69 : 68, contacts(points));
  }

  void down(PointerDownEvent e) {
    if (active.length >= 10) return;
    if (active.isEmpty) {
      moved = false;
      maximum = 0;
      motion = Offset.zero;
      downTime = e.timeStamp;
    }
    active[e.pointer] = origin[e.pointer] = e.localPosition;
    slots[e.pointer] = List.generate(
      10,
      (i) => i,
    ).firstWhere((i) => !slots.containsValue(i));
    if (active.length > maximum) maximum = active.length;
    if (widget.mode == FingerMode.direct) {
      direct();
      return;
    }
    longPress?.cancel();
    if (maximum == 1) {
      longPress = Timer(const Duration(milliseconds: 370), () {
        if (!moved && active.length == 1) {
          buttons = 1;
          mouse();
          HapticFeedback.selectionClick();
        }
      });
    }
  }

  void move(PointerMoveEvent e) {
    if (!active.containsKey(e.pointer)) return;
    final old = active[e.pointer]!;
    active[e.pointer] = e.localPosition;
    if (widget.mode == FingerMode.direct) {
      direct();
      return;
    }
    final delta = (e.localPosition - old) / active.length.toDouble();
    motion += delta;
    if ((e.localPosition - origin[e.pointer]!).distance > 4) moved = true;
    if (moved) longPress?.cancel();
    if (maximum != active.length || (!moved && buttons == 0)) return;
    if (maximum == 1) {
      mouse(delta * (1.35 + delta.distance.clamp(0, 12) * .10));
    } else if (maximum == 2) {
      mouse(Offset.zero, (-delta.dy * 5).round());
    }
  }

  void shortcut(int modifier, int key) {
    widget.send(64, Uint8List.fromList([modifier, 0, key, 0, 0, 0, 0, 0]));
    widget.send(64, Uint8List(8));
  }

  void up(PointerUpEvent e) {
    if (active.remove(e.pointer) == null) return;
    slots.remove(e.pointer);
    origin.remove(e.pointer);
    if (widget.mode == FingerMode.direct) {
      direct();
      return;
    }
    longPress?.cancel();
    if (active.isNotEmpty) return;
    if (buttons != 0) {
      buttons = 0;
      mouse();
      return;
    }
    if (maximum == 3 && motion.distance > 45) {
      if (motion.dy.abs() > motion.dx.abs()) {
        shortcut(8, motion.dy < 0 ? 43 : 7);
      } else {
        shortcut(9, motion.dx < 0 ? 80 : 79);
      }
    } else if (!moved && (e.timeStamp - downTime!).inMilliseconds < 350) {
      buttons = maximum == 1
          ? 1
          : maximum == 2
          ? 2
          : 4;
      mouse();
      buttons = 0;
      mouse();
    }
  }

  @override
  Widget build(BuildContext context) {
    final zoom = widget.mode == FingerMode.zoom && widget.enabled;
    final picture = InteractiveViewer(
      transformationController: matrix,
      panEnabled: zoom,
      scaleEnabled: zoom,
      minScale: 1,
      maxScale: 5,
      child: SizedBox.expand(
        child: const ColoredBox(color: Colors.transparent),
      ),
    );
    if (zoom) {
      return GestureDetector(
        onDoubleTap: () => matrix.value = Matrix4.identity(),
        child: picture,
      );
    }
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: widget.enabled ? down : null,
      onPointerMove: widget.enabled ? move : null,
      onPointerUp: widget.enabled ? up : null,
      onPointerCancel: (_) => clear(),
      child: IgnorePointer(child: picture),
    );
  }
}

Future<void> guide(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(22, 0, 22, 28),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Touch on Windows', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 14),
        for (final item in const [
          (
            'Direct',
            'Tap to select, press and hold for a context menu, or drag to move. Try a two-finger pinch or rotation in apps that support Windows touch.',
          ),
          (
            'Trackpad',
            'Move with one finger. Tap to click, hold then slide to drag. Tap with two fingers to right-click, or slide two fingers to scroll. A three-finger tap clicks the middle button.',
          ),
          (
            'Three-finger swipes',
            'In Trackpad, swipe up for Task View, down for the desktop, or left and right to switch Windows desktops.',
          ),
          (
            'Zoom',
            'Pinch and pan the picture on this device. Double-tap to reset. Switch to Direct to tap the magnified area.',
          ),
          (
            'KumaKeys',
            'Turn on the controller to place buttons over the picture. Gestures start in the open space between controls.',
          ),
        ]) ...[
          Text(item.$1, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(item.$2),
          const SizedBox(height: 16),
        ],
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
      ],
    ),
  ),
);
