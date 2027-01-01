// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';

import 'kuma/channel.dart';
import 'kuma/controller_model.dart';
import 'kuma/layout_modes.dart';
import 'kuma/live_view.dart';
import 'kuma/pc_gamepad_model.dart';

const directions = ['Up', 'Down', 'Left', 'Right'];
const maxTargets = 32;
const targetNames = {
  'button': 'Button',
  'leftStick': 'Left stick',
  'rightStick': 'Right stick',
  'dpad': 'D-pad',
  'swipe': 'Swipe',
  'east': 'A',
  'south': 'B',
  'north': 'X',
  'west': 'Y',
  'l1': 'L',
  'l2': 'ZL',
  'r1': 'R',
  'r2': 'ZR',
  'l3': 'L3',
  'r3': 'R3',
  'start': 'Start',
  'select': 'Select',
  'capture': 'Capture',
  'home': 'Home',
};
Offset unit(Offset p) => Offset(p.dx.clamp(0, 1), p.dy.clamp(0, 1));
Offset offsetAt(Offset p, Size size) =>
    Offset(p.dx * size.width, p.dy * size.height);
Offset asFraction(Offset p, Size size) =>
    Offset(p.dx / size.width, p.dy / size.height);
bool isPad(String kind) =>
    const ['leftStick', 'rightStick', 'dpad'].contains(kind);

class GameTarget {
  GameTarget(
    this.kind,
    this.keys,
    this.center, {
    String? uid,
    this.toggleMode = false,
    this.end = const Offset(.7, .5),
    double? radius,
    this.duration = 200,
    this.enabled = true,
    this.alpha = 1,
    this.style = '',
    this.art = '',
    StickSettings? stick,
    this.fill = 0xffffffff,
    this.ink = 0xff000000,
  }) : uid = uid ?? ControllerProfile.newId(),
       stick = stick ?? StickSettings(),
       radius = radius ?? (isPad(kind) ? 0.105 : .045);
  final String kind, uid;
  bool toggleMode;
  bool get canToggle => style == 'Strato' && !swipe && !multi;
  final List<int> keys;
  Offset center, end;
  double radius;
  int duration;
  bool enabled;
  double alpha;
  String style, art;
  int fill, ink;
  final StickSettings stick;
  // Imported buttons can be smaller than the generic finger target. The
  // editor's hit area is padded independently of the painted dimensions.
  double get minRadius => styled ? .005 : .025;
  double get maxRadius => radius > .28 ? radius : .28;
  bool get analog => kind == 'leftStick' || kind == 'rightStick';
  bool get horizontal =>
      (end.dx - center.dx).abs() >= (end.dy - center.dy).abs();
  String get title => swipe && !styled
      ? (horizontal ? 'Horizontal swipe' : 'Vertical swipe')
      : label;
  void reverseSwipe() {
    final start = center;
    center = end;
    end = start;
  }

  bool get styled =>
      layoutModes.contains(style) &&
      art != 'menu' &&
      modePositions(style, true).containsKey(art);
  Size dimensions(Size size) {
    final d = radius * size.shortestSide * 2;
    if (!styled) return Size.square(d);
    final original = modeSize(style, art, size, 1);
    return original * (d / original.shortestSide);
  }

  void copyAppearance(GameTarget source) {
    style = source.style;
    art = source.art;
    alpha = source.alpha;
    fill = source.fill;
    ink = source.ink;
  }

  bool get multi => isPad(kind);
  bool get swipe => kind == 'swipe';
  String get label => kind == 'button' && styled
      ? (targetNames[art] ??
            const {
              'up': 'Up',
              'down': 'Down',
              'left': 'Left',
              'right': 'Right',
            }[art] ??
            'Button')
      : targetNames[kind]!;
  String get keyLabel => keys.map(shortKey).join(' ');
  void move(Offset delta) {
    final diff = unit(center + delta) - center;
    center += diff;
    if (swipe) end = unit(end + diff);
  }

