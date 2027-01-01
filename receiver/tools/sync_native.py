"""Refresh receiver widgets from an extracted KoiBeam app source tree."""
from pathlib import Path
import shutil,sys
root=Path(__file__).resolve().parents[1]
app=Path(sys.argv[1]).resolve()
def cp(name):
    to=root/name
    to.parent.mkdir(parents=True,exist_ok=True)
    shutil.copy2(app/name,to)
for n in ['LICENSE','THIRD_PARTY_NOTICES.md','MPL-2.0.txt','DEJAVU-LICENSE.txt','lib/app_version.dart','lib/branding.dart','lib/cast_route.dart','lib/controls.dart','lib/phone_deck.dart','lib/touch.dart','lib/game_layout.dart','lib/game_overlay.dart','lib/game_editor.dart']:
    cp(n)
for n in ('app_settings','control_options','controller_controls','controller_model','citra_positions','eden_controls','eden_layout','editor_controls','keyboard_deck','keyboard_model','layout_editor','layout_modes','live_view','pc_gamepad_model','pc_touch','phone_mappings','physical_pad','strato_art'):
    cp('lib/kuma/'+n+'.dart')
for n in ['assets/eden','assets/citra','assets/fonts','third_party']:
    shutil.copytree(app/n,root/n,dirs_exist_ok=True)
def adapt(path,*pairs):
    f=root/'lib'/path
    text=f.read_text()
    for a,b in pairs:
        if a not in text:raise ValueError(f'Native code changed in {path}: {a}')
        text=text.replace(a,b)
    f.write_text(text)
adapt('controls.dart',("import 'usb_gamepad.dart';","import 'web_support.dart';"),
    ('if (!widget.android) await preparePc(store);','if (!widget.android || !webTouch) await preparePc(store);'),
    ('store.physical || widget.android','store.physical || (widget.android && webTouch)'),
    ('!widget.android && device == null','!webTouch && device == null'))
adapt('kuma/keyboard_deck.dart',("import 'dart:io';","import '../web_support.dart';"),
    ('Platform.isWindows','!webTouch'),('Platform.isAndroid','webTouch'),
    ('physical: desktop || !webTouch','physical: !webTouch'),
    ("'Type in the active Windows app. Use the English (US) keyboard layout.'","'Type in the active Windows app. Use the English (US) keyboard layout.'"))
for n in ['kuma/pc_touch.dart','kuma/layout_editor.dart']:
    adapt(n,('if (video != null) Texture(textureId: video.texture),','if (video != null) const SizedBox.expand(),'),
      ('backgroundColor: Colors.black,','backgroundColor: videoCanvasColor,'),
      ("import 'package:flutter/material.dart';","import 'package:flutter/material.dart';\nimport '../web_support.dart' show videoCanvasColor;"))
# A touch browser can type into either host using the same editing field.
adapt('kuma/keyboard_deck.dart', ('!desktop && webTouch','webTouch'), ('if (!desktop)\n                TextField(', 'if (!desktop || webTouch)\n                TextField('), ('if (!supportedText(delta.text) || delta.text.length > 1024)', 'if ((!desktop && !supportedText(delta.text)) || delta.text.length > 1024)'))
# The host selects the native deck. The same panel contains typing and media.
adapt('kuma/keyboard_deck.dart', ('    text.addListener(edited);','''    text.addListener(edited);
    if (!webTouch && !desktop) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) startTyping(physical: true);
      });
    }'''))
# Keep the native hit testing, touch/HID reports and gesture recognizers. Move
# the real video element under the transparent plane when it pans or zooms.
adapt('touch.dart', ("import 'kuma/channel.dart';", "import 'kuma/channel.dart';\nimport 'web_support.dart' show transformVideo;"),
  ('    beat = Timer.periodic', '''    matrix.addListener(() {
      if (!mounted || !context.size!.isFinite) return;
      final m = matrix.value;
      final scale = m.storage[0];
      final size = context.size!;
      transformVideo(scale, m.storage[12] + (scale-1)*size.width/2,
        m.storage[13] + (scale-1)*size.height/2);
    });
    beat = Timer.periodic'''),
  ('        child: Texture(\n          textureId: widget.texture,\n          filterQuality: FilterQuality.low,\n        ),','        child: const ColoredBox(color: Colors.transparent),'))
adapt('branding.dart',('  return ThemeData(', """  return ThemeData(
    fontFamily: 'Roboto',
    fontFamilyFallback: const ['ControllerSymbols'],"""))
adapt('kuma/live_view.dart', ('              style: const TextStyle(', """              style: const TextStyle(
                fontFamilyFallback: ['ControllerSymbols'],"""))
for n in ['kuma/pc_touch.dart','kuma/layout_editor.dart']:
    adapt(n, ('show videoCanvasColor;', 'show videoCanvasColor, PreviewSlot;'),
      ('if (video != null) const SizedBox.expand(),', 'if (video != null) const PreviewSlot(),'))
# Browser-only input setup lives below the native test and layout buttons.
adapt('kuma/editor_controls.dart',
    ('    this.openButton,','    this.openButton,\n    this.inputOptions,'),
    ('final Widget? openButton;', 'final Widget? openButton, inputOptions;'),
    ('          if (error.isNotEmpty)\n            Padding(', '          ?inputOptions,\n          if (error.isNotEmpty)\n            Padding('))
adapt('kuma/controller_controls.dart',
    ("import 'pad_platform.dart';", "import 'pad_platform.dart';\nimport 'web_pad_options.dart';"),
    ('    openButton: widget.connected', '''    inputOptions: WebPadOptions(padKey: store.padKey, devices: devices, refresh: discover),
    openButton: widget.connected'''),
    ('  late final PadBinding device;', '  late final PadBinding device;\n  PadStatus status = PadStatus.waiting;'),
    ('          ModalRoute.of(context)?.isCurrent == true,\n    );','''          ModalRoute.of(context)?.isCurrent == true,
      onStatus: (next) {
        if (mounted) setState(() => status = next);
      },
    );'''),
    ('            if (!active && !reflowing && !editingLayout)', '''            if (active && widget.preview && widget.padKey.isNotEmpty)
              Positioned(
                left: 0, right: 0, bottom: 8,
                child: IgnorePointer(child: Center(child: Material(
                  color: Colors.black87,
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Text(switch (status) {
                      PadStatus.waiting => 'Local test · Waiting for controller input',
                      PadStatus.centre => 'Release buttons and triggers, then centre both sticks',
                      PadStatus.ready => 'Local test · Ready',
                    }, style: const TextStyle(color: Colors.white)),
                  ),
                ))),
              ),
            if (!active && !reflowing && !editingLayout)'''))
adapt('kuma/physical_pad.dart',
    ('await readPad(key, owner);', 'await readPad(key, owner, armed: _armed);'))
