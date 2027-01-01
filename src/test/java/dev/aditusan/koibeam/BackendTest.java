package dev.aditusan.koibeam;

import java.net.URI;
import java.net.http.*;
import java.time.Duration;
import java.util.*;
import java.util.concurrent.*;
import org.junit.jupiter.api.*;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.web.server.context.WebServerApplicationContext;
import org.springframework.context.ConfigurableApplicationContext;
import tools.jackson.databind.json.JsonMapper;
import static org.junit.jupiter.api.Assertions.*;

class BackendTest {
    private static final JsonMapper JSON = new JsonMapper();
    private static final String TOKEN = Secrets.token(32);
    private static final String ORIGIN = "https://example.invalid";
    private static final HttpClient HTTP = HttpClient.newBuilder().version(HttpClient.Version.HTTP_1_1)
            .connectTimeout(Duration.ofSeconds(5)).build();
    private static ConfigurableApplicationContext context;
    private static URI base;

    @BeforeAll
    static void start() {
        context = SpringApplication.run(KoiBeamApplication.class, "--server.port=0",
                "--server.address=127.0.0.1", "--PUBLIC_ORIGIN=" + ORIGIN, "--HOST_API_TOKEN=" + TOKEN,
                "--ICE_SERVERS_JSON=[{\"urls\":\"stun:stun.cloudflare.com:3478\"}]", "--TURN_URLS=", "--TURN_SHARED_SECRET=", "--MAX_ROOMS=100");
        int port = ((WebServerApplicationContext) context).getWebServer().getPort();
        base = URI.create("http://127.0.0.1:" + port);
    }

    @AfterAll
    static void stop() {
        HTTP.close();
        if (context != null) context.close();
    }

    private static HttpRequest.Builder request(String path) {
        return HttpRequest.newBuilder(base.resolve(path)).timeout(Duration.ofSeconds(5));
    }

    private static HttpResponse<String> send(HttpRequest.Builder req) throws Exception {
        return HTTP.send(req.build(), HttpResponse.BodyHandlers.ofString());
    }

    @Test
    void receiverIncludesLocalControlsAndRuntime() throws Exception {
        var page = send(request("/"));
        for (var id : List.of("overlays", "game", "keys", "device", "layouts", "bindings", "appControls")) {
            assertTrue(page.body().contains("id=\"" + id + "\""));
        }
        var policy = page.headers().firstValue("Content-Security-Policy").orElseThrow();
        assertTrue(policy.contains("script-src 'self' 'wasm-unsafe-eval'"));
        assertFalse(policy.contains("'unsafe-eval'"));
        for (var path : List.of("main.dart.js", "flutter_bootstrap.js", "canvaskit/canvaskit.wasm",
                "canvaskit/canvaskit.js", "assets/AssetManifest.bin.json", "assets/fonts/MaterialIcons-Regular.otf")) {
            var res = HTTP.send(request("/receiver/" + path).build(), HttpResponse.BodyHandlers.discarding());
            assertEquals(200, res.statusCode(), path);
            if (path.endsWith(".wasm")) {
                assertTrue(res.headers().firstValue("Content-Type").orElseThrow().startsWith("application/wasm"));
            }
        }
    }

    @Test
    void receiverAndHealthOnly() throws Exception {
        var root = send(request("/"));
        assertEquals(200, root.statusCode());
        assertTrue(root.body().contains("Join a cast"));
        assertTrue(root.headers().firstValue("Content-Security-Policy").orElseThrow().contains("wss://example.invalid"));
        assertTrue(root.headers().firstValue("Permissions-Policy").orElseThrow().contains("display-capture=()"));
        assertTrue(send(request("/health")).body().contains("koibeam"));
        assertEquals(404, send(request("/api/rooms")).statusCode());
        assertEquals(404, send(request("/files")).statusCode());
        assertEquals(403, send(request("/").header("Origin", "https://other.invalid")).statusCode());
    }

    private static Map<String,?> host(String direction, boolean browser) {
        return Map.of("type","host","version",1,"direction",direction,"browser",browser,"key",TOKEN);
    }

    private static String invite(Socket socket, String direction, boolean browser) throws Exception {
        socket.send(host(direction, browser));
        var message = socket.next();
        assertEquals("invite",message.get("type"));
        String code = (String) message.get("code");
        assertTrue(code.matches("[2-9A-HJ-NP-Z]{12}"));
        assertFalse(message.toString().contains(TOKEN));
        return code;
    }

    private static Map<String,?> join(String code, String direction, boolean browser) {
        return Map.of("type","join","version",1,"direction",direction,"browser",browser,"code",code);
    }

