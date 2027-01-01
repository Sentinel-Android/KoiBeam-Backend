import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'kuma/channel.dart';
import 'kuma/controller_controls.dart';
import 'kuma/controller_model.dart';
import 'kuma/live_view.dart';
import 'kuma/layout_modes.dart';

import 'package:flutter/foundation.dart';

import 'web_support.dart';
import 'kuma/keyboard_deck.dart';
import 'touch.dart';

class MappingPage extends StatelessWidget {
  const MappingPage({super.key, required this.view, this.nativePad = false});
  final bool nativePad;
  final ValueListenable<CastView?>? view;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: BackButton(
        onPressed: () {
          final nav = Navigator.of(context);
          if (ModalRoute.of(context)?.isCurrent == true && nav.canPop()) {
            nav.pop();
          }
        },
      ),
      title: const Text('KumaKeys'),
    ),
    body: SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 780),
            child: ControllerPanel(
              connected: false,
              onEnter: () {},
              view: view,
              nativePad: nativePad,
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> keyboard(BuildContext context, Report send) async {
  CastControls.session++;
  CastControls.keyboard = send;
  try {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (c) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
        child: SingleChildScrollView(
          child: KeyboardDeck(connected: true, session: CastControls.session),
        ),
      ),
    );
  } finally {
    CastControls.keyboard = null;
    send(72, Uint8List(0));
  }
}

// Convert a *mapped* gamepad report into the corresponding actions. Reuse
// the profile keyboard bindings as the fallback when the PC has no virtual pad.
Map<String, double> actions(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  final buttons = data.getUint16(0, Endian.little);
  final state = <String, double>{};
  for (final e in buttonBits.entries) {
    if ((buttons & (1 << e.value)) != 0) state[e.key] = 1;
  }
  final d = bytes[2];
  if (d == 7 || d == 0 || d == 1) state['up'] = 1;
  if (d >= 1 && d <= 3) state['right'] = 1;
  if (d >= 3 && d <= 5) state['down'] = 1;
  if (d >= 5 && d <= 7) state['left'] = 1;
  for (int i = 0; i < 4; i++) {
    final v = data.getInt16(3 + 2 * i, Endian.little) / 32767;
    final stick = i < 2 ? 'left' : 'right';
    final direction = i.isEven
        ? (v < 0 ? 'Left' : 'Right')
        : (v < 0 ? 'Up' : 'Down');
    if (v.abs() > .01) state[stick + direction] = v.abs();
  }
  return state;
}

Uint8List mappedKeys(ControllerProfile p, Map<String, double> pressed) {
  final keys = <int>{};
  final out = Uint8List(8);
  for (final entry in pressed.entries) {
    if (entry.value < .35) continue;
    final binding = p.bindings[entry.key];
    if (binding == null) continue;
    out[0] |= binding.modifiers;
    if (binding.usage > 0) keys.add(binding.usage);
  }
  if (keys.length > 6) {
    out.fillRange(2, 8, 1);
  } else {
    out.setAll(2, keys);
  }
  return out;
}

Map<int, Offset> screenActions(
  ControllerProfile p,
  Map<String, double> pressed,
  Size surface,
) {
  final landscape = surface.width > surface.height;
  final layout = landscape ? p.landscape : p.portrait;
  final points = <int, Offset>{};
  if (surface.isEmpty ||
      (!landscape && p.style == 'Strato' && !p.portraitConfigured)) {
    return points;
  }
  // Use the same art bounds as the interactive canvas. Citra stores a corner
  // and Strato anchors the overlay to the bottom of a landscape display.
  Offset? position(String id, [double x = 0, double y = 0]) {
    final c = layout[id];
    if (c == null ||
        !c.visible ||
        !modePositions(p.style, landscape).containsKey(id)) {
      return null;
    }
    final scale =
        c.scale * (p.style == 'Strato' ? 1 : (p.overlayScale + 50) / 100);
    final size = modeSize(p.style, id, surface, scale);
    final center = modeRect(p.style, c.x, c.y, surface, size).center;
    return Offset(
      (center.dx + size.width * x) / surface.width,
      (center.dy + size.height * y) / surface.height,
    );
  }

  for (final id in allActions) {
    if ((pressed[id] ?? 0) < .5 || directionActions.take(8).contains(id)) {
      continue;
    }
    final point = position(id);
    if (point != null) points[allActions.indexOf(id) + 10] = point;
  }
  double difference(String a, String b) =>
      (pressed[a] ?? 0) - (pressed[b] ?? 0);
  final dx = difference('right', 'left'), dy = difference('down', 'up');
  if (dx != 0 || dy != 0) {
    final point = position('dpad', .32 * dx, .32 * dy);
    if (point != null) points[60] = point;
  }
  for (final stick in ['left', 'right']) {
    final x = difference('${stick}Right', '${stick}Left');
    final y = difference('${stick}Down', '${stick}Up');
    if (x.abs() + y.abs() > .01) {
      final point = position('${stick}Stick', .38 * x, .38 * y);
      if (point != null) points[stick == 'left' ? 65 : 66] = point;
    }
  }
  return points;
}

class KoiOverlay extends StatefulWidget {
  const KoiOverlay({
    super.key,
    required this.android,
    required this.send,
    required this.edit,
    this.nativePad = false,
    this.hideOverlays = false,
  });
  final bool android, nativePad, hideOverlays;
  final Report send;
  final VoidCallback edit;
  @override
  State<KoiOverlay> createState() => _KoiOverlayState();
}

