// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:convert';
import 'dart:js_interop';

@JS('kbUI.pads')
external JSString _list();
@JS('kbUI.padState')
external JSString? _read(JSString key);

Future<Map<String, String>> listPads() async =>
    Map<String, String>.from(jsonDecode(_list().toDart));
Future<List<num>?> readPad(String key, int owner) async {
  final raw = _read(key.toJS);
  return raw == null ? null : List<num>.from(jsonDecode(raw.toDart));
}

Future<void> stopPad(int owner) async {}