  Map<String, dynamic> toJson() => {
    'kind': kind,
    'id': uid,
    if (canToggle && toggleMode) 'toggle': true,
    'keys': keys,
    'x': center.dx,
    'y': center.dy,
    'u': end.dx,
    'v': end.dy,
    'r': radius,
    'ms': duration,
    if (analog) 'stick': stick.toJson(),
    if (!enabled) 'enabled': false,
    if (alpha != 1) 'alpha': alpha,
    if (styled) ...{'style': style, 'art': art},
    if (fill != 0xffffffff) 'fill': fill,
    if (ink != 0xff000000) 'ink': ink,
  };
  factory GameTarget.read(Map j) {
    final kind = j['kind'];
    if (!targetNames.containsKey(kind)) {
      throw const FormatException('Unknown target.');
    }
    final keys = List<int>.from(j['keys'] as List);
    if (keys.length != (isPad(kind) ? 4 : 1) ||
        keys.any((k) => !PcGamepadProfile.validUsage(k))) {
      throw const FormatException('Invalid keys.');
    }
    double get(String k) => number(j[k], .5, 0, 1);
    final style = layoutModes.contains(j['style']) ? j['style'] as String : '';
    final art =
        style.isNotEmpty &&
            j['art'] != 'menu' &&
            modePositions(style, true).containsKey(j['art'])
        ? j['art'] as String
        : '';
    int color(String key, int fallback) =>
        j[key] is int ? (j[key] as int) & 0xffffffff : fallback;
    return GameTarget(
      kind,
      keys,
      Offset(get('x'), get('y')),
      uid: j['id'] is String && validOverlayId(j['id']) ? j['id'] : null,
      toggleMode: j['toggle'] == true,
      end: Offset(get('u'), get('v')),
      radius: number(
        j['r'],
        .07,
        art.isEmpty ? .025 : .005,
        art.isEmpty ? .28 : 1.2,
      ),
      duration: number(j['ms'], 200, 80, 900).round(),
      enabled: j['enabled'] != false,
      stick: j['stick'] is Map ? StickSettings.fromJson(j['stick']) : null,
      alpha: number(j['alpha'], 1, 0, 1),
      style: art.isEmpty ? '' : style,
      art: art,
      fill: color('fill', 0xffffffff),
      ink: color('ink', 0xff000000),
    );
  }
}

class GameLayout {
  GameLayout([List<GameTarget>? items, this.opacity = .8])
    : items = items ?? [];
  final List<GameTarget> items;
  double opacity;
  GameTarget? hit(Offset p, Size size, {bool enabledOnly = false}) {
    double nearest = double.infinity;
    GameTarget? result;
    for (final t in items.reversed) {
      if (enabledOnly && !t.enabled) continue;
      final box = t.dimensions(size);
      final center = offsetAt(t.center, size);
      if (!Rect.fromCenter(
        center: center,
        width: math.max(40, box.width),
        height: math.max(40, box.height),
      ).contains(p)) {
        continue;
      }
      final distance = (p - center).distance;
      if (distance < nearest) {
        nearest = distance;
        result = t;
      }
    }
    return result;
  }

  bool get hasKeys => items.any((t) => t.enabled && t.keys.any((k) => k != 0));
  Set<int> get used => items.expand((item) => item.keys).toSet();
  void bind(GameTarget target, int index, int key) {
    final previous = target.keys[index];
    if (key != 0) {
      for (final t in items) {
        final j = t.keys.indexOf(key);
        if (j >= 0) {
          t.keys[j] = previous;
          break;
        }
      }
    }
    target.keys[index] = key;
  }

  Map<String, dynamic> toJson() => {
    'items': items.map((t) => t.toJson()).toList(),
    'opacity': opacity,
  };
  factory GameLayout.read(Map j) {
    final rows = j['items'] as List;
    if (rows.length > maxTargets) {
      throw const FormatException('Too many targets.');
    }
    final layout = GameLayout([
      for (final row in rows) GameTarget.read(row as Map),
    ], number(j['opacity'], .8, .15, 1));
    final seen = <int>{};
    final ids = <String>{};
    for (final t in layout.items) {
      if (!ids.add(t.uid)) throw const FormatException('Duplicate control.');
      for (final k in t.keys) {
        if (k != 0 && !seen.add(k)) {
          throw const FormatException('Duplicate binding.');
        }
      }
    }
    return layout;
  }
}

bool validOverlayId(String value) =>
    RegExp(r'^[a-zA-Z0-9_-]{1,64}$').hasMatch(value);
String overlayName(Object? value) {
  if (value is! String ||
      value.trim().isEmpty ||
      value.runes.length > 36 ||
      RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]').hasMatch(value)) {
    throw const FormatException('Use a name of up to 36 characters.');
  }
  return value.trim();
}

