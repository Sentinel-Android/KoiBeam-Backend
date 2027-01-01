// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'game_layout.dart';
import 'kuma/eden_controls.dart';
import 'kuma/layout_modes.dart';
import 'kuma/controller_model.dart';
import 'kuma/live_view.dart';
import 'kuma/strato_art.dart';

// Direct contact zero remains available to the mouse. Each key action owns a
// stable slot, even while another action is pressed or released.
class GameInput {
  GameInput(this.layout);
  final GameLayout layout;
  final keys = <int>{};
  final active = <GameTarget, ({int id, int start})>{};
  final deflections = <GameTarget, Offset>{};
  void clear() {
    deflections.clear();
    keys.clear();
    active.clear();
  }

  bool key(int code, bool pressed, int now) {
    if (code == 0) return false;
    final targets = layout.items.where(
      (t) => t.enabled && t.keys.contains(code),
    );
    if (targets.isEmpty) return false;
    if (pressed ? !keys.add(code) : !keys.remove(code)) return true;
    final t = targets.first;
    if (t.canToggle && t.toggleMode) {
      if (!pressed) return true;
      if (active.remove(t) != null) return true;
    }
    if (!pressed) {
      if (!t.swipe && !t.keys.any(keys.contains)) active.remove(t);
    } else if (!active.containsKey(t)) {
      for (int i = 9; i > 0; i--) {
        if (active.values.every((v) => v.id != i)) {
          active[t] = (id: i, start: now);
          break;
        }
      }
    }
    return true;
  }

  bool moving(int now) => active.entries.any(
    (e) =>
        e.key.swipe ||
        (e.key.kind.endsWith('Stick') && now - e.value.start < 80),
  );
  Map<int, Offset> sample(int now, Size size) {
    deflections.clear();
    final points = <int, Offset>{};
    for (final t in active.keys.toList()) {
      final a = active[t]!;
      final age = now - a.start;
      var p = t.center;
      if (t.swipe) {
        if (age > t.duration + 72) {
          active.remove(t);
          continue;
        }
        p = Offset.lerp(
          t.center,
          t.end,
          ((age - 34) / t.duration).clamp(0, 1),
        )!;
      } else if (t.multi && (age >= 34 || t.kind == 'dpad')) {
        double bit(int i) => keys.contains(t.keys[i]) ? 1 : 0;
        final d = Offset(bit(3) - bit(2), bit(1) - bit(0));
        if (d.distance > 0) {
          // PC keys are digital. Project the initial deflection through
          // the imported stick curve, then hold it until the last key lifts.
          var direction = d / d.distance;
          if (t.analog) {
            final travel = t.stick.curve == 1 && t.stick.deadZone == .1
                ? 1.0
                : ((age - 34) / 46).clamp(0.0, 1.0);
            final (x, y) = t.stick.apply(
              direction.dx * travel,
              direction.dy * travel,
            );
            direction = Offset(x, y);
            deflections[t] = direction;
          } else {
            deflections[t] = d;
            direction *= .67;
          }
          p += asFraction(direction * (size.shortestSide * t.radius), size);
        }
      }
      points[a.id] = unit(p);
    }
    return points;
  }
}

class GameLayer extends StatefulWidget {
  const GameLayer({
    super.key,
    required this.layout,
    required this.show,
    this.showKeys = true,
    this.localTest = false,
    required this.running,
    required this.send,
  });
  final GameLayout layout;
  final bool show, showKeys, running, localTest;
  final ValueChanged<Map<int, Offset>> send;
  @override
  State<GameLayer> createState() => _GameLayerState();
}

class _GameLayerState extends State<GameLayer> with WidgetsBindingObserver {
  final node = FocusNode(debugLabel: 'Custom overlays');
  final clock = Stopwatch()..start();
  late GameInput controller = GameInput(widget.layout);
  bool foreground = true;
  Timer? timer;
  Size size = Size.zero;
  // Local preview shares hit testing with the phone editor. These pointers
  // only affect the artwork and are never turned into remote contacts.
  final preview = <int, GameTarget>{};
  final axes = <int, Offset>{};
  final latched = <GameTarget>{};

  void previewAxis(int pointer, Offset position) {
    final t = preview[pointer];
    if (t == null || !t.multi) return;
    final point =
        (position - offsetAt(t.center, size)) / (size.shortestSide * t.radius);
    if (t.kind == 'dpad') {
      double direction(double n) => n.abs() <= .5 ? 0 : n.sign;
      axes[pointer] = Offset(direction(point.dx), direction(point.dy));
    } else {
      final (x, y) = t.stick.apply(point.dx, point.dy);
      axes[pointer] = Offset(x, y);
    }
  }

