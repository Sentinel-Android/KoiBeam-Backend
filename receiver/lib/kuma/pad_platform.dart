// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:convert';
import 'dart:js_interop';

import 'raw_pad.dart';

@JS('kbUI.pads')
external JSString _list();
@JS('kbUI.padState')
external JSString? _read(JSString key, int owner);
@JS('kbUI.releasePad')
external void _release(int owner);
@JS('kbUI.supportsHid')
external bool supportsHid();
@JS('kbUI.connectKuma')
external JSPromise<JSString> _connect();
@JS('kbUI.read')
external JSString? _load(JSString key);
@JS('kbUI.save')
external void _save(JSString key, JSString data);

Future<String> connectKuma() async => (await _connect().toDart).toDart;
Future<Map<String, String>> listPads() async =>
    Map<String, String>.from(jsonDecode(_list().toDart));

RawFrame? readRaw(String key) {
  final v = _read(key.toJS, 0);
  if (v == null) return null;
  final state = jsonDecode(v.toDart);
  return state is Map ? RawFrame.decode(state) : null;
}

JSString _storage(String key, RawFrame f) =>
    'koibeam.v1.input.${f.shape}.$key'.toJS;
RawLayout layoutFor(String key, RawFrame f) {
  try {
    final data = _load(_storage(key, f))?.toDart;
    if (data != null) return RawLayout.decode(jsonDecode(data), f);
  } catch (_) {
    /* Ignore incompatible browser settings. */
  }
  return RawLayout.defaults(f, key);
}

void saveLayout(String key, RawFrame f, RawLayout l) {
  _save(_storage(key, f), jsonEncode(l.encode()).toJS);
}

final _bindings = <int, ({String shape, RawLayout layout})>{};
Future<List<num>?> readPad(String key, int owner, {required bool armed}) async {
  final raw = _read(key.toJS, owner);
  if (raw == null) {
    _bindings.remove(owner);
    return null;
  }
  final state = jsonDecode(raw.toDart);
  if (state is List) return List<num>.from(state);
  final f = RawFrame.decode(state);
  // A held trigger at connection can look like a centred stick.
  // Re-evaluate inferred layouts until the native neutral gate is satisfied.
  if (!armed || _bindings[owner]?.shape != f.shape) {
    _bindings[owner] = (shape: f.shape, layout: layoutFor(key, f));
  }
  return _bindings[owner]!.layout.sample(f);
}

Future<void> stopPad(int owner) async {
  _bindings.remove(owner);
  _release(owner);
}