class GameBook {
  GameBook({this.sourceId});
  final String? sourceId;
  // Keep the phone's original keys while Windows has unacknowledged edits.
  // Fresh phone assignments take priority if they change between casts.
  final _origins = <String, String>{};
  String _originKey(int index, bool wide) => '${ids[index]}:${wide ? 1 : 0}';
  String _signature(GameLayout layout) => jsonEncode([
    for (final t in layout.items) [t.uid, t.kind, t.art, t.keys],
  ]);

  void rebind(bool wide, GameTarget target, int index, int key) {
    final layout = current(wide);
    _origins.putIfAbsent(_originKey(selected, wide), () => _signature(layout));
    layout.bind(target, index, key);
    edited(wide);
  }

  // Only the shared pair is current. Refresh both canvases even if their
  // name, ID or orientation is identical to the previous connection.
  void refresh(Map snapshot) {
    final id = snapshot['profileId'];
    if (id is! String ||
        !validOverlayId(id) ||
        snapshot['wide'] != false ||
        snapshot['enabled'] != false) {
      throw const FormatException('Invalid connection layout.');
    }
    final index = ids.indexOf(id);
    final pending = <bool, GameLayout>{};
    final originals = Map.of(_origins);
    if (index >= 0) {
      for (final wide in [false, true]) {
        if (changed[index][wide ? 1 : 0]) {
          pending[wide] = layouts[index][wide ? 1 : 0];
        }
      }
    }
    accept(snapshot, false);
    for (final entry in pending.entries) {
      final wide = entry.key;
      final fresh = current(wide);
      final key = _originKey(selected, wide);
      if (originals[key] != _signature(fresh)) continue;
      for (final (i, target) in fresh.items.indexed) {
        target.keys.setAll(0, entry.value.items[i].keys);
      }
      _origins[key] = originals[key]!;
      edited(wide);
    }
  }

  int selected = 0;
  final names = <String>['Layout 1'];
  final ids = <String>[''];
  final visibility = <List<bool>>[
    [true, true],
  ];
  final changed = <List<bool>>[
    [false, false],
  ];
  bool labels(bool wide) => visibility[selected][wide ? 1 : 0];
  void edited(bool wide) => changed[selected][wide ? 1 : 0] = true;

  /// Return only pending keyboard edits for the layout requested by the phone.
  Map<String, dynamic> bindings(String id) {
    final index = ids.indexOf(id);
    return {
      'profileId': id,
      if (index >= 0 && id.isNotEmpty)
        for (final wide in [false, true])
          if (changed[index][wide ? 1 : 0])
            (wide ? 'landscape' : 'portrait'): [
              for (final t in layouts[index][wide ? 1 : 0].items)
                [t.kind, t.art, t.keys, t.uid],
            ],
    };
  }

  void accept(Map data, bool wide) {
    final id = data['profileId'];
    final currentLayout = GameLayout.read(data['layout']);
    if (id != null) {
      if (id is! String || !validOverlayId(id) || data['wide'] != wide) {
        throw const FormatException('Invalid overlay selection.');
      }
      final title = overlayName(data['profileName']);
      final variant = overlayName(data['layoutName']);
      final other = data['other'] as Map;
      final second = GameLayout.read(other['layout']);
      final index = ids.indexOf(id);
      if (index >= 0) {
        selected = index;
      } else if (ids.length == 1 &&
          ids.first.isEmpty &&
          layouts.first.every((l) => l.items.isEmpty)) {
        ids[0] = id;
      } else {
        if (ids.length >= 256) {
          throw const FormatException('Too many saved layouts.');
        }
        add(variant);
        ids[selected] = id;
      }
      names[selected] = '$title / $variant';
      replace(!wide, second);
      visibility[selected][wide ? 0 : 1] = other['labels'] != false;
      changed[selected] = [false, false];
      _origins.remove(_originKey(selected, false));
      _origins.remove(_originKey(selected, true));
    }
    replace(wide, currentLayout);
    visibility[selected][wide ? 1 : 0] = data['labels'] != false;
  }