  void endPreview(PointerEvent event) {
    if (preview.remove(event.pointer) != null) {
      setState(() => axes.remove(event.pointer));
    }
  }

  void release() {
    preview.clear();
    axes.clear();
    latched.clear();
    timer?.cancel();
    timer = null;
    if (!widget.localTest && controller.active.isNotEmpty) widget.send({});
    controller.clear();
  }

  void reclaim() {
    if (mounted &&
        widget.running &&
        foreground &&
        ModalRoute.isCurrentOf(context) != false) {
      node.requestFocus();
    }
  }

  void tick() {
    timer?.cancel();
    if (!mounted || !foreground || !widget.running || !node.hasPrimaryFocus) {
      release();
      return;
    }
    final now = clock.elapsedMilliseconds;
    final sample = controller.sample(now, size);
    if (!widget.localTest) widget.send(sample);
    if (widget.show) setState(() {});
    if (sample.isNotEmpty) {
      timer = Timer(
        Duration(milliseconds: controller.moving(now) ? 16 : 155),
        tick,
      );
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => reclaim());
  }

  @override
  void didUpdateWidget(GameLayer old) {
    super.didUpdateWidget(old);
    if (old.layout != widget.layout ||
        old.running != widget.running ||
        old.localTest != widget.localTest) {
      release();
      controller = GameInput(widget.layout);
    }
    if (old.show != widget.show || old.running != widget.running) {
      WidgetsBinding.instance.addPostFrameCallback((_) => reclaim());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    if (!foreground) {
      release();
    } else {
      reclaim();
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    release();
    node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: node,
    autofocus: widget.running,
    canRequestFocus: widget.running,
    onFocusChange: (v) {
      if (!v && mounted) {
        release();
        setState(() {});
      }
    },
    onKeyEvent: (_, event) {
      final usb = event.physicalKey.usbHidUsage;
      if (!foreground ||
          !widget.running ||
          usb >> 16 != 7 ||
          !node.hasPrimaryFocus) {
        return KeyEventResult.ignored;
      }
      if (event is KeyRepeatEvent ||
          event.synthesized && event is! KeyUpEvent) {
        return KeyEventResult.handled;
      }
      if (!controller.key(
        usb & 65535,
        event is KeyDownEvent,
        clock.elapsedMilliseconds,
      )) {
        return KeyEventResult.ignored;
      }
      tick();
      return KeyEventResult.handled;
    },
    child: Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        reclaim();
        if (!widget.localTest || !widget.running || !foreground) return;
        final t = widget.layout.hit(
          event.localPosition,
          size,
          enabledOnly: true,
        );
        if (t == null) return;
        setState(() {
          if (t.canToggle && t.toggleMode) {
            if (!latched.add(t)) latched.remove(t);
          } else {
            preview[event.pointer] = t;
            previewAxis(event.pointer, event.localPosition);
          }
        });
      },
      onPointerMove: (event) {
        if (preview[event.pointer]?.multi == true) {
          setState(() => previewAxis(event.pointer, event.localPosition));
        }
      },
      onPointerUp: endPreview,
      onPointerCancel: endPreview,
      child: LayoutBuilder(
        builder: (context, c) {
          size = c.biggest;
          return IgnorePointer(
            child: widget.show
                ? TargetCanvas(
                    layout: widget.layout,
                    active: {
                      ...controller.active.keys,
                      ...preview.values,
                      ...latched,
                    },
                    deflections: {
                      ...controller.deflections,
                      for (final entry in axes.entries)
                        preview[entry.key]!: entry.value,
                    },
                    paused: !widget.running,
                    showKeys: widget.showKeys,
                  )
                : const SizedBox.expand(),
          );
        },
      ),
    ),
  );
}

