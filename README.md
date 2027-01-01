# KoiBeam signaling and browser receiver 0.3.8

Run this Spring Boot 4.2.1 application as a separate service. It serves the KoiBeam browser client at `/`, a small health response at `/health` and the WebSocket handshake at `/signal`. It has no file listing, storage or upload API. Keep it separate from RakkoDock, including the deployment URL and host key.

## Upgrade to 0.3.8

1. Deploy the complete backend tree to your existing KoiBeam Java 21 service. Keep the same Heroku config vars, host key and domain. The browser UI lives in this service. The JAR already contains the compiled client, including the Flutter runtime assets.
2. Keep KoiBeam 0.3.5 on Android and 0.3.6 on Windows. This update changes only the backend and browser client. Reload the browser page and create a fresh invite.
3. USB Gamepad requires an Android sender and a Windows receiver using USB debugging. Overlays work independently of USB through the phone’s Touch grant.

### Browser controls

The browser receives casts. The sender chooses quality, audio, input permissions and when to share. Shared audio plays automatically after approval. If the browser blocks audible playback, the next user gesture retries it. The speaker icon on a phone cast opens Device controls. The toolbar stays open until you hide it with the chevron. The three dots restore it. A tap outside a settings panel dismisses it locally.

| Sender | Available controls |
| --- | --- |
| Windows | Keyboard, function keys, device and media controls, direct touch, trackpad, zoom, gamepad, layouts, profiles, local testing and pointer lock on compatible desktop browsers |
| Android | Direct touch, typing, device and media controls. Test overlays works locally on both touch and desktop browsers. Desktop controls also support editing key assignments and activating the saved overlays. |

The signaling session identifies the sender. The receiver uses the sender’s native keyboard panel with device controls inside it. Only a Windows cast offers F1–F12 and Gamepad. The browser never requests the Android mapped gamepad grant. Touch stays selected when a panel opens. The video remains interactive outside the keyboard or controller when Touch is on. Local tests, mapping editors and menus block remote touches.

For **Test overlays**, share a layout from the casting phone with Touch approved. The receiver shows that layout even when artwork is hidden during play. Taps and mapped keys only light up the preview. **Finish test** returns to the earlier selection. On a touch browser, use **Device controls → Open keyboard** for typing.

Pausing controls preserves touch, controller and overlay selections. The affected buttons turn grey, input is released and visible layouts dim. The status area shows which input is paused. Fullscreen moves that message to the bottom of the picture. Keyboard panels and editors close when their permission is suspended. Pausing the cast freezes the frame, mutes audio and places the same centered pause message over the dimmed video in both views. Resuming restores the previous control selection without restoring held keys.

The controller uses the same Eden, Strato and Citra layouts as KoiBeam. Android overlays require Touch and use the phone’s own targets. Key assignments are stored per phone in the browser. Clear site data after using a shared computer. USB controller emulation requires the native USB debugging connection.

The receiver needs a modern browser with H.264, Opus and WebRTC data channels. Interactive Flutter panels use local CanvasKit, WebAssembly and WebGL. A reverse proxy must serve the complete /receiver/ subtree, allow same-origin scripts and WebAssembly compilation, and preserve the application/wasm content type. No external font or rendering CDN is needed. Some browsers limit native fullscreen, reserved keys or pointer lock.

When both are paused, only the casting message appears over the picture. The regular status area still lists the paused input. Resuming the cast first keeps the input pause visible. Resuming input first leaves the cast paused.

### Connected gamepads

Connect the gamepad to the device watching the stream using USB, a wireless adapter or Bluetooth. Enable Gamepad on the sender. For browser receivers, activate the HTTPS tab and press a gamepad button.

| Sender | Receiver | Where to choose a gamepad |
| --- | --- | --- |
| Windows | Android app over LAN, Wi-Fi Direct, USB debugging or WebRTC | Layout & mappings |
| Windows | Desktop or mobile WebRTC browser | Layout & mappings |
| Android | Windows app over USB debugging with USB Gamepad enabled | Gamepad mappings |
| Android | WebRTC browser or other native connection | Gamepad unavailable. Phone overlays use Touch independently. |