  final layouts = <List<GameLayout>>[
    [GameLayout(), GameLayout()],
  ];
  GameLayout current(bool wide) => layouts[selected][wide ? 1 : 0];
  void replace(bool wide, GameLayout layout) =>
      layouts[selected][wide ? 1 : 0] = layout;
  void add(String name, {bool duplicate = false}) {
    final fresh = duplicate
        ? [
            for (final layout in layouts[selected])
              GameLayout.read(layout.toJson()),
          ]
        : [GameLayout(), GameLayout()];
    ids.add('');
    visibility.add(duplicate ? List.of(visibility[selected]) : [true, true]);
    changed.add([false, false]);
    selected = names.length;
    names.add(name);
    layouts.add(fresh);
  }

  void remove() {
    if (names.length <= 1) return;
    _origins.remove(_originKey(selected, false));
    _origins.remove(_originKey(selected, true));
    ids.removeAt(selected);
    visibility.removeAt(selected);
    changed.removeAt(selected);
    names.removeAt(selected);
    layouts.removeAt(selected);
    selected = 0;
  }

  String encode() => jsonEncode({
    'version': 1,
    if (sourceId != null) 'sourceId': sourceId,
    if (_origins.isNotEmpty) 'origins': _origins,
    'selected': selected,
    'names': names,
    'ids': ids,
    'visibility': visibility,
    'changed': changed,
    'layouts': layouts,
  });
  factory GameBook.decode(String text) {
    final j = jsonDecode(text) as Map;
    final source = j['sourceId'] as String?;
    if (source != null && !validOverlaySource(source)) {
      throw const FormatException('Invalid saved overlay source.');
    }
    final book = GameBook(sourceId: source);
    if (j['origins'] != null) {
      book._origins.addAll(Map<String, String>.from(j['origins']));
    }
    if (j['version'] != 1) {
      throw const FormatException('Unknown layout format.');
    }
    book.names
      ..clear()
      ..addAll(List<String>.from(j['names']));
    book.layouts
      ..clear()
      ..addAll([
        for (final row in j['layouts'])
          [GameLayout.read(row[0]), GameLayout.read(row[1])],
      ]);
    book.selected = j['selected'];
    final count = book.names.length;
    book.ids
      ..clear()
      ..addAll(
        j['ids'] == null ? List.filled(count, '') : List<String>.from(j['ids']),
      );
    if (book.ids.length != count ||
        book.ids.any((s) => s.isNotEmpty && !validOverlayId(s))) {
      throw const FormatException('Invalid layout identifiers.');
    }
    for (final field in ['visibility', 'changed']) {
      final list = field == 'visibility' ? book.visibility : book.changed;
      final raw = j[field];
      list.clear();
      for (var i = 0; i < count; i++) {
        list.add(
          raw == null
              ? List.filled(2, field == 'visibility')
              : List<bool>.from(raw[i]),
        );
        if (list.last.length != 2) {
          throw const FormatException('Expected two orientations.');
        }
      }
    }
    if (book.names.isEmpty ||
        book.names.length != book.layouts.length ||
        book.selected < 0 ||
        book.selected >= book.names.length) {
      throw const FormatException('Invalid layout.');
    }
    return book;
  }
  static Future<GameBook> load({String? sourceId}) async {
    final text = await controllerChannel.invokeMethod<String>(
      'loadOverlayProfiles',
      sourceId == null ? null : {'sourceId': sourceId},
    );
    if (text == null || text.isEmpty) return GameBook(sourceId: sourceId);
    final book = GameBook.decode(text);
    if (sourceId != null && book.sourceId != sourceId) {
      throw const FormatException('Saved mappings belong to another phone.');
    }
    return book;
  }

  Future<void> save() async {
    await controllerChannel.invokeMethod<void>('saveOverlayProfiles', {
      'json': encode(),
      if (sourceId != null) 'sourceId': sourceId,
    });
  }
}

// Read a snapshot of the existing mapping. Never save back to KumaKeys.
class GameTemplates {
  GameTemplates(this.profile);
  final ControllerProfile profile;
  static Future<GameTemplates> load() async {
    final raw = await controllerChannel.invokeMethod<String>('loadProfiles');
    final store = raw == null || raw.isEmpty
        ? ProfileStore.defaults()
        : ProfileStore.decode(raw).selectDevice('');
    await preparePc(store);
    return GameTemplates(store.profiles[store.selected].copy());
  }

  List<int> binding(String kind) {
    final map = profile.pcBindings;
    if (!isPad(kind)) return [map[kind] ?? 0];
    final stick = kind == 'leftStick' ? 'left' : 'right';
    return [
      for (final dir in directions)
        map[kind == 'dpad' ? dir.toLowerCase() : '$stick$dir'] ?? 0,
    ];
  }

