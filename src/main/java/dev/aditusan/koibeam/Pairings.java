package dev.aditusan.koibeam;

import java.util.*;
import java.util.concurrent.TimeUnit;
import org.springframework.stereotype.Component;

/** A PC may invite a phone. A phone or PC may instead invite a browser. An invitation is consumed by the first matching
 * join. The temporary pairing is retired after negotiation or either disconnect. */
@Component
final class Pairings {
    private static final String ALPHABET = "23456789ABCDEFGHJKLMNPQRSTUVWXYZ";
    private final Map<String, Room> rooms = new HashMap<>();
    private final Settings settings;
    Pairings(Settings settings) { this.settings = settings; }

    static final class Room {
        final String index, direction;
        final Peer owner;
        volatile Peer guest;
        volatile long until;
        boolean offered, answered;
        volatile boolean established;
        Room(String index, String direction, Peer owner, long until) {
            this.index = index;
            this.direction = direction;
            this.owner = owner;
            this.until = until;
        }
        Peer other(Peer source) { return source == owner ? guest : owner; }
        boolean sends(Peer peer) { return (peer == owner) == (owner.browser || direction.equals("pc")); }
    }

    private static String index(String code) { return HexFormat.of().formatHex(Secrets.hash(code)); }

    synchronized String create(Peer owner, String direction, long now) {
        if (owner.closed || owner.room != null || rooms.size() >= settings.maxRooms) return null;
        while (true) {
            StringBuilder buf = new StringBuilder(12);
            for (byte b : Secrets.randomBytes(12)) buf.append(ALPHABET.charAt(b & 31));
            String code = buf.toString(), key = index(code);
            if (rooms.containsKey(key)) continue;
            Room room = new Room(key, direction, owner, now + TimeUnit.SECONDS.toNanos(settings.inviteSeconds));
            rooms.put(key, room);
            owner.room = room;
            return code;
        }
    }

    synchronized String join(Peer guest, String code, String direction, long now) {
        Room r = rooms.get(index(code));
        if (r == null || r.guest != null || r.owner.closed || guest.closed || guest.room != null || now >= r.until)
            return "unavailable";
        if (r.owner.browser != guest.browser) return "target";
        if (!guest.browser && !r.direction.equals(direction)) return "direction";
        guest.room = r;
        r.until = now + TimeUnit.SECONDS.toNanos(50);
        r.guest = guest;
        return null;
    }

    synchronized Peer detach(Peer p) {
        p.closed = true;
        Room r = p.room;
        // A successful peer may close its WebSocket the instant it gets the
        // final response. The handler must still finish the second write.
        return r != null && rooms.remove(r.index, r) && !r.established ? r.other(p) : null;
    }

    synchronized List<Peer> expire(long now) {
        List<Peer> stale = new ArrayList<>();
        rooms.values().removeIf(r -> {
            if (now < r.until) return false;
            stale.add(r.owner);
            if (r.guest != null) stale.add(r.guest);
            return true;
        });
        return stale;
    }
}
