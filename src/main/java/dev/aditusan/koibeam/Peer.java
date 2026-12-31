package dev.aditusan.koibeam;

import org.springframework.web.socket.WebSocketSession;
import org.springframework.web.socket.handler.ConcurrentWebSocketSessionDecorator;

final class Peer {
    final WebSocketSession socket;
    final long opened = System.nanoTime();
    volatile Pairings.Room room;
    volatile boolean closed, connected, relay, browser;
    volatile boolean alive = true;
    private long window = opened;
    private int messages;

    Peer(WebSocketSession raw) {
        raw.setTextMessageSizeLimit(70000);
        raw.setBinaryMessageSizeLimit(1024);
        socket = new ConcurrentWebSocketSessionDecorator(raw, 5000, 256 * 1024);
    }

    boolean allowMessage() {
        long now = System.nanoTime();
        if (now - window >= 10_000_000_000L) {
            messages = 0;
            window = now;
        }
        return ++messages <= 180;
    }
}
