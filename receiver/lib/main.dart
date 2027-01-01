// SPDX-License-Identifier: GPL-3.0-or-later
// Receiver-only bridge. The web shell owns pairing, transport and host grants.
// The widgets own all layout, editor, keyboard and gamepad behavior.
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'branding.dart';
import 'controls.dart';
import 'game_editor.dart';
import 'game_layout.dart';
import 'game_overlay.dart';
import 'kuma/channel.dart';
import 'kuma/keyboard_deck.dart';
import 'kuma/live_view.dart';
import 'phone_deck.dart';
import 'touch.dart';
import 'web_support.dart';

@JS('kbUI.ready')
external void ready(JSFunction receive);
@JS('kbUI.frame')
external void sendFrame(int session, int epoch, int kind, JSUint8Array data);
@JS('kbUI.notify')
external void notify(int session, int epoch, JSString payload);

final current = ValueNotifier<Map<String, dynamic>>({});
final clock = Stopwatch()..start();
GameBook book = GameBook();
final shared = <String>{};
int connection = -1, epoch = -1;
Future<void> pending = Future.value();

void event(Map<String, dynamic> message) =>
    notify(connection, epoch, jsonEncode(message).toJS);
void describeBook({bool? enable, bool? hidden}) {
  final available = shared.contains(book.ids[book.selected]);
  event({
    'event': 'layout',
    'available': available,
    'keys':
        available &&
        (book.current(false).hasKeys || book.current(true).hasKeys),
    'title': available ? book.names[book.selected] : '',
    if (enable != null) 'enable': enable,
    if (hidden != null) 'hidden': hidden,
  });
}

// Keep each phone's keys separate. Only a fresh share can activate an entry.
Future<void> exchange(int session, Map<String, dynamic> m) async {
  bool valid() => connection == session;
  if (!valid()) return;
  final int action = m['action'], tag = m['tag'];
  final bool wide = m['wide'];
  void reply(List<int> bytes) {
    if (bytes.length + 1 > 24576) throw const FormatException();
    if (valid())
      sendFrame(session, epoch, 74, Uint8List.fromList([tag, ...bytes]).toJS);
  }

  try {
    final String raw = m['body'];
    if (action == 5) {
      final data = jsonDecode(raw) as Map;
      final source = data['sourceId'] as String;
      if (!validOverlaySource(source)) throw const FormatException();
      var next = GameBook(sourceId: source);
      if (data['profileId'] != null) {
        try {
          next = await GameBook.load(sourceId: source);
        } catch (_) {}
        next.refresh(data);
      }
      if (!valid()) return;
      book = next;
      shared.clear();
      if (data['profileId'] != null) shared.add(book.ids[book.selected]);
      describeBook(hidden: data['hideOverlays'] == true);
      try {
        await book.save();
      } catch (_) {
        if (valid()) event({'event': 'storage'});
      }
    } else if (action == 1 || action == 4) {
      if (raw.isNotEmpty && !validOverlayId(raw)) throw const FormatException();
      if (action == 4) {
        reply(utf8.encode(jsonEncode(book.bindings(raw))));
        return;
      }
      final bank = await GameTemplates.load();
      if (!valid()) return;
      final i = book.ids.indexOf(raw);
      final index = wide ? 1 : 0;
      final model = phoneDraft(
        i < 0 ? GameLayout() : book.layouts[i][index],
        bank,
        m['enabled'] == true,
        i < 0 || book.visibility[i][index],
        aspect: (m['aspect'] as num).toDouble(),
      );
      model['overlayProfiles'] = true;
      model['bindings'] = book.bindings(raw);
      var bytes = utf8.encode(jsonEncode(model));
      if (bytes.length + 1 > 24576) {
        model.remove('controller');
        bytes = utf8.encode(jsonEncode(model));
      }
      reply(bytes);
    } else if (action == 3) {
      final data = jsonDecode(raw) as Map;
      final next = GameBook.decode(book.encode())..accept(data, wide);
      try {
        await next.save();
      } catch (_) {
        if (valid()) event({'event': 'storage'});
      }
      if (!valid()) return;
      book = next;
      shared.add(book.ids[book.selected]);
      reply([1]);
      describeBook(
        enable: data['enabled'] == true,
        hidden: data['hideOverlays'],
      );
    }
  } catch (_) {
    if (action != 5) reply([0]);
    if (valid()) event({'event': 'invalid', 'action': action});
  }
}