    @Test
    void threeParallelHostsAndBothCastDirections() throws Exception {
        List<Socket> peers = new ArrayList<>();
        try {
            var codes = new HashSet<String>();
            for (String dir : List.of("pc", "phone", "pc")) {
                var h = new Socket(null);
                var g = new Socket(null);
                peers.add(h); peers.add(g);
                String code = invite(h, dir, false);
                assertTrue(codes.add(code));
                g.send(join(code,dir,false));
                for (var p : List.of(h,g)) {
                    var ready = p.next();
                    assertEquals("ready",ready.get("type"));
                    assertEquals(dir,ready.get("direction"));
                    assertEquals(List.of(Map.of("urls",List.of("stun:stun.cloudflare.com:3478"))),
                            ready.get("iceServers"));
                    assertFalse(ready.containsKey("key"));
                }
            }
            for (int i=0; i<6; i+=2) {
                var sender = peers.get(i==2 ? i+1 : i);
                var receiver = peers.get(i==2 ? i : i+1);
                var offer = Map.of("type","offer","sdp","v=0\r\ns=room" + i);
                sender.send(offer);
                assertEquals(offer,receiver.next());
                var answer = Map.of("type","answer","sdp","v=0\r\ns=receiver" + i);
                receiver.send(answer);
                assertEquals(answer,sender.next());
                var ice = Map.of("type","candidate","candidate",Map.of("candidate","candidate:"+i));
                sender.send(ice);
                assertEquals(ice,receiver.next());
                receiver.send(Map.of("type","connected"));
                sender.send(Map.of("type","connected"));
                assertEquals("established",sender.next().get("type"));
                assertEquals("established",receiver.next().get("type"));
            }
        } finally {
            for (var p : peers) p.close();
        }
    }

    @Test
    void mismatchedAndReusedCodes() throws Exception {
        try (var h=new Socket(null); var wrong=new Socket(null); var wrongTarget=new Socket(ORIGIN);
             var good=new Socket(null); var second=new Socket(null)) {
            String code=invite(h,"phone",false);
            wrong.send(join(code,"pc",false));
            assertEquals("direction",wrong.next().get("error"));
            wrongTarget.send(join(code,"pc",true));
            assertEquals("target",wrongTarget.next().get("error"));
            good.send(join(code,"phone",false));
            assertEquals("ready",good.next().get("type"));
            assertEquals("ready",h.next().get("type"));
            second.send(join(code,"phone",false));
            assertEquals("unavailable",second.next().get("error"));
        }
    }

    @Test
    void browserCanOnlyReceiveFromTheChosenHost() throws Exception {
        try (var denied=new Socket(ORIGIN); var h=new Socket(null); var g=new Socket(ORIGIN)) {
            denied.send(host("phone",true));
            assertEquals("target",denied.next().get("error"));
            String code=invite(h,"phone",true);
            g.send(Map.of("type","join","version",1,"browser",true,"code",code));
            var viewer = g.next();
            var sender = h.next();
            assertEquals("phone", viewer.get("direction"));
            assertEquals("ready", sender.get("type"));
            var expected = List.of(Map.of("urls",List.of("stun:stun.cloudflare.com:3478")));
            assertEquals(expected, viewer.get("iceServers"));
            assertEquals(expected, sender.get("iceServers"));
            h.send(Map.of("type","offer","sdp","v=0"));
            assertEquals("offer",g.next().get("type"));
            g.send(Map.of("type","offer","sdp","v=0"));
            assertEquals("protocol",g.next().get("error"));
        }
    }

    @Test
    void wrongKeyOrMissingRelay() throws Exception {
        try (var h=new Socket(null); var r=new Socket(null)) {
            var m = new HashMap<String,Object>(host("pc",true));
            m.put("key","incorrect");
            h.send(m);
            assertEquals("key",h.next().get("error"));
            m.put("key",TOKEN);
            m.put("relayOnly",true);
            r.send(m);
            assertEquals("turn",r.next().get("error"));
        }
    }

    @Test
    void clockExpiryAndDisconnectInvalidateAnInvite() throws Exception {
        var registry = context.getBean(Pairings.class);
        try (var owner = new Socket(null); var late=new Socket(null)) {
            String code = invite(owner,"pc",false);
            var expired = registry.expire(System.nanoTime() + TimeUnit.MINUTES.toNanos(6));
            assertEquals(1, expired.size());
            late.send(join(code,"pc",false));
            assertEquals("unavailable", late.next().get("error"));
        }
        try (var owner = new Socket(null); var guest=new Socket(null)) {
            String code=invite(owner,"phone",true);
            owner.socket.sendClose(1000,"").join();
            owner.closed.get(5,TimeUnit.SECONDS);
            guest.send(join(code,"phone",true));
            assertEquals("unavailable",guest.next().get("error"));
        }
    }

    private static class Socket implements WebSocket.Listener, AutoCloseable {
        final WebSocket socket;
        final CompletableFuture<Integer> closed = new CompletableFuture<>();
        final BlockingQueue<String> messages = new LinkedBlockingQueue<>();
        final StringBuilder text = new StringBuilder();

        Socket(String origin) {
            var builder=HTTP.newWebSocketBuilder();
            if(origin!=null) builder.header("Origin",origin);
            socket = builder
                    .buildAsync(URI.create("ws://" + base.getAuthority() + "/signal"), this).join();
        }

        void send(Map<String, ?> message) {
            socket.sendText(JSON.writeValueAsString(message), true).join();
        }

        Map<?, ?> next() throws Exception {
            String raw = messages.poll(5, TimeUnit.SECONDS);
            assertNotNull(raw, "Missing signaling message");
            return JSON.readValue(raw, Map.class);
        }

        public CompletionStage<?> onText(WebSocket ws, CharSequence part, boolean last) {
            text.append(part);
            if (last) {
                messages.add(text.toString());
                text.setLength(0);
            }
            ws.request(1);
            return null;
        }

        public CompletionStage<?> onClose(WebSocket ws, int code, String reason) {
            closed.complete(code);
            return null;
        }

        public void close() { socket.abort(); }
    }
}
