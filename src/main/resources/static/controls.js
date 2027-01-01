'use strict';
// All browser input is opt-in, scoped to this cast, and gated by sender grants.
// Capture listeners belong to the video surface. The toolbar is its sibling.
const controls = (() => {
  const stage = $('stage'),
    surface = $('screen'),
    host = $('appControls'),
    tools = $('tools');
  const contacts = new Map();
  let s = null,
    mode = 'Off',
    pane = 'none',
    previousMask = 0,
    previousPause = false,
    immersive = false;
  let repeat,
    zoom = 1,
    pan = [0, 0],
    buttons = 0;
  let editing = null,
    hide = false,
    hidePad = false,
    pinch = null,
    wake = null,
    forcedMobile = null;
  let serial = 0,
    epoch = 0,
    callback,
    loading = false,
    failed = false;
  let painted = -1,
    overlayInfo = {},
    keyStatus = 0,
    snapshot = false;
  let resumePane = 'none',
    queued = [];
  const toggle = (id) => (pane === id ? 'none' : id);
  const isEditor = () => pane === 'layouts' || pane === 'bindings';
  const isDeck = () => pane === 'keys' || pane === 'device';
  const isLayer = () => pane === 'game' || pane === 'overlays' || pane === 'test';
  const hasPad = () => !s.phone;
  const canPad = () => down() && hasPad() && (s.mask & 2) !== 0;
  const aspect = () =>
    movie.videoWidth && movie.videoHeight ? movie.videoWidth / movie.videoHeight : 16 / 9;
  const touchUI = () => forcedMobile ?? mobile();
  const unobstructed = () => $('drawer').hidden;
  const down = () =>
    !!(
      s?.live &&
      s.allow &&
      !s.paused &&
      !s.lost &&
      editing === null &&
      document.visibilityState !== 'hidden'
    );
  const point = () => down() && !!(s.mask & 1);
  const keyboard = () => down() && (s.phone ? point() && !!(s.options & 32) : !!(s.mask & 2));
  const clamp = (x, min, max) => Math.max(min, Math.min(max, x));
  const pressed = (id, value) => $(id).setAttribute('aria-pressed', String(value));
  const text = (id, t) => {
    $(id).querySelector('span').textContent = t;
    $(id).title = t;
    $(id).setAttribute('aria-label', t);
  };
  const button = (label, fn) => {
    const b = document.createElement('button');
    b.type = 'button';
    b.textContent = label;
    b.onclick = fn;
    tools.append(b);
    return b;
  };
  const line = (value) => {
    const p = document.createElement('p');
    p.textContent = value;
    tools.append(p);
  };
  const u8 = (...x) => new Uint8Array(x);

  // This bridge never receives an invite, a host token, or a peer connection.
  // The monotonically increasing lease also invalidates delayed key-up callbacks.
  const temporary = new Map();
  // The Gamepad API exposes model names, not stable hardware serials.
  // Keep the ordinal of identical pads while connected, even across index gaps.
  const devices = new Map();
  function connectedPads() {
    if (!canPad() || !unobstructed() || (pane !== 'game' && pane !== 'layouts') ||
        painted !== epoch || !document.hasFocus()) return [];
    let active;
    try {
      active = Array.from(navigator.getGamepads?.() || []).filter(
        p => p?.connected && p.mapping === 'standard'
      );
    } catch { return []; }
    for (const [index, record] of devices) {
      if (!active.some(p => p.index === index && p.id === record.id)) devices.delete(index);
    }
    return active.map(p => {
      if (!devices.has(p.index)) {
        let ordinal = 1;
        const occupied = Array.from(devices.values());
        while (occupied.some(d => d.id === p.id && d.ordinal === ordinal)) ordinal++;
        const name = p.id || 'Gamepad';
        devices.set(p.index, { id: p.id, ordinal, key: 'web/' + ordinal + '/' + name,
          label: name + (ordinal > 1 ? ' (' + ordinal + ')' : '') });
      }
      return [devices.get(p.index), p];
    });
  }
  window.kbUI = {
    pads() {
      return JSON.stringify(Object.fromEntries(connectedPads().map(([d]) => [d.key, d.label])));
    },
    padState(key) {
      const pair = connectedPads().find(([d]) => d.key === key);
      if (!pair) return null;
      const pad = pair[1];
      const values = Array.from({length:17}, (_,i) => pad.buttons[i]?.value || 0);
      for (let i=0; i<4; i++) values.push(Math.round((pad.axes[i] || 0)*32767)/32767);
      return JSON.stringify(values);
    },
    read(key) {
      if (temporary.has(key)) return temporary.get(key);
      try {
        return localStorage.getItem(key);
      } catch {
        return null;
      }
    },
    save(key, value) {
      try {
        localStorage.setItem(key, value);
        temporary.delete(key);
      } catch {
        temporary.set(key, value);
        if (s)
          $('help').textContent =
            'Private storage unavailable. Changes last until this tab closes.';
      }
    },
    ready(fn) {
      callback = fn;
      sync();
      const backlog = queued;
      queued = [];
      for (const msg of backlog) if (s && msg.session === serial) callback(JSON.stringify(msg));
    },
    failed(error) {
      failed = true;
      console.warn('Could not start KoiBeam controls.', error);
      for (const msg of queued) if (msg.action !== 5) wire(74, u8(msg.tag, 0), true);
      queued = [];
      editing = null;
      if (s) {
        open('none');
        $('help').textContent = 'Controls could not load. Reload the page to try again.';
      }
    },
    refresh: () => sync(),
    transformVideo(scale, x, y) {
      if (!s || s.phone || isEditor()) return;
      movie.style.transform = 'translate(' + x + 'px,' + y + 'px) scale(' + scale + ')';
    },
    preview(x, y, width, height) {
      if (!isEditor() || !s || width <= 0 || height <= 0) return;
      Object.assign(movie.style, {
        left: x + 'px',
        top: y + 'px',
        width: width + 'px',
        height: height + 'px',
      });
    },
    frame(id, lease, kind, bytes) {
      if (!s?.live || id !== serial || lease !== epoch || !s.allow) return;
      if (kind === 74) {
        if (s.overlays && editing === bytes[0] && bytes.length <= 24576) wire(74, bytes, true);
        return;
      }
      if (!unobstructed() || !down() || isEditor() || pane === 'test') return;
      if (s.phone) {
        if (kind === 73 && pane === 'device' && keyboard()) wire(73, bytes);
        if (kind !== 68 || !point() || bytes.length > 50 || bytes.length % 5) return;
        if (mode !== 'Direct' && !(pane === 'overlays' && s.overlays)) return;
        for (let i = 0; i < bytes.length; i += 5) if (bytes[i] >= 10) return;
        wire(68, bytes);
      } else if (point() && mode === 'Direct' && kind === 69) {
        wire(kind, bytes);
      } else if (point() && mode === 'Trackpad' && [70, 71].includes(kind)) {
        wire(kind, bytes);
      } else if (pane === 'game' && canPad() && [64, 65, 72].includes(kind)) {
        wire(kind, bytes);
      } else if (isDeck() && keyboard() && [64, 66].includes(kind)) {
        wire(kind, bytes);
      }
    },
    notify(id, lease, body) {
      if (!s || serial !== id || epoch !== lease) return;
      const message = JSON.parse(body);
      switch (message.event) {
        case 'close':
          open(canResume() ? resumePane : 'none');
          break;
        case 'layouts':
          open('layouts');
          break;
        case 'painted':
          painted = epoch;
          $('loadingControls').hidden = true;
          break;
        case 'storage':
          $('help').textContent = 'The browser could not save a local copy.';
          break;
        case 'invalid':
          editing = null;
          update();
          $('help').textContent = 'Save this layout again on the phone.';
          break;
        case 'layout':
          if (typeof message.enable === 'boolean' && editing === null) return;
          overlayInfo = message;
          if (typeof message.hidden === 'boolean') hide = message.hidden;
          if (typeof message.enable === 'boolean') {
            editing = null;
            open(message.enable && message.keys && point() ? 'overlays' : 'none');
          } else update();
          break;
      }
    },
  };
  function load() {
    if (loading || failed) return;
    loading = true;
    const script = document.createElement('script');
    script.src = '/receiver/flutter_bootstrap.js';
    script.onerror = window.kbUI.failed;
    document.head.append(script);
  }
  function sync() {
    if (!s) return;
    // Keep the interactive video alive under temporary menus. Both the
    // pointer hit area and the protocol gate block input while they are open.
    const active = !failed && editing === null && (!s.paused || pane === 'test') &&
      document.pointerLockElement !== surface &&
      (pane !== 'none' || (mode !== 'Off' && point()));
    const shown = active && unobstructed();
    const side = stage.clientWidth >= 700;
    const dock = active && isDeck() ? (side ? 364 : Math.round(stage.clientHeight * 0.52)) : 0;
    stage.style.setProperty('--deck', (side ? dock : 0) + 'px');
    surface.style.width = side && dock ? 'calc(100% - ' + dock + 'px)' : '';
    surface.style.height = !side && dock ? 'calc(100% - ' + dock + 'px)' : '';
    host.dataset.mode = mode;
    host.classList.toggle('active', shown);
    host.classList.toggle('editor', shown && isEditor());
    if (!isEditor()) for (const k of ['left', 'top', 'width', 'height']) movie.style[k] = '';
    host.setAttribute('aria-hidden', String(!shown));
    host.dataset.pane = pane;
    $('loadingControls').hidden = !shown || painted === epoch;
    if (shown) load();
    callback?.(
      JSON.stringify({
        session: serial,
        epoch,
        pane: active ? (pane === 'none' ? 'video' : pane) : 'none',
        mode, side, dock, immersive,
        pointActive: point(),
        padActive: canPad(),
        phone: !!s.phone,
        touch: touchUI(),
        dark: document.documentElement.classList.contains('dark'),
        aspect: aspect(),
        hide: pane === 'game' ? hidePad : pane !== 'test' && hide,
        status: keyStatus,
      }),
    );
  }
  function release() {
    if (s?.live && s.allow) wire(s.phone ? 68 : 67, u8(), true);
    contacts.clear();
    pinch = null;
    buttons = 0;
    if (document.pointerLockElement === surface) document.exitPointerLock?.();
  }
  function permit(name) {
    switch (name) {
      case 'game':
      case 'layouts':
        return canPad();
      case 'keys':
        return !s.phone && keyboard();
      case 'device':
        return s.phone && keyboard();
      case 'bindings':
        return !touchUI() && point() && s.overlays && overlayInfo.available;
      case 'test':
        return point() && s.overlays && overlayInfo.available;
      case 'overlays':
        return !touchUI() && point() && s.overlays && overlayInfo.keys;
      default:
        return name === 'none';
    }
  }
  function canResume() {
    return (isEditor() || isDeck() || pane === 'test') && permit(resumePane);
  }
  function open(next) {
    if (!s || !permit(next)) next = 'none';
    if (next !== 'none' && failed) {
      panel('Controls unavailable');
      line('The controls could not load. Reload this page and create a new invite.');
      return;
    }
    release();
    resumePane = isLayer() && pane !== 'test' ? pane : 'none';
    epoch++;
    pane = next;
    resetZoom();
    closePanel();
    update();
    if (document.activeElement instanceof HTMLButtonElement) document.activeElement.blur();
  }
  function update() {
    if (!s) return;
    const allow = s.allow;
    // A controls pause keeps each selection. Invalidate the input session
    // on both edges so held contacts cannot be replayed on resume.
    if (previousMask !== s.mask || previousPause !== s.paused) {
      previousMask = s.mask;
      previousPause = s.paused;
      epoch++;
      closePanel();
    }
    // Cast pause hides live layers. Keep the selection so Resume uses the
    // previous configuration. Deck and editor sessions still close.
    const keepSelection = allow && !s.lost && s.paused && document.visibilityState !== 'hidden';
    const held = (down() || keepSelection) && (
      (pane === 'game' && hasPad()) ||
      (s.overlays && overlayInfo.available &&
        (pane === 'test' || (pane === 'overlays' && !touchUI() && overlayInfo.keys)))
    );
    if (!held && !permit(pane)) {
      release();
      epoch++;
      pane = 'none';
    }
    if (!(s.mask & 1) || s.paused || s.lost || !allow) editing = null;
    if (!keepSelection && !down() && editing === null && mode !== 'Off') {
      mode = 'Off';
      resetZoom();
      release();
      epoch++;
    }
    if (!allow || s.paused || !s.mask || s.lost) {
      editing = null;
      closePanel();
      release();
    }
    const castPaused = s.paused && !s.lost;
    const inputPaused = allow && !s.lost && s.mask !== (s.phone ? 1 : 3);
    const pauseText = !s.mask ? 'All input paused by the sender'
      : s.mask & 1 ? 'Gamepad paused by the sender' : 'Touch paused by the sender';
    $('castPause').hidden = !castPaused;
    $('pausedInput').hidden = !inputPaused || castPaused;
    $('pausedInput').textContent = inputPaused ? pauseText : '';
    $('source').textContent = castPaused
      ? 'Casting paused by the sender' : s.phone ? 'Android screen' : 'Windows screen';
    $('access').textContent = castPaused
      ? 'The sender can resume the cast. Audio and controls are paused.'
      : inputPaused ? pauseText
      : !allow ? 'View only'
      : editing !== null ? 'Editing on phone'
      : pane === 'test' ? 'Local test'
      : pane !== 'none' || mode !== 'Off' ? 'Controls active' : 'Controls available';
    $('help').textContent = castPaused && inputPaused ? pauseText :
      (touchUI() ? 'Touch browser' : 'Desktop browser') +
      ' · ' +
      (s.phone ? 'Android host' : 'Windows host');
    $('touch').hidden = !allow || s.paused;
    $('touch').disabled = !point();
    $('keys').hidden = !allow || s.paused || s.phone;
    $('keys').disabled = !keyboard();
    $('device').hidden = !allow || s.paused || !s.phone || !(s.options & 32);
    $('device').disabled = !keyboard();
    $('lock').hidden = !allow || s.paused || s.phone || touchUI() || !surface.requestPointerLock;
    $('lock').disabled = !point();
    for (const id of ['game', 'layouts']) {
      $(id).hidden = !allow || s.paused || !hasPad();
      $(id).disabled = !canPad();
    }
    for (const id of ['overlays', 'bindings', 'test']) {
      $(id).hidden = !allow || !s.phone || !s.overlays ||
        (touchUI() && id !== 'test') || (s.paused && id !== 'overlays');
      $(id).disabled = !point();
    }
    $('hide').disabled = pane === 'game' ? !canPad() : !point();
    $('hide').hidden = s.paused || !isLayer() || pane === 'test';
    const artworkHidden = pane === 'game' ? hidePad : hide;
    text('hide', artworkHidden ? 'Show overlays' : 'Hide overlays');
    $('mode').hidden = !allow || s.paused || s.phone || mode === 'Off';
    $('mode').disabled = !point();
    $('hide').querySelector('b').textContent = artworkHidden ? '\uF4A0' : '\uF4A1';
    pressed('hide', !artworkHidden);
    text('mode', mode);
    text('touch', touchUI() ? 'Touch' : 'Mouse & touch');
    pressed('touch', mode !== 'Off');
    for (const id of ['keys', 'device', 'game', 'overlays', 'test', 'layouts', 'bindings'])
      pressed(id, pane === id);
    if (!castPaused && pane === 'overlays') $('help').textContent = 'Overlays · ' + overlayInfo.title;
    if (!castPaused && pane === 'test') $('help').textContent = 'Test overlays · Input stays in this browser';
    resize();
  }
  for (const id of ['game', 'layouts', 'keys', 'device', 'overlays', 'test', 'bindings']) {
    $(id).onclick = () => {
      if (!permit(id)) {
        panel('Overlays');
        line(
          !point()
            ? 'Enable Touch on the casting phone.'
            : 'Save a layout with assigned keys in Overlays on the casting phone.',
        );
        return;
      }
      open(pane === id && canResume() ? resumePane : toggle(id));
    };
  }
  // Toggling artwork should not steal the Flutter view's keyboard focus.
  $('hide').addEventListener('mousedown', e => e.preventDefault());
  $('hide').onclick = () => {
    if (pane === 'game') hidePad = !hidePad;
    else hide = !hide;
    update();
  };
  function feedback(code) {
    keyStatus = code;
    if (isDeck()) sync();
  }
  host.oncontextmenu = (e) => e.preventDefault();
  function closePanel() {
    $('drawer').hidden = true;
    tools.replaceChildren();
  }
  function interruptInput() {
    release();
    if (mode !== 'Zoom' || isLayer() || isDeck()) {
      epoch++;
      resetZoom();
    }
  }
  function panel(title) {
    interruptInput();
    $('panelTitle').textContent = title;
    $('drawer').hidden = false;
    tools.replaceChildren();
    sync();
  }
  $('closePanel').onclick = () => {
    closePanel();
    sync();
  };
  $('stats').onclick = () => {
    panel('Session details');
    line($('source').textContent + ' · ' + $('route').textContent);
    line($('metrics').textContent);
    if (s.detail) line(s.detail);
    line((s.audio ? 'System audio · Opus' : 'Video only') + ' · H.264');
    line('Resolution, FPS and access are set on the sending device.');
    button(touchUI() ? 'Use desktop controls' : 'Use touch controls', () => {
      forcedMobile = !touchUI();
      epoch++;
      hidePad = false;
      resetZoom();
      closePanel();
      update();
    });
  };
  function videoRect() {
    const box = surface.getBoundingClientRect();
    const scale = Math.min(
      box.width / (movie.videoWidth || 16),
      box.height / (movie.videoHeight || 9),
    );
    const w = (movie.videoWidth || 16) * scale,
      h = (movie.videoHeight || 9) * scale;
    return { x: box.left + (box.width - w) / 2, y: box.top + (box.height - h) / 2, w, h, box };
  }

  function resize() {
    sync();
  }
  function resetZoom() {
    zoom = 1;
    pan = [0, 0];
    movie.style.transform = '';
  }
  function chooseTouch(next) {
    if (!point()) return;
    release();
    if (mode === 'Off' || next === 'Off') {
      epoch++;
      resetZoom();
    }
    mode = next;
    closePanel();
    update();
  }
  $('touch').onclick = () => chooseTouch(mode === 'Off' ? 'Direct' : 'Off');
  $('mode').onclick = () => {
    if (s.phone || !point()) return;
    panel('Touch mode');
    for (const m of ['Direct', 'Trackpad', 'Zoom']) {
      button(m, () => chooseTouch(m)).setAttribute('aria-pressed', String(mode === m));
    }
    line('Direct sends taps and drags. Zoom changes only this view.');
    line('Trackpad moves the PC pointer. Tap to click or use two fingers to scroll.');
  };
  function pos(e, bound = false) {
    const r = videoRect(),
      x = (e.clientX - r.x) / r.w,
      y = (e.clientY - r.y) / r.h;
    if (!bound && (x < 0 || y < 0 || x > 1 || y > 1)) return null;
    return [clamp(x, 0, 1), clamp(y, 0, 1)];
  }
  function direct() {
    if (!point()) return;
    const pts = [...contacts.values()].filter((v) => v.p).map((v) => [v.id, ...v.p]);
    const data = new DataView(new ArrayBuffer(pts.length * 5));
    pts.forEach(([id, x, y], i) => {
      data.setUint8(i * 5, id);
      data.setUint16(i * 5 + 1, Math.round(65535 * clamp(x, 0, 1)));
      data.setUint16(i * 5 + 3, Math.round(65535 * clamp(y, 0, 1)));
    });
    wire(s.phone ? 68 : 69, new Uint8Array(data.buffer));
  }
  function mouse(dx = 0, dy = 0, wheel = 0) {
    if (!point() || s.phone) return;
    const m = new DataView(new ArrayBuffer(7));
    [dx, dy, wheel].forEach((n, i) => m.setInt16(i * 2, clamp(Math.round(n), -32767, 32767)));
    m.setUint8(6, buttons & 7);
    wire(70, new Uint8Array(m.buffer));
  }
  function surfaceReady() {
    return point() && pane === 'none' && unobstructed() && (failed || document.pointerLockElement === surface);
  }
  surface.oncontextmenu = (e) => e.preventDefault();
  surface.onpointerdown = (e) => {
    e.preventDefault();
    if (!$('drawer').hidden) {
      closePanel();
      sync();
      return;
    }
    if (!surfaceReady()) return;
    if (document.pointerLockElement === surface) {
      buttons = e.buttons;
      mouse();
      return;
    }
    if (mode === 'Off' || contacts.size >= 10) return;
    const p = pos(e);
    if (!p) return;
    surface.setPointerCapture(e.pointerId);
    const ids = new Set([...contacts.values()].map((c) => c.id));
    let id = 0;
    while (ids.has(id)) id++;
    const item = {
      id,
      x: e.clientX,
      y: e.clientY,
      start: performance.now(),
      p: mode === 'Direct' ? p : null,
      moved: false,
    };
    contacts.set(e.pointerId, item);
    if (mode === 'Direct') direct();
    if (mode === 'Trackpad' && e.pointerType === 'mouse') {
      buttons = e.buttons;
      mouse();
    }
    if (mode === 'Zoom' && contacts.size === 2) pinch = { d: distance(), z: zoom };
  };
  const distance = () => {
    const [a, b] = contacts.values();
    return Math.max(1, Math.hypot(a.x - b.x, a.y - b.y));
  };
  surface.onpointermove = (e) => {
    if (!surfaceReady()) return;
    if (document.pointerLockElement === surface) {
      mouse(e.movementX, e.movementY);
      return;
    }
    const c = contacts.get(e.pointerId);
    if (!c) {
      if (mode === 'Trackpad' && e.pointerType === 'mouse') mouse(e.movementX, e.movementY);
      return;
    }
    const dx = e.clientX - c.x,
      dy = e.clientY - c.y;
    c.x = e.clientX;
    c.y = e.clientY;
    c.travel = (c.travel || 0) + Math.abs(dx) + Math.abs(dy);
    c.moved = c.travel > 8;
    if (mode === 'Direct') {
      c.p = pos(e, true);
      direct();
    }
    if (mode === 'Trackpad') {
      if (contacts.size > 1) {
        for (const v of contacts.values()) v.moved = true;
        mouse(0, 0, -dy * 4);
      } else mouse(dx * 1.45, dy * 1.45);
    }
    if (mode === 'Zoom') {
      if (pinch && contacts.size === 2) zoom = clamp((pinch.z * distance()) / pinch.d, 1, 4);
      else {
        pan[0] += dx;
        pan[1] += dy;
      }
      if (zoom === 1) pan = [0, 0];
      movie.style.transform = 'translate(' + pan[0] + 'px,' + pan[1] + 'px) scale(' + zoom + ')';
    }
  };
  function up(e) {
    if (document.pointerLockElement === surface) {
      buttons = e.buttons;
      mouse();
      return;
    }
    const c = contacts.get(e.pointerId);
    if (!c) return;
    contacts.delete(e.pointerId);
    pinch = null;
    if (mode === 'Direct') direct();
    if (mode === 'Trackpad') {
      if (e.pointerType !== 'mouse' && !c.moved && e.type === 'pointerup' && !contacts.size) {
        buttons = performance.now() - c.start > 500 ? 2 : 1;
        mouse();
      }
      buttons = 0;
      mouse();
    }
  }
  surface.onpointerup = surface.onpointercancel = surface.onlostpointercapture = up;
  surface.onwheel = (e) => {
    if (surfaceReady() && (mode === 'Trackpad' || document.pointerLockElement === surface)) {
      e.preventDefault();
      mouse(0, 0, -e.deltaY);
    }
  };
  host.addEventListener('wheel', (e) => {
    const box = surface.getBoundingClientRect();
    if (mode !== 'Trackpad' || !unobstructed() || isEditor() || pane === 'test' ||
        e.clientX > box.right || e.clientY > box.bottom) return;
    e.preventDefault();
    mouse(0, 0, -e.deltaY);
  }, { passive: false });
  $('lock').onclick = async () => {
    if (!point()) return;
    release();
    resetZoom();
    mode = 'Trackpad';
    epoch++;
    pane = 'none';
    closePanel();
    update();
    try {
      await surface.requestPointerLock();
    } catch {
      $('help').textContent = 'Pointer lock is unavailable in this browser.';
    }
  };
  document.addEventListener('pointerlockchange', () => {
    buttons = 0;
    mouse();
    pressed('lock', document.pointerLockElement === surface);
    sync();
  });

  function overlay(data) {
    if (!s?.live || !s.allow || !s.overlays || data.length < 3 || data.length > 24576) return;
    const [action, tag, wide] = data;
    if (action === 6) {
      hide = !!wide;
      update();
      return;
    }
    if (action === 2) {
      if (editing === tag) {
        editing = null;
        open(permit(resumePane) ? resumePane : 'none');
      }
      return;
    }
    if (action === 5) {
      if (snapshot || tag || wide || editing !== null) return;
      snapshot = true;
    } else if (
      failed ||
      !(s.mask & 1) ||
      s.paused ||
      isEditor() ||
      (action === 1 ? editing !== null : ![3, 4].includes(action) || tag !== editing)
    ) {
      wire(74, u8(tag, 0), true);
      return;
    }
    const enabled = pane === 'overlays';
    if (action === 1) {
      release();
      resumePane = enabled ? 'overlays' : 'none';
      editing = tag;
      epoch++;
      pane = 'none';
      resetZoom();
      update();
    }
    const msg = {
      event: 'exchange',
      session: serial,
      action,
      tag,
      wide: !!wide,
      aspect: aspect(),
      enabled,
      body: dec.decode(data.subarray(3)),
    };
    if (callback) callback(JSON.stringify(msg));
    else {
      queued.push(msg);
      load();
    }
  }
  function fullLayout(value) {
    release();
    if (!isEditor()) {
      epoch++;
      resetZoom();
    }
    immersive = value;
    stage.classList.toggle('play', value);
    document.documentElement.classList.toggle('play', value);
    text('full', value ? 'Exit full screen' : 'Full screen');
    $('full').querySelector('b').textContent = value ? '\uE2CC' : '\uE2CB';
    $('drawer').hidden = true;
    if (!value) {
      wake?.release().catch(() => {});
      wake = null;
    }
    requestAnimationFrame(resize);
  }
  function leaveFull() {
    fullLayout(false);
    if (document.fullscreenElement) document.exitFullscreen().catch(() => {});
    else if (document.webkitFullscreenElement) document.webkitExitFullscreen?.();
  }
  $('full').onclick = async () => {
    if (immersive) {
      leaveFull();
      return;
    }
    fullLayout(true);
    try {
      if (stage.requestFullscreen) await stage.requestFullscreen({ navigationUI: 'hide' });
      else if (stage.webkitRequestFullscreen) stage.webkitRequestFullscreen();
    } catch {
      /* Keep the edge-to-edge page view when native fullscreen is unavailable. */
    }
    try {
      if (immersive) wake = await navigator.wakeLock?.request('screen');
    } catch {}
  };
  for (const evt of ['fullscreenchange', 'webkitfullscreenchange'])
    document.addEventListener(evt, () => {
      if (!document.fullscreenElement && !document.webkitFullscreenElement && immersive)
        fullLayout(false);
    });
  $('collapse').onclick = () => {
    closePanel();
    $('toolbar').hidden = true;
    $('reveal').hidden = false;
    sync();
  };
  $('reveal').onclick = () => {
    $('drawer').hidden = true;
    $('toolbar').hidden = false;
    $('reveal').hidden = true;
    sync();
  };

  function suspend() {
    release();
    if (s && !isEditor()) {
      epoch++;
      pane = 'none';
      mode = 'Off';
      resetZoom();
      update();
    }
  }
  addEventListener('blur', suspend);
  document.addEventListener('visibilitychange', () => {
    if (document.hidden) suspend();
  });
  addEventListener('resize', () => {
    release();
    resize();
  });
  for (const event of ['gesturestart', 'gesturechange', 'gestureend', 'touchmove']) {
    stage.addEventListener(
      event,
      (e) => {
        if ((e.target === surface || host.contains(e.target)) && e.cancelable) e.preventDefault();
      },
      { passive: false },
    );
  }
  function start(next) {
    serial++;
    epoch++;
    s = next;
    previousMask = s.mask;
    previousPause = false;
    $('toolbar').hidden = false;
    $('reveal').hidden = true;
    $('toolStrip').scrollLeft = 0;
    mode = 'Off';
    pane = resumePane = 'none';
    editing = null;
    keyStatus = 0;
    hidePad = hide = snapshot = false;
    overlayInfo = {};
    forcedMobile = null;
    queued = [];
    closePanel();
    resetZoom();
    update();
    if (s.allow) load();
    repeat = setInterval(() => {
      if (point() && contacts.size && mode === 'Direct') direct();
      if (point() && buttons) mouse();
    }, 180);
  }
  function stop() {
    if (immersive) leaveFull();
    clearInterval(repeat);
    closePanel();
    resetZoom();
    serial++;
    epoch++;
    pane = 'none';
    mode = 'Off';
    queued = [];
    overlayInfo = {};
    sync();
    s = null;
    editing = null;
  }
  return { start, stop, release, update, resize, overlay, feedback };
})();
