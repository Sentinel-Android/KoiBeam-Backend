# KoiBeam signaling and browser receiver 0.3.1

Run this Spring Boot 4.2.1 application as a separate service. It serves the KoiBeam browser client at `/`, a small health response at `/health` and the WebSocket handshake at `/signal`. It has no file listing, storage or upload API. Keep it separate from RakkoDock, including the deployment URL and host key.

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

The prebuilt JAR can be started directly with `java -jar KoiBeam-Backend-0.3.1.jar` after setting the environment variables. On Windows use `mvnw.cmd clean verify` to build. The example address is for same-machine tests. HTTP is accepted by the apps only for loopback testing. A phone's loopback address points to the phone itself.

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

The six backend integration tests exercise the live HTTP and WebSocket endpoints, including concurrent rooms, one-use and expired invites, direction checks, browser restrictions, credentials, the ICE settings delivered to both peers and relay requirements. Four more tests cover ICE defaults, both URL formats, relay credentials and invalid configurations. For complete transport tests, see the app source archive under `rtc` and `tools/test_browser.py`.
