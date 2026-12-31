package dev.aditusan.koibeam;

import jakarta.annotation.PreDestroy;
import java.io.IOException;
import java.util.*;
import java.util.concurrent.ConcurrentHashMap;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;
import org.springframework.web.socket.*;
import org.springframework.web.socket.handler.TextWebSocketHandler;
import tools.jackson.databind.json.JsonMapper;

@Component
final class SignalingHandler extends TextWebSocketHandler {
    private final Map<String, Peer> connections = new ConcurrentHashMap<>();
    private final Pairings pairings;
    private final Settings settings;
    private final JsonMapper json;

    SignalingHandler(Pairings pairings, Settings settings, JsonMapper json) {
        this.pairings = pairings;
        this.settings = settings;
        this.json = json;
    }

    @Override public void afterConnectionEstablished(WebSocketSession socket) throws IOException {
        if (connections.size() >= Math.min(100000L, settings.maxRooms * 2L + 64)) {
            socket.close(CloseStatus.SERVICE_OVERLOAD);
            return;
        }
        connections.put(socket.getId(), new Peer(socket));
    }

    @Override protected void handleTextMessage(WebSocketSession socket, TextMessage message) {
        Peer peer = connections.get(socket.getId());
        if (peer == null) return;
        if (!peer.allowMessage()) { reject(peer, "rate"); return; }
        try {
            var msg = json.readValue(message.getPayload(), Map.class);
            if (msg == null || !(msg.get("type") instanceof String type)) reject(peer, "protocol");
            else if (peer.room == null) authenticate(peer, type, msg);
            else forward(peer, type, msg);
        } catch (RuntimeException invalid) {
            reject(peer, "protocol");
        }
    }

    private void authenticate(Peer p, String type, Map<?,?> msg) {
        p.browser = Boolean.TRUE.equals(msg.get("browser"));
        boolean webViewer = p.browser && type.equals("join");
        String dir = webViewer ? "auto" : msg.get("direction") instanceof String d ? d : "";
        if ((!webViewer && !Set.of("pc", "phone").contains(dir))
                || !Integer.valueOf(1).equals(msg.get("version"))) {
            reject(p, "version"); return;
        }
        p.relay = Boolean.TRUE.equals(msg.get("relayOnly"));
        if (p.socket.getHandshakeHeaders().getOrigin() != null && !webViewer) { reject(p,"target"); return; }
        if (type.equals("host")) {
            if (!(msg.get("key") instanceof String key) || !settings.authorized(key)) {
                reject(p, "key"); return;
            }
            if (p.relay && !Settings.hasTurn(settings.iceFor())) { reject(p, "turn"); return; }
            String code = pairings.create(p, dir, System.nanoTime());
            if (code == null) reject(p, "capacity");
            else send(p, Map.of("type","invite", "code",code, "ttl",settings.inviteSeconds));
        } else if (type.equals("join") && msg.get("code") instanceof String code && code.length() == 12) {
            if (p.relay && !Settings.hasTurn(settings.iceFor())) { reject(p, "turn"); return; }
            String issue = pairings.join(p, code, dir, System.nanoTime());
            if (issue != null) { reject(p, issue); return; }
            Pairings.Room room = p.room;
            synchronized (room) {
                boolean relay = room.owner.relay || p.relay;
                Peer sender = room.sends(p) ? p : room.owner;
                for (Peer target : List.of(room.other(sender), sender)) {
                    send(target, Map.of("type","ready","direction",room.direction,"relayOnly",relay,"iceServers",settings.iceFor()));
                }
            }
        } else reject(p, "protocol");
    }

    private void forward(Peer p, String type, Map<?,?> msg) {
        var room = p.room;
        synchronized (room) {
            Peer other = room.other(p);
            if (other == null || other.closed || System.nanoTime() >= room.until) { reject(p,"expired"); return; }
            switch (type) {
                case "offer", "answer" -> {
                    boolean offer = type.equals("offer");
                    if (room.sends(p) != offer || room.offered == offer || room.answered
                            || !(msg.get("sdp") instanceof String sdp) || !sdp.startsWith("v=0") || sdp.length() > 64000) {
                        reject(p, "protocol"); return;
                    }
                    if (offer) room.offered = true; else room.answered = true;
                    send(other, Map.of("type",type,"sdp",sdp));
                }
                case "candidate" -> {
                    if (!(msg.get("candidate") instanceof Map<?,?> candidate)
                            || !(candidate.get("candidate") instanceof String line) || !line.startsWith("candidate:")
                            || json.writeValueAsString(candidate).length() > 4096) {
                        reject(p, "protocol"); return;
                    }
                    send(other, Map.of("type",type,"candidate",candidate));
                }
                case "connected" -> {
                    if (!room.answered || p.connected) { reject(p, "protocol"); return; }
                    p.connected = true;
                    if (other.connected) {
                        room.established = true;
                        send(other, Map.of("type","established"));
                        send(p, Map.of("type","established"));
                        end(p, CloseStatus.NORMAL);
                        end(other, CloseStatus.NORMAL);
                    }
                }
                case "bye" -> end(p, CloseStatus.NORMAL);
                default -> reject(p, "protocol");
            }
        }
    }

    private void send(Peer p, Map<String,?> payload) {
        write(p, new TextMessage(json.writeValueAsString(payload)));
    }

    private void write(Peer p, WebSocketMessage<?> message) {
        if (!p.closed) try { p.socket.sendMessage(message); }
        catch (IOException | RuntimeException ex) { end(p, CloseStatus.SERVER_ERROR); }
    }

    private void reject(Peer p, String reason) {
        send(p, Map.of("type","error","error",reason));
        end(p, CloseStatus.POLICY_VIOLATION);
    }

    private void end(Peer p, CloseStatus status) {
        if (!connections.remove(p.socket.getId(), p)) return;
        Peer other = pairings.detach(p);
        try { if (p.socket.isOpen()) p.socket.close(status); }
        catch (IOException | IllegalStateException ignored) { }
        if (other != null) end(other, CloseStatus.NORMAL);
    }

    @Override protected void handlePongMessage(WebSocketSession s, PongMessage ignored) {
        var p = connections.get(s.getId());
        if (p != null) p.alive = true;
    }

    @Scheduled(fixedRate=20000, initialDelay=20000)
    void pulse() {
        for (var p : connections.values()) {
            if (!p.alive) end(p, CloseStatus.GOING_AWAY);
            else { p.alive = false; write(p, new PingMessage()); }
        }
    }

    @Scheduled(fixedDelay=500)
    void expire() {
        long now = System.nanoTime();
        for (var p : pairings.expire(now)) reject(p,"expired");
        for (var p : connections.values()) {
            if (p.room == null && now - p.opened >= 10_000_000_000L) reject(p, "timeout");
        }
    }

    @Override public void handleTransportError(WebSocketSession s, Throwable ignored) {
        var p = connections.get(s.getId());
        if (p != null) end(p, CloseStatus.SERVER_ERROR);
    }

    @Override public void afterConnectionClosed(WebSocketSession s, CloseStatus status) {
        var p = connections.get(s.getId());
        if (p != null) end(p, status);
    }

    @PreDestroy void shutdown() {
        for (Peer p : connections.values()) end(p, CloseStatus.GOING_AWAY);
    }
}