1. Open **Controller**. Available controllers appear below Eden, Strato and Citra. Connecting one leaves the current selection unchanged. Choose one controller at a time.
2. **Artwork** starts on Eden. Choose Strato or Citra to change the drawings. Your bindings, profiles and stick settings stay with the selected device. Each style keeps its own layout positions. When Strato asks for a portrait layout, create one or rotate to landscape.
3. Use **Layout & mappings** to edit a profile and **Test controls** to try buttons and sticks locally. The Windows sender supports gamepad and keyboard output. An Android sender uses USB gamepad reports.
4. Turn on Gamepad in the viewer. **Hide overlays** hides the drawing while the connected controller keeps working. Pause controls or unplug the gamepad to release its inputs. Centre the sticks and release all buttons after connecting or resuming. Reconnect the selected pad or choose another controller to change devices.

### KumaKeys and non-standard gamepads on desktop and mobile browsers

1. Pair the device running KumaKeys with the device running the browser. Open the controller in Gamepad mode in KumaKeys. Start a Windows cast with Gamepad enabled. Open **Layout & mappings** in the browser and press and release a button. Look under **Controller** for KumaKeys or the paired device name.
2. Standard controllers keep their existing mappings. For unlabelled controllers the browser receiver estimates button and axis order. Release all controls before opening **Test controls**. For an incorrect layout choose **Set up controller**. Select **KumaKeys** for its 16-button layout or **Generic** for sequential buttons. To learn a different layout, choose **Clear all**, tap each row, then press a button or move a stick in the requested direction. Tap **Save** and test again. **Automatic** reapplies the estimated layout. These input assignments stay separate from artwork, game actions and keyboard mappings.
3. If KumaKeys is missing or cannot send usable values, try **Connect KumaKeys via HID** where available. Choose the paired gamepad in the browser permission prompt. Select **KumaKeys · HID** under **Controller**. This optional path reads KumaKeys gamepad report 2 only. The connection closes when the cast ends. The site may require permission again for a new session.
4. A successful Bluetooth pairing alone does not guarantee browser access. The site can use only controllers exposed through the Gamepad API or, for KumaKeys, a compatible WebHID gamepad collection. A keyboard-only connection is insufficient. If neither path is available, use the native receiver where supported. The browser does not install a driver or request keyboard HID access.

Profiles stay on the receiver. A browser uses site storage and distinguishes identical models by connection order. If your browser or operating system changes a device identifier or you switch between USB and Bluetooth, you may need to select it again or set up a separate profile. The signaling service receives no controller inventory.

Run the browser tests described below with KB_TEST_PADS set to 1 for standard devices, raw for a non-standard KumaKeys layout and custom mapping, or hid for a simulated HID-only device on desktop Chromium. These use simulated hardware with a real local WebRTC connection. Unset the variable for the regular suite. From the backend root run `node receiver/tools/test_gamepads.cjs` and `dart receiver/tools/test_raw_pad.dart` for isolated input tests.

### Editing the receiver

The Java build uses the included files under src/main/resources/static/receiver. Flutter is only needed to rebuild those files. The editable Dart sources, original assets and notices are under receiver/. Use Flutter 3.47.1 and Dart 3.13.1. Run these commands from the backend root to rebuild the controls and JAR.

```sh
cd receiver
flutter pub get
./tools/build.sh
cd ..
./mvnw clean verify
```

To refresh the shared widgets after changing the native app, run `python3 tools/sync_native.py /absolute/path/to/koibeam` inside receiver/ before the rebuild. This replaces the copied widgets and artwork. Browser adapters are in lib/main.dart, lib/web_support.dart and lib/kuma/channel.dart. The JavaScript shell in src/main/resources/static retains the video, pairing, permission checks, input release and fullscreen behavior. Commit the compiled receiver directory alongside its source. The Java buildpack serves it with no extra buildpack.