List<num>? previous;
void controller(List values) {
  final input = externalController;
  if (input == null) {
    previous = null;
    return;
  }
  bool changed(int n) => previous == null || previous![n] != values[n];
  const ids = [
    'south',
    'east',
    'west',
    'north',
    'l1',
    'r1',
    'l2',
    'r2',
    'select',
    'start',
    'l3',
    'r3',
    '',
    '',
    '',
    '',
    'home',
  ];
  for (var i = 0; i < ids.length; i++) {
    if (ids[i].isNotEmpty && changed(i))
      input.action(ids[i], (values[i] as num).toDouble());
  }
  if (changed(12) || changed(13) || changed(14) || changed(15)) {
    input.dpad(
      (values[15] - values[14]).round(),
      (values[13] - values[12]).round(),
    );
  }
  for (final i in [17, 19]) {
    if (changed(i) || changed(i + 1))
      input.stick(i == 17, values[i].toDouble(), values[i + 1].toDouble());
  }
  previous = values.cast<num>();
}

void receive(JSString raw) {
  final m = jsonDecode(raw.toDart) as Map<String, dynamic>;
  final int generation = m['session'];
  if (generation < connection) return;
  if (generation != connection) {
    connection = generation;
    shared.clear();
    book = GameBook();
    pending = Future.value();
  }
  if (m['event'] == 'exchange') {
    pending = pending.then((_) => exchange(generation, m));
    return;
  }
  if (m['epoch'] < epoch) return;
  if (m['event'] == 'controller') {
    if (m['epoch'] == epoch &&
        !CastControls.phone &&
        current.value['pane'] == 'game')
      controller(m['values']);
    return;
  }
  if (m['epoch'] != epoch) {
    previous = null;
    epoch = m['epoch'];
    final int ticket = epoch;
    webTouch = m['touch'];
    CastControls.session = ticket;
    CastControls.phone = m['phone'];
    CastControls.scope =
        '${m['phone'] ? 'phone' : 'pc'}-${webTouch ? 'touch' : 'keys'}';
    CastControls.keyboard =
        m['pane'] == (CastControls.phone ? 'device' : 'keys')
        ? (kind, bytes) => sendFrame(generation, ticket, kind, bytes.toJS)
        : null;
  }
  current.value = m;
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    ValueListenableBuilder<Map<String, dynamic>>(
      valueListenable: current,
      builder: (context, m, _) {
        if (m.isEmpty || m['pane'] == 'none') return const SizedBox.shrink();
        final theme = brandTheme(
          m['dark'] ? Brightness.dark : Brightness.light,
        );
        return MaterialApp(
          key: ValueKey(m['epoch']),
          debugShowCheckedModeBanner: false,
          theme: theme.copyWith(
            platform: webTouch
                ? TargetPlatform.android
                : TargetPlatform.windows,
          ),
          color: Colors.transparent,
          home: Receiver(m),
        );
      },
    ),
  );
  ready(receive.toJS);
}

class Receiver extends StatefulWidget {
  const Receiver(this.config, {super.key});
  final Map<String, dynamic> config;
  @override
  State<Receiver> createState() => _ReceiverState();
}

class _ReceiverState extends State<Receiver> {
  late final int ticket = widget.config['epoch'],
      generation = widget.config['session'];
  final phoneKeys = PhoneKeyEdges();
  final view = ValueNotifier<CastView?>(null);
  Object? lease;
  bool get valid => mounted && ticket == epoch && generation == connection;
  void close() {
    if (valid) event({'event': 'close'});
  }

  void emit(int kind, Uint8List bytes) {
    if (valid) sendFrame(generation, ticket, kind, bytes.toJS);
  }

  void updateView() {
    view.value = (
      texture: 0,
      aspect: (widget.config['aspect'] as num).toDouble(),
    );
  }

