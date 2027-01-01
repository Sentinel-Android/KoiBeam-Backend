'use strict';
const $ = (id) => document.getElementById(id);
const paths = {
  tune: 'M3 6h4m4 0h10M3 12h10m4 0h4M3 18h4m4 0h10M7 4h4v4H7ZM13 10h4v4h-4ZM7 16h4v4H7Z',
  layers: 'm12 3 10 5-10 5L2 8ZM2 12l10 5 10-5M2 16l10 5 10-5',
  play: 'M6 3v18l14-9Z',
  eye: 'M2 12Q12-4 22 12Q12 28 2 12Zm7 0a3 3 0 1 0 6 0a3 3 0 1 0-6 0',

  theme: 'M12 2a10 10 0 1 0 10 10A7 7 0 0 1 12 2Z',
  cast: 'M2 7V4h20v16H17 M2 12a8 8 0 0 1 8 8 M2 16a4 4 0 0 1 4 4 M2 20h.1',
  shield: 'M12 2 3 6v5q1 8 9 11 8-3 9-11V6L12 2 M8 12l3 3 5-6',
  link: 'M9 15l6-6 M7 11 5 13a4 4 0 0 0 6 6l2-2 M17 13l2-2a4 4 0 0 0-6-6l-2 2',
  check: 'm4 12 5 5L20 6',
  close: 'M5 5l14 14 M19 5 5 19',
  menu: 'M4 6h16M4 12h16M4 18h16',
  keyboard:
    'M2 5h20v14H2Z M6 9h.1M10 9h.1M14 9h.1M18 9h.1M6 12h.1M10 12h.1M14 12h.1M18 12h.1 M8 15h8',
  pad: 'M8 6h8q4 0 5 5l1 6q0 4-4 1l-3-3H9l-3 3q-4 3-4-1l1-6q1-5 5-5Z M5 11h5M7.5 8.5v5M15 11h.1M18 9h.1',
  phone: 'M7 2h10q2 0 2 2v16q0 2-2 2H7q-2 0-2-2V4q0-2 2-2ZM11 19h2',
  mouse: 'M12 2a7 7 0 0 0-7 7v6a7 7 0 0 0 14 0V9a7 7 0 0 0-7-7ZM12 6v4',
  full: 'M3 9V3h6M15 3h6v6M21 15v6h-6M9 21H3v-6',
  touch: 'M8 11a5 5 0 1 1 7-1M10 15V7q1-3 3 0v5l6 2v4l-2 4h-7l-6-7q0-3 3-1l3 2Z',
  bars: 'M4 19v-3M9 19v-7M14 19V8M19 19V4',
};
for (const x of document.querySelectorAll('i[data-icon]')) {
  const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg'),
    p = document.createElementNS(svg.namespaceURI, 'path');
  svg.setAttribute('viewBox', '0 0 24 24');
  svg.setAttribute('aria-hidden', 'true');
  p.setAttribute('d', paths[x.dataset.icon]);
  for (const [k, v] of Object.entries({
    stroke: 'currentColor',
    'stroke-width': '1.9',
    'stroke-linecap': 'round',
    'stroke-linejoin': 'round',
    fill: 'none',
  }))
    p.setAttribute(k, v);
  svg.append(p);
  x.append(svg);
}
const dark = matchMedia('(prefers-color-scheme: dark)');
let theme = 'System';
try {
  const saved = localStorage.getItem('koi-theme');
  if (['Light', 'Dark'].includes(saved)) theme = saved;
} catch {}
function paint() {
  const night = theme === 'Dark' || (theme === 'System' && dark.matches);
  document.documentElement.classList.toggle('dark', night);
  window.kbUI?.refresh();
  $('theme').querySelector('span').textContent = theme;
  document.querySelector('[name=theme-color]').content = night ? '#1c1215' : '#fff4f1';
}
$('theme').onclick = () => {
  theme = { System: 'Light', Light: 'Dark', Dark: 'System' }[theme];
  try {
    localStorage.setItem('koi-theme', theme);
  } catch {}
  paint();
};
dark.addEventListener?.('change', paint);
paint();
const coarse = matchMedia('(pointer: coarse)');
const mobile = () =>
  Boolean(
    navigator.userAgentData?.mobile ||
    /iPhone|iPad|Android|Mobile/i.test(navigator.userAgent) ||
    (coarse.matches && navigator.maxTouchPoints > 0) ||
    (navigator.maxTouchPoints > 1 && navigator.platform === 'MacIntel'),
  );