// Editor and live hints share normalized geometry and the original artwork.
class OverlaySymbol extends StatelessWidget {
  const OverlaySymbol(
    this.target, {
    super.key,
    this.hot = false,
    this.keys = true,
    this.preview = false,
    this.selected = false,
    this.axis = Offset.zero,
  });
  final GameTarget target;
  final bool hot, keys, selected, preview;
  final Offset axis;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final t = target;
    final accent = colors.primary;
    final plainSwipe = t.swipe && !t.styled;
    Widget badge(String text) => FittedBox(
      fit: BoxFit.scaleDown,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: hot ? accent : colors.surface.withValues(alpha: .94),
          borderRadius: BorderRadius.circular(9),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
          child: Text(
            text,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 13,
              color: hot ? colors.onPrimary : colors.onSurface,
            ),
          ),
        ),
      ),
    );
    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [
        if (preview &&
            t.style == 'Strato' &&
            colors.brightness == Brightness.light)
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.all(Radius.circular(10)),
                color: Color(0xff382825),
              ),
            ),
          ),
        if (t.analog && t.styled)
          Positioned.fill(
            child: IgnorePointer(
              child: TouchStick(
                onChanged: (_, _) {},
                keyboardOffset: axis,
                held: hot,
                pressedKnob: t.style == 'Citra'
                    ? 'citra/${t.art == 'leftStick' ? 'stick_main_pressed' : 'stick_c_pressed'}'
                    : 'joystick_depressed',
                relativeCenter: false,
                strato: t.style == 'Strato',
                stratoAlpha: t.alpha,
                backgroundColor: t.fill,
                textColor: t.ink,
                range: t.style == 'Citra'
                    ? 'citra/${t.art == 'leftStick' ? 'stick_main_range' : 'stick_c_range'}'
                    : 'joystick_range',
                knob: t.style == 'Citra'
                    ? 'citra/${t.art == 'leftStick' ? 'stick_main' : 'stick_c'}'
                    : t.style == 'Strato'
                    ? t.art
                    : 'joystick',
                innerScale: t.style == 'Strato'
                    ? .75
                    : t.style == 'Citra'
                    ? 1
                    : 1 / 1.66,
              ),
            ),
          )
        else if (plainSwipe)
          Positioned.fill(
            child: Stack(
              fit: StackFit.expand,
              children: [
                StratoArt(
                  'swipe',
                  '',
                  alpha: .84,
                  pressed: hot,
                  backgroundColor: t.fill,
                  textColor: t.ink,
                ),
                Center(
                  child: FractionallySizedBox(
                    widthFactor: .70,
                    heightFactor: .70,
                    child: FittedBox(
                      child: Transform.rotate(
                        angle: (t.end - t.center).direction,
                        child: Icon(
                          Icons.arrow_forward_rounded,
                          color: Color(t.ink),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          )
        else if (t.styled && t.art == 'dpad')
          Positioned.fill(
            child: IgnorePointer(
              child: TouchDpad(
                citra: t.style == 'Citra',
                keyboardOffset: axis,
                onChanged: (_, _) {},
              ),
            ),
          )
        else if (t.styled)
          Positioned.fill(
            child: IgnorePointer(
              child: TouchButton(
                label: ControllerProfile.buttonLabel(t.art),
                artwork: modeArt(t.style, t.art),
                stratoId: t.style == 'Strato' ? t.art : null,
                stratoAlpha: t.alpha,
                pressedSuffix: t.style == 'Citra' ? '_pressed' : '_depressed',
                backgroundColor: t.fill,
                textColor: t.ink,
                held: hot,
                onChanged: (_) {},
              ),
            ),
          )
        else
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: (hot ? accent : colors.surface).withValues(alpha: .9),
                border: Border.all(
                  color: hot || selected ? accent : colors.outline,
                  width: 1.5,
                ),
                boxShadow: const [
                  BoxShadow(color: Colors.black26, blurRadius: 3),
                ],
              ),
              child: t.multi
                  ? Center(
                      child: FractionallySizedBox(
                        widthFactor: .44,
                        heightFactor: .44,
                        child: FittedBox(
                          child: Icon(
                            t.kind == 'dpad'
                                ? Icons.add_rounded
                                : Icons.radio_button_checked_rounded,
                            color: hot
                                ? colors.onPrimary
                                : colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    )
                  : !keys
                  ? Center(
                      child: FittedBox(
                        child: Icon(
                          t.swipe ? Icons.swipe_rounded : Icons.circle_outlined,
                          color: hot
                              ? colors.onPrimary
                              : colors.onSurfaceVariant,
                        ),
                      ),
                    )
                  : null,
            ),
          ),
        if (keys && t.multi && !t.styled)
          for (int k = 0; k < 4; k++)
            Align(
              alignment: const [
                Alignment(0, -.8),
                Alignment(0, .8),
                Alignment(-.8, 0),
                Alignment(.8, 0),
              ][k],
              child: FractionallySizedBox(
                widthFactor: .32,
                heightFactor: .26,
                child: Center(child: badge(shortKey(t.keys[k]))),
              ),
            )
        else if (keys && !t.styled && !plainSwipe)
          FractionallySizedBox(
            widthFactor: .78,
            heightFactor: .72,
            child: Center(child: badge(t.keyLabel)),
          ),
        if (selected && t.styled)
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(color: accent, width: 2),
              ),
            ),
          )
        else if (selected || (hot && !t.styled))
          Positioned.fill(
            left: -3,
            top: -3,
            right: -3,
            bottom: -3,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: plainSwipe || t.analog
                    ? BoxShape.circle
                    : BoxShape.rectangle,
                borderRadius: plainSwipe || t.analog
                    ? null
                    : BorderRadius.circular(10),
                color: hot ? accent.withValues(alpha: .25) : null,
                border: Border.all(color: accent, width: 2.5),
              ),
            ),
          ),
        if (!t.enabled) Icon(Icons.block, color: colors.primary, size: 18),
      ],
    );
  }
}

