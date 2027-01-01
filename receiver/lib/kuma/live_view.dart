// SPDX-License-Identifier: GPL-3.0-or-later
import 'package:flutter/material.dart';

import 'channel.dart';
import 'controller_model.dart';
import 'layout_modes.dart';
import 'pc_gamepad_model.dart';

typedef CastView = ({int texture, double aspect});

// The old desktop version kept keyboard mappings in a second store.
// Import its selected mapping into existing layouts and preserve its
// other named profiles. The next save persists the combined store.
Future<void> preparePc(ProfileStore store) async {
  if (store.physical) return;
  if (store.groups.every(
    (g) => g.settings.pcBindings.containsKey('leftModifier'),
  )) {
    return;
  }
  final text = await controllerChannel.invokeMethod<String>(
    'loadPcGamepadProfiles',
  );
  final previous = text == null || text.isEmpty
      ? PcGamepadStore.defaults()
      : PcGamepadStore.decode(text);
  upgradeBindings(store, previous);
}

void upgradeBindings(ProfileStore store, PcGamepadStore previous) {
  final active = store.activeProfile;
  final original = store.profiles[store.selected].copy();
  final migrating = !active.settings.pcBindings.containsKey('leftModifier');
  for (final group in store.groups) {
    final settings = group.settings;
    if (settings.pcBindings.containsKey('leftModifier')) continue;
    settings.pcBindings = Map.of(previous.selected.bindings);
    settings.mode = OutputMode.gamepad;
  }
  if (!migrating) return;
  if (active.name == 'Default' &&
      previous.selected.name != 'Default' &&
      !store.groups.any(
        (g) => g.style == active.style && g.name == previous.selected.name,
      )) {
    active.name = previous.selected.name;
  }
  for (final old in previous.profiles) {
    if (old.id == previous.selected.id) continue;
    var name = old.name;
    var suffix = 2;
    while (store.groups.any((g) => g.style == active.style && g.name == name)) {
      name = '${old.name} ${suffix++}';
    }
    store.createProfile(name);
    final layout = store.profiles[store.selected];
    layout.applyLayout(original);
    layout.mode = OutputMode.gamepad;
    layout.pcBindings = Map.of(old.bindings);
  }
  store.selectProfile(active.id);
}

PcKeyboardGamepadInput pcInput(ControllerProfile layout) {
  layout.mode = OutputMode.gamepad;
  return PcKeyboardGamepadInput(
    PcGamepadProfile(name: layout.name, bindings: layout.pcBindings),
    layout: layout,
  );
}

String shortKey(int? key) => switch (key) {
  0 || null => '–',
  79 => '→',
  80 => '←',
  81 => '↓',
  82 => '↑',
  44 => 'Space',
  225 => 'L Shift',
  229 => 'R Shift',
  _ => pcKeyName(key),
};

Rect actionRect(ControllerProfile profile, String id, Size surface) {
  final landscape = surface.width > surface.height;
  final placement = (landscape ? profile.landscape : profile.portrait)[id]!;
  final scale =
      placement.scale *
      (profile.style == 'Strato' ? 1 : (profile.overlayScale + 50) / 100);
  return modeRect(
    profile.style,
    placement.x,
    placement.y,
    surface,
    modeSize(profile.style, id, surface, scale),
  );
}

class KeyHints extends StatelessWidget {
  const KeyHints(this.profile, {super.key, this.input, this.nativePad = false});
  final bool nativePad;
  final ControllerProfile profile;
  final ControllerInput? input;
  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest;
        final landscape = size.width > size.height;
        final layout = landscape ? profile.landscape : profile.portrait;
        final labels = <Widget>[];
        for (final id in modePositions(profile.style, landscape).keys) {
          if (layout[id]?.visible != true || id == 'menu') continue;
          final rect = actionRect(profile, id, size);
          final target = nativePad ? null : layout[id]!.dragEnd;
          if (target != null) {
            final end = Offset(target.$1 * size.width, target.$2 * size.height);
            labels.add(
              Positioned.fill(
                child: CustomPaint(painter: _SwipeGuide(rect.center, end)),
              ),
            );
          }
          final stick = id.endsWith('Stick');
          final prefix = stick ? id.substring(0, id.length - 5) : '';
          final names = stick
              ? [
                  for (final d in ['Up', 'Left', 'Down', 'Right']) '$prefix$d',
                ]
              : id == 'dpad'
              ? ['up', 'left', 'down', 'right']
              : [id];
          if (names.every((n) => (profile.pcBindings[n] ?? 0) == 0)) continue;
          final text = names
              .map((n) => shortKey(profile.pcBindings[n]))
              .join(' ');
          final active = names.any((n) => (input?.value(n) ?? 0) > .1);
          labels.add(
            gamepadKeyHint(rect, size, text, active, stick || id == 'dpad'),
          );
        }
        return Stack(children: labels);
      },
    ),
  );
}

Widget gamepadKeyHint(
  Rect rect,
  Size size,
  String text,
  bool active,
  bool multi,
) {
  final width = (rect.width + 16).clamp(30.0, multi ? 132.0 : 84.0);
  final top = rect.bottom - 10;
  return Positioned(
    left: rect.center.dx - width / 2,
    top: top.clamp(0.0, (size.height - 19).abs()),
    width: width,
    height: 19,
    child: Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: active ? const Color(0xffc93625) : const Color(0xe0171c26),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: active ? Colors.white : Colors.white30),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            child: Text(
              text,
              maxLines: 1,
              style: const TextStyle(
                fontFamilyFallback: ['ControllerSymbols'],
                color: Colors.white,
                fontSize: 12,
                height: 1.2,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _SwipeGuide extends CustomPainter {
  const _SwipeGuide(this.start, this.end);
  final Offset start, end;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xff75bcff)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(start, end, paint);
    canvas.drawCircle(end, 6, paint);
    canvas.drawCircle(end, 3, paint..color = Colors.white);
  }

  @override
  bool shouldRepaint(_SwipeGuide old) => old.start != start || old.end != end;
}