function platform() {
  $('platform').textContent = mobile() ? 'Touch browser' : 'Desktop browser';
  document.body.classList.toggle('mobile', mobile());
}
platform();
coarse.addEventListener?.('change', platform);
const enc = new TextEncoder(),
  dec = new TextDecoder(),
  magic = 0x4b424d31;
function words(...v) {
  const out = new DataView(new ArrayBuffer(v.length * 4));
  v.forEach((n, i) => out.setUint32(i * 4, n));
  return out.buffer;
}
function status(text = '') {
  $('signal').textContent = text;
  $('signal').hidden = !text;
}
function note(text = '') {
  $('notice').textContent = text;
  $('notice').hidden = !text;
}
function step(title, text) {
  $('step').textContent = title;
  $('instruction').textContent = text;
}
function grouped(code) {
  return code.match(/.{1,4}/g)?.join(' ') || '';
}
const invite = new URLSearchParams(location.hash.slice(1));
if (location.hash) {
  history.replaceState({}, '', location.pathname);
  if (invite.has('watch')) $('code').value = grouped(invite.get('watch').slice(0, 12));
  else if (invite.has('app'))
    note('This invite is for the Android app. Choose Browser on the sender to join here.');
}
$('code').oninput = (e) => {
  const field = e.target;
  if (field.selectionStart === field.value.length)
    field.value = grouped(
      field.value
        .toUpperCase()
        .replace(/[^A-Z0-9]/g, '')
        .slice(0, 12),
    );
};
let session = null;
const movie = $('movie');
const messages = {
  unavailable: 'That invite has expired or was already used. Create another on the sender.',
  target: 'This code is for the app. Choose Browser in KoiBeam and create a new invite.',
  expired: 'This invite expired. Ask the sender to create another.',
  turn: 'The sender requires a TURN relay. Check the server settings.',
  capacity: 'The server is busy. Try again shortly.',
  rate: 'Too many attempts. Wait a minute and try again.',
};
function finish(text = '') {
  const s = session;
  if (s) {
    controls.release();
    controls.stop();
    session = null;
    clearInterval(s.pulse);
    clearInterval(s.stats);
    clearTimeout(s.timer);
    clearTimeout(s.loss);
    s.ws?.close();
    s.dc?.close();
    s.pc?.close();
    for (const t of s.stream.getTracks()) t.stop();
    movie.srcObject = null;
    movie.muted = true;
  }
  $('viewer').hidden = true;
  $('welcome').hidden = false;
  $('progress').hidden = true;
  $('join').hidden = false;
  $('numbers').hidden = true;
  $('numbers').textContent = '';
  $('privilege').textContent = '';
  $('accept').hidden = true;
  $('code').value = '';
  note(text);
}
for (const id of ['cancel', 'end']) $(id).onclick = () => finish();
addEventListener('pagehide', () => finish());
function timeout(s, ms, text) {
  clearTimeout(s.timer);
  s.timer = setTimeout(() => {
    if (s === session) finish(text);
  }, ms);
}
function wire(type, data = new Uint8Array(), release = false) {
  const s = session;
  if (!s?.live || s.dc?.readyState !== 'open') return;
  if (type !== 4 && !release && (!s.allow || s.paused || s.lost)) return;
  if (s.dc.bufferedAmount > 262144) {
    if (!release) finish('The input connection stalled. Reconnect to continue.');
    return;
  }
  const m = new Uint8Array(16 + data.length),
    v = new DataView(m.buffer);
  v.setUint32(0, data.length);
  v.setUint32(12, type);
  m.set(data, 16);
  try {
    s.dc.send(m);
  } catch {
    if (!release) finish('The control channel closed.');
  }
}
async function compare(s) {
  const fingerprint = (description) => {
    const h = description.sdp
      .match(/^a=fingerprint:sha-256 ([0-9a-f:]+)/im)?.[1]
      .replaceAll(':', '');
    if (!h || h.length !== 64) throw Error();
    return Uint8Array.from(h.match(/../g), (x) => parseInt(x, 16));
  };
  const local = fingerprint(s.pc.localDescription),
    host = fingerprint(s.pc.remoteDescription);
  const pre = enc.encode('KoiBeam/1/' + s.direction);
  const transcript = new Uint8Array([
    ...pre,
    ...(s.phone ? local : host),
    ...(s.phone ? host : local),
  ]);
  const hash = new Uint8Array(await crypto.subtle.digest('SHA-256', transcript));
  if (s !== session) return;
  const code = Array.from(hash.slice(0, 6), (v) => v.toString(16).padStart(2, '0'))
    .join('')
    .toUpperCase();
  $('numbers').textContent = grouped(code);
  $('numbers').hidden = false;
  $('privilege').textContent =
    (s.allow ? 'Controls available after approval.' : 'View only.') +
    (s.overlays ? ' This browser can use the phone’s selected key mappings.' : '');
  $('accept').hidden = false;
  step(
    'Compare the code',
    'Check all three groups on the ' + (s.phone ? 'phone' : 'PC') + ' before receiving its screen.',
  );
  timeout(s, 90000, 'Approval timed out. Create another invite on the sender.');
}
// Start playback in the viewer's Accept gesture. Tracks remain disabled
// until the remote peer has confirmed the same session.
function playCast(s) {
  if (s !== session || !s.localOK || s.paused) return;
  const attempt = ++s.playAttempt;
  movie.muted = !s.audio || !!s.paused;
  if (movie.srcObject !== s.stream) movie.srcObject = s.stream;
  movie.play().then(() => {
    if (session === s && s.playAttempt === attempt) s.retryAudio = false;
  }).catch((error) => {
    if (session !== s || s.paused || attempt !== s.playAttempt || error.name !== 'NotAllowedError') return;
    // A browser may still require another gesture. Keep video running and
    // retry sound on the next ordinary interaction, without a speaker switch.
    s.retryAudio = true;
    movie.muted = true;
    movie.play().catch(() => {});
  });
}
function retryPlayback(event) {
  if (event.isTrusted && session?.live && session.retryAudio && !session.paused)
    playCast(session);
}
for (const name of ['pointerdown', 'touchend', 'keydown'])
  document.addEventListener(name, retryPlayback, true);

