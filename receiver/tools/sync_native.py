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
for n in ('app_settings','control_options','controller_controls','controller_model','citra_positions','eden_controls','eden_layout','editor_controls','keyboard_deck','keyboard_model','layout_editor','layout_modes','live_view','pc_gamepad_model','pc_touch','phone_mappings','strato_art'):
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
    ('input = widget.android ? ControllerInput(profile) : pcInput(profile);','''input = widget.android && webTouch ? ControllerInput(profile) : pcInput(profile);
      externalController = input;'''),
    ('input?.removeListener(change);','if (externalController == input) externalController = null;\n    input?.removeListener(change);'),
    ('if (!widget.android && widget.hideOverlays)', 'if (widget.hideOverlays)'),
    ('if (!widget.android)\n                  KeyHints', 'if (!webTouch)\n                  KeyHints'))
adapt('kuma/keyboard_deck.dart',("import 'dart:io';","import '../web_support.dart';"),
    ('Platform.isWindows','!webTouch'),('Platform.isAndroid','webTouch'),
    ('  KeyboardLayer layer = KeyboardLayer.function;', '  late KeyboardLayer layer = openMedia ? KeyboardLayer.media : KeyboardLayer.function;'),
    ('physical: desktop || !webTouch','physical: !webTouch'),
    ("'Type in the active Windows app. Use the English (US) keyboard layout.'","'Type in the active Windows app. Use the English (US) keyboard layout.'"))
for n in ['kuma/pc_touch.dart','kuma/layout_editor.dart']:
    adapt(n,('if (video != null) Texture(textureId: video.texture),','if (video != null) const SizedBox.expand(),'),
      ('backgroundColor: Colors.black,','backgroundColor: videoCanvasColor,'),
      ("import 'package:flutter/material.dart';","import 'package:flutter/material.dart';\nimport '../web_support.dart' show videoCanvasColor;"))
# A touch browser can type into either host using the same editing field.
adapt('kuma/keyboard_deck.dart', ('!desktop && webTouch','webTouch'), ('if (!desktop)\n                TextField(', 'if (!desktop || webTouch)\n                TextField('), ('if (!supportedText(delta.text) || delta.text.length > 1024)', 'if ((!desktop && !supportedText(delta.text)) || delta.text.length > 1024)'))
# Display media keys immediately when the user picked Device controls.
adapt('kuma/keyboard_deck.dart',
 ('    text.addListener(edited);', '''    text.addListener(edited);
    if (!webTouch && !openMedia && !desktop) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) startTyping(physical: true);
      });
    }'''),
 ("                  'Keyboard',", "                  openMedia ? 'Device controls' : 'Keyboard',"),
 ("                  'Type in the active Windows app. Use the English (US) keyboard layout.',", "                  openMedia ? 'Control the active Windows session.' : 'Type in the active Windows app. Use the English (US) keyboard layout.',"),
 ('      if (!desktop) ...[\n        SegmentedButton','      if (!desktop && !openMedia) ...[\n        SegmentedButton'),
 ('              keyBank(),','              if (!openMedia) keyBank(),'),
 ('              Wrap(\n                spacing: 8,\n                crossAxisAlignment:', '''              if (openMedia) ...[keyBank(), const SizedBox(height: 12)],
              Wrap(
                spacing: 8,
                crossAxisAlignment:'''))
adapt('branding.dart',('  return ThemeData(', """  return ThemeData(
    fontFamily: 'Roboto',
    fontFamilyFallback: const ['ControllerSymbols'],"""))
adapt('kuma/live_view.dart', ('              style: const TextStyle(', """              style: const TextStyle(
                fontFamilyFallback: ['ControllerSymbols'],"""))
for n in ['kuma/pc_touch.dart','kuma/layout_editor.dart']:
    adapt(n, ('show videoCanvasColor;', 'show videoCanvasColor, PreviewSlot;'),
      ('if (video != null) const SizedBox.expand(),', 'if (video != null) const PreviewSlot(),'))