  GameTarget make(String kind, GameLayout current, {bool vertical = false}) {
    final used = current.used;
    final keys = binding(kind);
    if (['button', 'swipe'].contains(kind)) {
      keys[0] = [
        44,
        for (final name in targetNames.keys)
          if (!isPad(name)) ...binding(name),
        for (int i = 4; i <= 39; i++) i,
      ].firstWhere((k) => k != 0 && !used.contains(k), orElse: () => 0);
    }
    for (var i = 0; i < keys.length; i++) {
      if (!used.add(keys[i])) keys[i] = 0;
    }
    final delta = (current.items.length % 5) * .038;
    final p = Offset(.42 + delta, .42 + delta);
    return GameTarget(
      kind,
      keys,
      p,
      end: p + (vertical ? const Offset(0, -.25) : const Offset(.25, 0)),
    );
  }

  // Reuse KumaKeys geometry. The three styles use different anchor points
  // and shoulder button aspect ratios. Keep geometry separate from artwork.
  GameTarget importButton(String id, bool wide, Size size) {
    final placement = (wide ? profile.landscape : profile.portrait)[id]!;
    final bounds = actionRect(profile, id, size);
    final drag = placement.dragEnd;
    final kind = drag != null && !isPad(id)
        ? 'swipe'
        : targetNames.containsKey(id)
        ? id
        : 'button';
    return GameTarget(
      kind,
      binding(id),
      unit(asFraction(bounds.center, size)),
      radius: (bounds.shortestSide / size.shortestSide / 2).clamp(.005, 1.2),
      end: drag == null ? const Offset(.7, .5) : Offset(drag.$1, drag.$2),
      stick: kind.endsWith('Stick')
          ? StickSettings.fromJson(
              (kind == 'leftStick' ? profile.leftStick : profile.rightStick)
                  .toJson(),
            )
          : null,
      style: profile.style,
      art: id,
      toggleMode: placement.toggleMode,
      alpha: placement.opacity,
      fill: placement.backgroundColor,
      ink: placement.textColor,
    );
  }

  GameLayout fromController(
    bool wide,
    double aspect, {
    bool includeUnbound = false,
  }) {
    final size = Size(aspect * 1000, 1000);
    final layout = GameLayout([], profile.overlayOpacity.clamp(.15, 1));
    final saved = wide ? profile.landscape : profile.portrait;
    final used = <int>{};
    for (final id in modePositions(profile.style, wide).keys) {
      if (id == 'menu' || saved[id]?.visible != true) continue;
      final t = importButton(id, wide, size);
      for (var i = 0; i < t.keys.length; i++) {
        if (!used.add(t.keys[i])) t.keys[i] = 0;
      }
      if (includeUnbound || t.keys.any((k) => k != 0)) layout.items.add(t);
    }
    return layout;
  }
}

// PC to Android preview. Send only the requested orientation and PC
// control bank. The phone sends the active pair back when the user saves.
Map<String, dynamic> phoneDraft(
  GameLayout layout,
  GameTemplates catalog,
  bool enabled,
  bool labels, {
  double? aspect,
}) {
  final bank = <Map<String, dynamic>>[];
  for (final kind in targetNames.keys) {
    final keys = catalog.binding(kind);
    if (keys.every((k) => k == 0)) continue;
    bank.add(GameTarget(kind, keys, const Offset(.5, .5)).toJson());
  }
  return {
    'layout': layout.toJson(),
    'enabled': enabled,
    'labels': labels,
    'bank': bank,
    if (aspect != null && aspect > 0)
      'controller': catalog
          .fromController(aspect > 1, aspect, includeUnbound: true)
          .toJson(),
    'legend': {
      for (int i = 4; i <= 231; i++)
        if (PcGamepadProfile.validUsage(i)) i.toString(): shortKey(i),
    },
  };
}

// Offline starting point. The live editor always receives the current
// keyboard bank from the connected PC.
String defaultPhoneDraft() => jsonEncode(
  phoneDraft(
    GameLayout(),
    GameTemplates(
      ControllerProfile(
        name: 'KumaKeys',
        pcBindings: Map.of(edenPcKeyboardBindings),
      ),
    ),
    false,
    true,
  ),
);