## Fix for 0.3.0 browser invites

If the browser reports “Invite unavailable” just as the host shows “Pairing ended”, the server may already have accepted the code. The 0.3.0 native client expects an array of URLs for each ICE server. The old backend default sent a single string, which caused the host to disconnect before sending its WebRTC offer.

On the 0.3.0 backend, open **Settings → Reveal Config Vars** in the KoiBeam Heroku app. For the default Cloudflare STUN setup, set `ICE_SERVERS_JSON` to this exact value, without surrounding quotes.

```json
[{"urls":["stun:stun.cloudflare.com:3478"]}]
```

If you use additional STUN or TURN servers, keep those entries and wrap each single `urls` value in an array. Keep `HOST_API_TOKEN` and `PUBLIC_ORIGIN` unchanged. After the server restarts, refresh the receiving page and create a fresh invite on the host. Compare the pairing codes before approving.

Backend 0.3.1 accepts either form of `urls` and always sends arrays to both peers. It also distinguishes an interrupted setup from an unavailable invite in the browser. To upgrade, deploy this source to the existing KoiBeam backend app. The installed 0.3.0 Windows and Android apps remain compatible.

## Start a private server

Use Java 21. From the root of this repository, run the following in a POSIX shell.

```sh
export HOST_API_TOKEN="$(openssl rand -hex 32)"
export PUBLIC_ORIGIN=http://127.0.0.1:8080
./mvnw clean verify
java -jar target/koibeam-backend.jar
```

The prebuilt JAR can be started directly with `java -jar KoiBeam-Backend-0.3.8.jar` after setting the environment variables. On Windows use `mvnw.cmd clean verify` to build. The example address is for same-machine tests. HTTP is accepted by the apps only for loopback testing. A phone's loopback address points to the phone itself.

For two devices, use a dedicated HTTPS origin at the domain root, e.g. `https://cast.example.org`. Configure the proxy to pass WebSocket upgrades for `/signal`, preserve the host and set the forwarded scheme. Do not expose the underlying HTTP port publicly. Verify the deployment by opening `/health` and looking for `koibeam`, `ok` and protocol 1. Then open `/` in the receiving browser.

### Heroku

1. Create a **new** app. Place the contents of this backend archive at its repository root. The Maven wrapper, Java 21 setting, Procfile and app.json are included. Do not replace a running RakkoDock deployment.
2. Set **HOST_API_TOKEN** to a unique random value in the app's config vars. Keep it in your password manager. Give it only to trusted invite creators. Set **PUBLIC_ORIGIN** to the exact HTTPS origin the browser uses, including a non-default port if needed, with no trailing slash. Use that same origin in KoiBeam. If you add a custom domain, finish TLS setup and update this variable.
3. Deploy with the Java buildpack. Run **one web process**. Check `/health` and try a view-only invite. The browser client is included in the JAR.
4. If testing on separate networks fails at route selection, add a TURN service and try **Require TURN relay** in KoiBeam.

For Docker the included Dockerfile runs the tests and builds the JAR. Use `docker build -t koibeam-signal .` followed by `docker run --rm -p 127.0.0.1:8080:8080 -e HOST_API_TOKEN -e PUBLIC_ORIGIN koibeam-signal` behind your TLS proxy.

## Settings