function connected(s) {
  if (session !== s || !s.localOK || !s.peerOK || s.live) return;
  clearTimeout(s.timer);
  s.live = true;
  s.last = performance.now();
  $('welcome').hidden = true;
  $('viewer').hidden = false;
  $('source').textContent = s.phone ? 'Android screen' : 'Windows screen';
  $('route').textContent = 'WebRTC';
  $('metrics').textContent = 'Waiting for video';
  status(movie.readyState >= 2 && !movie.paused ? '' : 'Waiting for video');
  controls.start(s);
  for (const track of s.stream.getTracks()) track.enabled = true;
  playCast(s);
  s.pulse = setInterval(() => {
    if (s !== session) return;
    if (performance.now() - s.last > 12000) {
      finish('The sender stopped responding.');
      return;
    }
    wire(4);
  }, 1000);
  wire(4);
  s.stats = setInterval(() => statistics(s), 1200);
  statistics(s);
}
$('accept').onclick = () => {
  const s = session;
  if (!s || s.localOK || !s.hello || s.dc.readyState !== 'open') return;
  s.localOK = true;
  if (!s.peerOK) {
    for (const track of s.stream.getTracks()) track.enabled = false;
    playCast(s);
  }
  s.dc.send(words(1));
  $('accept').hidden = true;
  $('numbers').hidden = true;
  step('Waiting for approval', 'Confirm screen sharing on the sender.');
  $('privilege').textContent = '';
  connected(s);
};
movie.onplaying = () => {
  if (session?.live && !session.paused && !session.lost) status();
};
movie.onresize = () => {
  if (session?.live) {
    controls.release();
    controls.resize();
  }
};
function receive(s, bytes) {
  if (s !== session) return;
  const m = new DataView(bytes);
  if (!s.hello) {
    if (
      m.byteLength !== (s.phone ? 8 : 12) ||
      m.getUint32(0) !== magic ||
      (!s.phone && m.getUint32(4) !== 6)
    )
      throw Error();
    s.hello = true;
    s.options = m.getUint32(s.phone ? 4 : 8);
    s.allow = !!(s.options & 2);
    s.mask = s.allow ? (s.phone ? 1 : 3) : 0;
    s.audio = !!(s.options & 1);
    s.overlays = s.phone && s.allow && !!(s.options & 256);
    if (!s.phone) s.dc.send(words(magic, 16 | 128));
    compare(s).catch(() => {
      if (s === session) finish('The connection could not be verified.');
    });
    return;
  }
  if (!s.peerOK) {
    if (m.byteLength !== 4 || m.getUint32(0) !== 1) throw Error();
    s.peerOK = true;
    connected(s);
    return;
  }
  if (m.byteLength < 16 || m.byteLength > 24592 || m.getUint32(0) !== m.byteLength - 16)
    throw Error();
  const kind = m.getUint32(12),
    data = new Uint8Array(bytes, 16);
  s.last = performance.now();
  if (kind === 4) return;
  if (kind === 32) {
    s.audio = false;
    movie.muted = true;
  }
  if (kind === 38 && data.length === 1) {
    controls.release();
    s.paused = data[0] === 1;
    if (!s.lost) status();
    if (s.paused) {
      movie.muted = true;
      movie.pause();
    } else playCast(s);
    controls.update();
  }
  if (kind === 36 && data.length === 1) {
    controls.release();
    s.mask = data[0] & (s.phone ? 1 : 3);
    controls.update();
  }
  if (kind === 35 && data[0] === 6) {
    controls.release();
    s.allow = false;
    s.mask = 0;
    controls.update();
  }
  if (kind === 39 && s.overlays && s.live) controls.overlay(data);
  if (kind === 37 && s.phone) controls.feedback(data[0] || 0);
  if (kind === 37 && data[0] && !s.paused && (s.mask & 1))
    $('help').textContent =
      [
        '',
        'Select a text field on the phone.',
        'Action unavailable.',
        'Allow brightness changes on Android.',
        'Turn off adaptive brightness to adjust it.',
        'Unlock the phone.',
        'Enter passwords on the phone.',
        'Choose KoiBeam keyboard on Android.',
      ][data[0]] || '';
}
async function statistics(s) {
  try {
    const report = await s.pc.getStats();
    if (s !== session) return;
    let pair, video;
    for (const e of report.values()) {
      if (e.type === 'transport' && e.selectedCandidatePairId)
        pair = report.get(e.selectedCandidatePairId);
      if (e.type === 'candidate-pair' && e.state === 'succeeded' && e.nominated && !pair) pair = e;
      if (e.type === 'inbound-rtp' && (e.kind || e.mediaType) === 'video') video = e;
    }
    if (pair) {
      const a = report.get(pair.localCandidateId),
        b = report.get(pair.remoteCandidateId);
      if (a && b)
        $('route').textContent = [a, b].some((c) => c.candidateType === 'relay')
          ? 'TURN relay'
          : 'Direct';
      s.rtt =
        pair.currentRoundTripTime == null
          ? ''
          : Math.round(pair.currentRoundTripTime * 1000) + ' ms RTT';
    }
    if (video) {
      const rate = s.previous
        ? ((video.bytesReceived - s.previous.bytesReceived) * 8) /
          Math.max(1, video.timestamp - s.previous.timestamp) /
          1000
        : 0;
      const fps =
        video.framesPerSecond ??
        (s.previous
          ? Math.round(
              ((video.framesDecoded - s.previous.framesDecoded) * 1000) /
                Math.max(1, video.timestamp - s.previous.timestamp),
            )
          : 0);
      s.previous = video;
      $('metrics').textContent = [
        movie.videoWidth ? movie.videoWidth + ' × ' + movie.videoHeight : 'Starting video',
        Math.round(fps || 0) + ' fps',
        rate.toFixed(1) + ' Mb/s',
        s.rtt,
      ]
        .filter(Boolean)
        .join(' · ');
      s.detail =
        'Packets lost ' +
        (video.packetsLost || 0) +
        ' · Decoded ' +
        (video.framesDecoded || 0) +
        ' · Dropped ' +
        (video.framesDropped || 0);
    }
  } catch {}
}
function makePeer(s, ready) {
  s.direction = ready.direction;
  s.phone = s.direction === 'phone';
  s.pc = new RTCPeerConnection({
    iceServers: ready.iceServers,
    iceTransportPolicy: ready.relayOnly ? 'relay' : 'all',
  });
  const pc = s.pc;
  pc.onconnectionstatechange = () => {
    if (session !== s) return;
    if (pc.connectionState === 'failed' || pc.connectionState === 'closed')
      return finish('Connection ended. Create a new invite to reconnect.');
    if (pc.connectionState === 'disconnected') {
      if (s.live) {
        controls.release();
        s.lost = true;
        controls.update();
        status('Reconnecting…');
      }
      clearTimeout(s.loss);
      s.loss = setTimeout(() => {
        if (s === session) finish('Connection lost.');
      }, 8000);
    } else if (pc.connectionState === 'connected') {
      clearTimeout(s.loss);
      if (s.lost) {
        s.lost = false;
        controls.update();
        status();
      }
    }
  };
  pc.ontrack = (e) => {
    e.track.enabled = !!s.live;
    s.stream.addTrack(e.track);
    if (s.live) playCast(s);
    if ('playoutDelayHint' in e.receiver)
      try {
        e.receiver.playoutDelayHint = 0;
      } catch {}
  };
  pc.onicecandidate = (e) => {
    if (e.candidate?.candidate && s.ws.readyState === 1 && !s.established)
      s.send({ type: 'candidate', candidate: e.candidate.toJSON() });
  };
  s.dc = pc.createDataChannel('koibeam.control.v1', { negotiated: true, id: 0, ordered: true });
  s.dc.binaryType = 'arraybuffer';
  s.dc.onopen = () => {
    if (s === session) s.send({ type: 'connected' });
  };
  s.dc.onmessage = (e) => {
    try {
      receive(s, e.data);
    } catch {
      if (s === session) finish('Unexpected cast data.');
    }
  };
  s.dc.onclose = () => {
    if (s === session) finish('The sender disconnected.');
  };
  s.dc.onerror = () => {
    if (s === session) finish('The control channel closed.');
  };
}
async function signal(s, m) {
  if (s !== session) return;
  switch (m.type) {
    case 'error':
      return finish(messages[m.error] || 'Cannot join this invite.');
    case 'ready':
      s.matched = true;
      makePeer(s, m);
      step('Finding a route', 'Setting up a private WebRTC connection.');
      timeout(s, 48000, 'No WebRTC route. Check both networks or configure TURN on the server.');
      break;
    case 'offer': {
      await s.pc.setRemoteDescription({ type: 'offer', sdp: m.sdp });
      for (const c of s.early) await s.pc.addIceCandidate(c);
      const response = await s.pc.createAnswer();
      if (/m=video 0 /.test(response.sdp))
        return finish('This browser cannot receive H.264 video.');
      await s.pc.setLocalDescription(response);
      s.send({ type: 'answer', sdp: response.sdp });
      break;
    }
    case 'candidate':
      if (s.pc.remoteDescription) await s.pc.addIceCandidate(m.candidate);
      else s.early.push(m.candidate);
      break;
    case 'established':
      s.established = true;
      s.ws.close();
      if (s.phone) {
        // Touch browsers also need the current phone layout for local testing.
        s.dc.send(words(magic, 7, 16 | 128 | 32 | 8 | 256 | 1024));
      }
      break;
  }
}
$('join').onsubmit = (e) => {
  e.preventDefault();
  const code = $('code').value.replace(/[\s-]/g, '').toUpperCase();
  if (!/^[A-HJ-NP-Z2-9]{12}$/.test(code))
    return note('Enter all 12 characters of your invite code.');
  if (!window.RTCPeerConnection || !window.isSecureContext || !crypto.subtle)
    return note('Open this site over HTTPS in a browser with WebRTC support.');
  if (session) return;
  const s = (session = {
    early: [],
    stream: new MediaStream(),
    paused: false,
    live: false,
    playAttempt: 0,
    retryAudio: false,
  });
  $('join').hidden = true;
  $('progress').hidden = false;
  note();
  step('Connecting…', 'Checking your one-time invite.');
  timeout(s, 15000, 'Could not reach the KoiBeam server.');
  let ws;
  try {
    ws = s.ws = new WebSocket(
      (location.protocol === 'https:' ? 'wss://' : 'ws://') + location.host + '/signal',
    );
  } catch {
    return finish('WebSockets are unavailable. Check this browser and the server URL.');
  }
  s.send = (m) => {
    if (ws.readyState === 1) ws.send(JSON.stringify(m));
  };
  ws.onopen = () => s.send({ type: 'join', version: 1, browser: true, code });
  let queue = Promise.resolve();
  ws.onmessage = (e) => {
    queue = queue
      .then(() => signal(s, JSON.parse(e.data)))
      .catch(() => {
        if (s === session) finish('WebRTC could not connect. Check H.264 support and the network.');
      });
  };
  ws.onclose = () => {
    queue.then(() => {
      if (session !== s || s.established) return;
      if (!s.matched) {
        finish('Could not verify the invite. Check that both devices use the same server URL.');
      } else if (!s.pc?.remoteDescription) {
        finish(
          'Invite accepted, but the sender disconnected before offering video. Check the server ICE settings and create a new invite.',
        );
      } else {
        finish(
          'The connection closed during WebRTC setup. Check both networks and create a new invite.',
        );
      }
    });
  };
};