  @override
  void initState() {
    super.initState();
    updateView();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!valid) return;
      event({'event': 'painted'});
      if (widget.config['pane'] ==
          (widget.config['phone'] ? 'bindings' : 'layouts'))
        openPage();
    });
  }

  @override
  void didUpdateWidget(Receiver old) {
    super.didUpdateWidget(old);
    if (old.config['aspect'] != widget.config['aspect']) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (valid) updateView();
      });
    }
  }

  @override
  void dispose() {
    view.dispose();
    super.dispose();
  }

  Future<void> openPage() async {
    if (widget.config['pane'] == 'bindings') {
      final result = await Navigator.push<GameBook>(
        context,
        MaterialPageRoute(
          builder: (_) => GameMappings(
            book: GameBook.decode(book.encode()),
            wide: view.value!.aspect > 1,
            sharedIds: Set.of(shared),
          ),
        ),
      );
      if (valid && result != null) {
        book = result;
        describeBook();
      }
    } else {
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => MappingPage(
            view: !webTouch || widget.config['phone'] ? view : null,
          ),
        ),
      );
    }
    close();
  }

  // Android replaces the entire set of contacts on each report. Keep the
  // pointer and the keyboard overlay in one frame, as the Windows app does.
  Uint8List pointer = Uint8List(0), targets = Uint8List(0);
  void contactsFrame() {
    final count = targets.isEmpty && widget.config['pane'] != 'overlays'
        ? pointer.length
        : (pointer.isEmpty ? 0 : 5);
    emit(68, Uint8List.fromList([...pointer.take(count), ...targets]));
  }

  void input(int type, Uint8List data) {
    if (widget.config['phone']) {
      if (type != 68) return;
      pointer = data;
      contactsFrame();
    } else {
      emit(type == 64 ? 71 : type, data);
    }
  }

  Widget keyboardPanel(bool phone, Map<String, dynamic> m) {
    final panel = phone
        ? PhoneDeck(
            session: ticket,
            status: m['status'] ?? 0,
            route: 0,
            close: close,
            attach: (id) => lease = id,
            detach: (id) {
              if (id == lease) lease = null;
            },
            send: (id, bytes) {
              if (!valid || lease != id) return;
              for (final cmd in phoneKeys.commands(
                bytes,
                clock.elapsedMilliseconds,
              )) {
                emit(73, cmd);
              }
            },
          )
        : KeyboardDeck(connected: true, session: ticket);

    return Material(
      color: Theme.of(context).colorScheme.surface,
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!phone)
                Align(
                  alignment: Alignment.centerRight,
                  child: IconButton(
                    onPressed: close,
                    tooltip: 'Close keyboard',
                    icon: const Icon(Icons.close),
                  ),
                ),
              panel,
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.config;
    final bool phone = m['phone'], hidden = m['hide'];
    final String pane = m['pane'];
    final bool deck = pane == (phone ? 'device' : 'keys');
    final double aspect = (m['aspect'] as num).toDouble();
    final wide = aspect > 1;
    final bool overlay = phone && (pane == 'overlays' || pane == 'test');
    final mode = switch (m['mode']) {
      'Trackpad' when !phone => FingerMode.trackpad,
      'Zoom' when !phone => FingerMode.zoom,
      _ => FingerMode.direct,
    };
    // Mirrors Casting.picture. Transparent areas of ControllerCanvas allow
    // gestures through to the plane. Actual controls own their pointer.
    final stage = Stack(
      fit: StackFit.expand,
      children: [
        Center(
          child: AspectRatio(
            aspectRatio: aspect,
            child: Stack(
              fit: StackFit.expand,
              children: [
                TouchPlane(
                  texture: 0,
                  mode: mode,
                  enabled:
                      m['pointActive'] == true &&
                      m['mode'] != 'Off' &&
                      pane != 'test' &&
                      pane != 'layouts' &&
                      pane != 'bindings',
                  send: input,
                  android: !phone,
                ),
                if (overlay)
                  GameLayer(
                    key: ValueKey(wide),
                    layout: book.current(wide),
                    show: !hidden,
                    localTest: pane == 'test',
                    showKeys: pane == 'test' || book.labels(wide),
                    running: m['pointActive'] == true,
                    send: (points) {
                      if (!valid || pane != 'overlays') return;
                      targets = contacts(points);
                      contactsFrame();
                    },
                  ),
              ],
            ),
          ),
        ),
        if (!phone && pane == 'game')
          ExcludeFocus(
            excluding: m['padActive'] != true,
            child: IgnorePointer(
              ignoring: m['padActive'] != true,
              child: Opacity(
                opacity: m['padActive'] == true ? 1 : .38,
                child: KoiOverlay(
                  android: true,
                  send: emit,
                  hideOverlays: hidden,
                  edit: () {
                    if (valid) event({'event': 'layouts'});
                  },
                ),
              ),
            ),
          ),
        if (pane == 'test')
          Align(
            alignment: Alignment.bottomCenter,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!book.current(wide).items.any((t) => t.enabled))
                      const Chip(
                        label: Text('No controls for this orientation'),
                      ),
                    FilledButton.tonalIcon(
                      onPressed: close,
                      icon: const Icon(Icons.close),
                      label: const Text('Finish test'),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
    if (!deck) return Material(color: Colors.transparent, child: stage);
    final side = m['side'] == true;
    final panel = keyboardPanel(phone, m);
    return Material(
      color: Colors.transparent,
      child: Flex(
        direction: side ? Axis.horizontal : Axis.vertical,
        children: [
          Expanded(child: stage),
          SizedBox(
            width: side ? (m['dock'] as num).toDouble() : null,
            height: side ? null : (m['dock'] as num).toDouble(),
            child: panel,
          ),
        ],
      ),
    );
  }
}