class TargetCanvas extends StatelessWidget {
  const TargetCanvas({
    super.key,
    required this.layout,
    this.active = const {},
    this.deflections = const {},
    this.paused = false,
    this.selected = const {},
    this.editing = false,
    this.showKeys = true,
  });
  final GameLayout layout;
  final Set<GameTarget> active, selected;
  final Map<GameTarget, Offset> deflections;
  final bool paused, editing, showKeys;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final size = box.biggest;
      final colors = Theme.of(context).colorScheme;
      final accent = editing ? colors.primary : colors.onSurfaceVariant;
      // Strato draws the base and thumb with independent opacities.
      // Flattening the layers before applying alpha loses the inner circle.
      double opacity(GameTarget t) =>
          (t.style == 'Strato' ? 1 : t.alpha) * layout.opacity;
      final items = layout.items.where((t) => editing || t.enabled).toList();
      return Stack(
        clipBehavior: Clip.hardEdge,
        fit: StackFit.expand,
        children: [
          for (final t in items.where((t) => t.swipe))
            Positioned.fill(
              child: Opacity(
                opacity: editing ? 1 : opacity(t) * (paused ? 0.38 : 1),
                child: CustomPaint(
                  painter: _Arrow(
                    t.center,
                    t.end,
                    selected.contains(t) || active.contains(t),
                    accent,
                  ),
                ),
              ),
            ),
          for (final t in items) ...[
            Positioned.fromRect(
              rect: Rect.fromCenter(
                center: offsetAt(t.center, size),
                width: t.dimensions(size).width,
                height: t.dimensions(size).height,
              ),
              child: Opacity(
                opacity: !t.enabled
                    ? 0.45
                    : editing
                    ? opacity(t).clamp(.3, 1)
                    : opacity(t) * (paused ? 0.38 : 1),
                child: OverlaySymbol(
                  t,
                  key: ValueKey('marker-${layout.items.indexOf(t)}-false'),
                  hot: active.contains(t),
                  axis: deflections[t] ?? Offset.zero,
                  keys: showKeys,
                  selected: selected.contains(t),
                ),
              ),
            ),
            if (editing && t.swipe)
              Positioned.fromRect(
                rect: Rect.fromCircle(
                  center: offsetAt(t.end, size),
                  radius: 12,
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.primaryContainer,
                    shape: BoxShape.circle,
                    border: Border.all(color: accent, width: 2),
                  ),
                  child: Icon(
                    Icons.open_with_rounded,
                    size: 15,
                    color: colors.onPrimaryContainer,
                  ),
                ),
              ),
          ],
          if (showKeys)
            for (final t in items.where(
              (t) => (t.styled || t.swipe) && t.keys.any((code) => code != 0),
            ))
              // Keep the label below a plain swipe's direction arrow.
              gamepadKeyHint(
                Rect.fromCenter(
                  center: offsetAt(t.center, size),
                  width: t.dimensions(size).width,
                  height: t.dimensions(size).height,
                ).shift(t.styled ? Offset.zero : const Offset(0, 11)),
                size,
                t.multi
                    ? [
                        for (final k in const [0, 2, 1, 3]) shortKey(t.keys[k]),
                      ].join(' ')
                    : t.keyLabel,
                active.contains(t),
                t.multi,
              ),
        ],
      );
    },
  );
}

class _Arrow extends CustomPainter {
  _Arrow(this.start, this.end, this.active, this.accent);
  final Color accent;
  final Offset start, end;
  final bool active;
  @override
  void paint(Canvas canvas, Size size) {
    final a = offsetAt(start, size), b = offsetAt(end, size);
    final dir = (b - a).direction;
    final path = Path()
      ..moveTo(a.dx, a.dy)
      ..lineTo(b.dx, b.dy);
    for (final d in [-.56, .56]) {
      final c = b - Offset.fromDirection(dir + d, 13);
      path
        ..moveTo(b.dx, b.dy)
        ..lineTo(c.dx, c.dy);
    }
    final brush = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(
      path,
      brush
        ..color = Colors.black54
        ..strokeWidth = 6,
    );
    canvas.drawPath(
      path,
      brush
        ..color = active ? Colors.white : accent
        ..strokeWidth = 3,
    );
  }

  @override
  bool shouldRepaint(_Arrow old) =>
      old.start != start ||
      old.end != end ||
      old.active != active ||
      old.accent != accent;
}
