// SPDX-License-Identifier: GPL-3.0-or-later
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

@JS('kbUI.read')
external JSString? _read(JSString key);
@JS('kbUI.save')
external void _save(JSString key, JSString value);

typedef Report = void Function(int type, Uint8List bytes);
const controllerChannel = CastControls();
bool validOverlaySource(String source) =>
    RegExp(r'^[0-9a-f]{32}$').hasMatch(source);

class CastControls {
  const CastControls();
  static Report? keyboard;
  static int session = 0;
  static String scope = '';
  static bool phone = false;
  Future<Map<K, V>?> invokeMapMethod<K, V>(String name) async => {
    'status': keyboard == null ? 'idle' : 'connected',
    'session': session,
  }.cast<K, V>();
  Future<T?> invokeMethod<T>(String name, [Map<String, dynamic>? args]) async {
    if (name.endsWith('Profiles')) {
      final source = args?['sourceId'] as String?;
      if (source != null && !validOverlaySource(source))
        throw const FormatException();
      final store = name.contains('Overlay')
          ? 'layouts-${source ?? "local"}'
          : name.contains('PcGamepad')
          ? 'keyboard'
          : 'controllers-$scope';
      final key = 'koibeam.v1.$store'.toJS;
      if (name.startsWith('load')) return _read(key)?.toDart as T?;
      _save(key, (args!['json'] as String).toJS);
    } else if (args?['session'] == session && keyboard != null) {
      if (name == 'edit') {
        final bytes = utf8.encode(args!['text']);
        if (bytes.length > 1024)
          throw const FormatException('Text is too long.');
        if (phone) {
          if (args['deletes'] == 1)
            keyboard!(73, Uint8List.fromList([2, 42, 0]));
          if (bytes.isNotEmpty)
            keyboard!(73, Uint8List.fromList([3, ...bytes]));
        } else {
          keyboard!(
            66,
            Uint8List.fromList([args['modifiers'], args['deletes'], ...bytes]),
          );
        }
      } else if (!phone && name == 'keyboardState') {
        final int c = args!['consumer'];
        keyboard!(
          64,
          Uint8List.fromList([
            ...(args['bytes'] as Uint8List),
            c & 255,
            c >> 8,
          ]),
        );
      } else if (!phone && name == 'keyboardRelease') {
        keyboard!(64, Uint8List(8));
      }
    }
    // Editor test pages are local. They never start a second input transport.
    return null;
  }
}