| Environment variable | Meaning |
| --- | --- |
| HOST_API_TOKEN | Required shared secret of 24 to 256 characters. A random 32-byte value encoded as hex works. It authorizes the creation of invites. |
| PUBLIC_ORIGIN | Browser origin. Set this for any public deployment. If unset, the service derives it from request headers for development. |
| PORT | Defaults to 8080. |
| MAX_ROOMS | Defaults to 100 simultaneous outstanding invitations and negotiations in one process. |
| INVITE_TTL | Seconds to redeem a new invite. Defaults to 120, clamped to 15 through 300. |
| ICE_SERVERS_JSON | JSON array of RTCIceServer entries. Defaults to one Cloudflare STUN entry. Set to `[]` for a test without external ICE servers. |
| TURN_URLS | Optional comma-separated TURN URLs. For example `turn:relay.example.org:3478?transport=udp,turns:relay.example.org:5349?transport=tcp`. |
| TURN_SHARED_SECRET | Pair this with TURN_URLS. Use the secret configured on your separate coturn instance for temporary credentials. Keep it off client devices. |
| TURN_CREDENTIAL_TTL | Temporary credential lifetime in seconds. Defaults to 7200. Plan for the duration of your casts. |

Configure only trusted ICE services. A direct connection may reveal network addresses to the other device. TURN forwards encrypted traffic when a direct route is unavailable. Selecting **Require TURN relay** on either app requires relay candidates on both endpoints. With no TURN server configured, the request fails visibly. Avoid embedding long-lived TURN credentials in ICE_SERVERS_JSON because that list goes to paired clients.

## Pairing

**App to app.** Choose WebRTC and App on both devices, then select the same direction. Tap Start on Android. Leave the join screen open while the Windows user selects Connect. Scan the PC invite in KoiBeam or enter its code. Windows creates the invite for either direction. The sender creates the WebRTC offer, including when Android shares its screen.

**Browser receiver.** On Android or Windows choose WebRTC and Browser. Enter the server origin and host key, choose access and quality and create a browser invite. Open its QR link on the receiving phone, tablet or computer, or visit the server URL and enter the code. The website never asks for a host key. Pair only after comparing all three groups of the second code on both devices. The sender controls screen capture and remote access.

**Show QR code** shares only the reusable server address. An invite has a separate QR with a single-use 12-character code in the URL fragment. The browser removes the fragment on load. Each code identifies one waiting app. Wrong-direction and wrong-target joins leave the invitation available. A valid join consumes it immediately. If someone else redeems it, cancel and create a fresh one. No account, persistent device directory or unattended connection is involved.

## Operation and tests

The registry uses memory. Many separate hosts can use one instance. One invite accepts one viewer. Each negotiation has up to 50 seconds and is removed after both peers report a connected channel. Restarting the process clears pending rooms. Established casts use WebRTC and no longer need this signaling socket. Replicas do not share invitations. Horizontal scaling requires a shared, atomic invite registry and a way to route messages to sockets on different processes.

The service handles the join code, SDP, ICE candidates and temporary relay credentials. Screen video, playback audio and input travel over WebRTC. Use a trusted server, especially when it supplies the browser code. Keep tokens, WebSocket message bodies and invite links out of logs. The service enforces origin checks, message size and connection limits, an upgrade limit of 40 per minute per source IP and a 10-second limit for a new socket to request a role. Shared proxy addresses can hit the connection limit.

The seven backend integration tests exercise the live HTTP and WebSocket endpoints, including concurrent rooms, one-use and expired invites, direction checks, browser restrictions, credentials, the ICE settings delivered to both peers and relay requirements. Four more tests cover ICE defaults, both URL formats, relay credentials and invalid configurations. For complete transport tests, see the app source archive under `rtc` and `tools/test_browser.py`.

### Checking the browser against the native receivers

Run the updated browser checks in this backend from a KoiBeam app source directory with its Linux RTC library built. Install Playwright for Python, Chromium, FFmpeg and Java 21. Set `KB_CHROME` if Chromium is installed outside Playwright. Set `KB_LIB` for an alternative path to `libkoirtc.so`.

```sh
export KOIBEAM_JAR=/absolute/path/to/KoiBeam-Backend-0.3.8.jar
python3 /absolute/path/to/backend/receiver/tools/test_browser.py
```

This starts a temporary loopback server. It checks both pause orders and both resume orders in normal and fullscreen views, including partial input pauses from Windows and view-only connections.