class _KoiOverlayState extends State<KoiOverlay> with WidgetsBindingObserver {
  ControllerInput? input;
  Timer? beat;
  final starting = <int, Timer>{};
  Set<int> held = {};
  void cancelMoves() {
    for (final task in starting.values) {
      task.cancel();
    }
    starting.clear();
    held = {};
  }

  void sendTouch(ControllerInput i, Uint8List packet) {
    final points = screenActions(i.profile, actions(packet), surface);
    for (final id in held.difference(points.keys.toSet())) {
      starting.remove(id)?.cancel();
    }
    final layout = surface.width > surface.height
        ? i.profile.landscape
        : i.profile.portrait;
    for (final id in points.keys.toList()) {
      final stick = id == 65 || id == 66;
      final name = stick
          ? (id == 65 ? 'leftStick' : 'rightStick')
          : id == 60
          ? 'dpad'
          : allActions[id - 10];
      final end = layout[name]?.dragEnd;
      if (!stick && end == null) continue;
      if (!held.contains(id)) {
        starting[id] = Timer(const Duration(milliseconds: 42), () {
          starting.remove(id);
          if (mounted && active && held.contains(id)) report();
        });
      }
      if (starting.containsKey(id)) {
        final center = actionRect(i.profile, name, surface).center;
        points[id] = Offset(
          center.dx / surface.width,
          center.dy / surface.height,
        );
      } else if (end != null && !stick) {
        points[id] = Offset(end.$1, end.$2);
      }
    }
    held = points.keys.toSet();
    widget.send(68, contacts(points));
  }

  String? error;
  bool active = true;
  final focus = FocusNode(debugLabel: 'KumaKeys cast');
  bool foreground = true;
  void reclaim() {
    if (mounted && foreground && ModalRoute.isCurrentOf(context) != false) {
      focus.requestFocus();
    }
  }

  @override
  void didUpdateWidget(KoiOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.hideOverlays != widget.hideOverlays) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) reclaim();
      });
    }
  }

  Size surface = Size.zero;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    load();
  }

  Future<void> load() async {
    try {
      final value = await controllerChannel.invokeMethod<String>(
        'loadProfiles',
      );
      final store = value == null
          ? ProfileStore.defaults()
          : ProfileStore.decode(value);
      if (!widget.android || !webTouch) await preparePc(store);
      if (!mounted) return;
      final profile = store.profiles[store.selected].copy();
      input = widget.android && webTouch ? ControllerInput(profile) : pcInput(profile);
      externalController = input;
      input!.addListener(change);
      beat = Timer.periodic(const Duration(milliseconds: 160), (_) {
        if (active) report();
      });
      setState(() {});
      if (!widget.android) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) reclaim();
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = 'Could not load this profile.');
    }
  }

  void change() {
    if (active) report();
    if (mounted) setState(() {});
  }

  void report() {
    final i = input!;
    final b = i.packet();
    if (!widget.android) {
      if (widget.nativePad) {
        widget.send(65, b);
      } else {
        sendTouch(i, b);
      }
    } else if (i.profile.mode == OutputMode.keyboard) {
      widget.send(64, b);
    } else {
      widget.send(
        65,
        Uint8List.fromList([...b, ...mappedKeys(i.profile, actions(b))]),
      );
    }
  }

  void release() {
    active = false;
    cancelMoves();
    input?.clear();
    if (widget.nativePad) {
      widget.send(65, neutralPad());
      return;
    }
    widget.send(widget.android ? 72 : 68, Uint8List(0));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    if (!foreground) {
      release();
    } else {
      active = true;
    }
  }

  @override
  void didChangeMetrics() {
    input?.clear();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    beat?.cancel();
    focus.dispose();
    if (externalController == input) externalController = null;
    input?.removeListener(change);
    release();
    input?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final i = input;
    if (i == null) {
      return error == null
          ? const SizedBox.shrink()
          : Center(child: Text(error!));
    }
    return Focus(
      focusNode: focus,
      autofocus: true,
      onFocusChange: (focus) {
        if (!focus) {
          release();
        } else {
          active = true;
        }
      },
      onKeyEvent: (_, event) {
        final k = event.physicalKey.usbHidUsage;
        if (!active || !foreground || k >> 16 != 7) {
          return KeyEventResult.ignored;
        }
        if (event is! KeyRepeatEvent &&
            (!event.synthesized || event is KeyUpEvent)) {
          i.key(k & 0xffff, event is KeyDownEvent);
        }
        return KeyEventResult.handled;
      },
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => reclaim(),
        child: LayoutBuilder(
          builder: (context, box) {
            surface = box.biggest;
            if (!widget.nativePad &&
                i.profile.style == 'Strato' &&
                !i.profile.portraitConfigured &&
                box.maxHeight > box.maxWidth) {
              return Center(
                child: FilledButton(
                  onPressed: widget.edit,
                  child: const Text('Create portrait layout'),
                ),
              );
            }
            if (widget.hideOverlays) {
              return const SizedBox.expand();
            }
            return Stack(
              fit: StackFit.expand,
              children: [
                ControllerCanvas(
                  profile: i.profile,
                  input: i,
                  onMenu: widget.edit,
                ),
                if (!webTouch)
                  KeyHints(i.profile, input: i, nativePad: widget.nativePad),
              ],
            );
          },
        ),
      ),
    );
  }
}
