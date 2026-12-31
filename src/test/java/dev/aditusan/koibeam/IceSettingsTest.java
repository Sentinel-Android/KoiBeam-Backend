package dev.aditusan.koibeam;

import java.util.*;
import org.junit.jupiter.api.Test;
import org.springframework.core.env.MapPropertySource;
import org.springframework.core.env.StandardEnvironment;
import tools.jackson.databind.json.JsonMapper;
import static org.junit.jupiter.api.Assertions.*;

class IceSettingsTest {
    private static final String STUN = "stun:stun.cloudflare.com:3478";

    private static Settings settings(Map<String, Object> values) {
        var env = new StandardEnvironment();
        // Ignore developer machine environment and JVM properties.
        env.getPropertySources().remove(StandardEnvironment.SYSTEM_ENVIRONMENT_PROPERTY_SOURCE_NAME);
        env.getPropertySources().remove(StandardEnvironment.SYSTEM_PROPERTIES_PROPERTY_SOURCE_NAME);
        var props = new HashMap<>(values);
        props.put("HOST_API_TOKEN", Secrets.token(32));
        env.getPropertySources().addFirst(new MapPropertySource("test", props));
        return new Settings(env, new JsonMapper());
    }

    @Test
    void defaultsAndBothUrlShapesProduceTheSameNativePayload() {
        var expected = List.of(Map.of("urls",List.of(STUN)));
        assertEquals(expected, settings(Map.of()).iceFor());
        for (Object urls : List.of(STUN, List.of(STUN))) {
            String json = new JsonMapper().writeValueAsString(List.of(Map.of("urls", urls)));
            assertEquals(expected, settings(Map.of("ICE_SERVERS_JSON", json)).iceFor());
        }
        assertEquals(List.of(), settings(Map.of("ICE_SERVERS_JSON", "[]")).iceFor());
    }

    @Test
    void normalizationPreservesOrderAndExistingRelayFields() {
        var stun = List.of(STUN,"stun:second.example.org:3478");
        var turn = "turns:relay.example.org:5349?transport=tcp";
        var relay = Map.of("urls",turn,"username","test","credential","test-value");
        var actual = Settings.validateIce(List.of(Map.of("urls",stun),relay));
        assertEquals(List.of(Map.of("urls",stun),Map.of("urls",List.of(turn),
                "username","test","credential","test-value")), actual);
        assertTrue(Settings.hasTurn(actual));
        assertEquals(turn, relay.get("urls"));
    }

    @Test
    void generatedRelayEntriesRemainTemporaryAndSeparate() {
        String secret = Secrets.token(32);
        var settings = settings(Map.of("TURN_SHARED_SECRET",secret,
                "TURN_URLS","turn:relay.example.org:3478,turns:relay.example.org:5349"));
        var first = settings.iceFor();
        var second = settings.iceFor();
        assertEquals(2,first.size());
        assertEquals(Map.of("urls",List.of(STUN)),first.getFirst());
        var relay = (Map<?,?>) first.getLast();
        assertEquals(List.of("turn:relay.example.org:3478","turns:relay.example.org:5349"),relay.get("urls"));
        assertNotEquals(relay.get("username"),((Map<?,?>)second.getLast()).get("username"));
        assertNotEquals(relay.get("credential"),((Map<?,?>)second.getLast()).get("credential"));
        assertFalse(first.toString().contains(secret));
    }

    @Test
    void invalidEntriesStillFailAtStartup() {
        for (Object urls : List.of(1234, List.of(), List.of(STUN,1),"https://example.org")) {
            String json = new JsonMapper().writeValueAsString(List.of(Map.of("urls",urls)));
            assertThrows(IllegalArgumentException.class, () -> settings(Map.of("ICE_SERVERS_JSON",json)));
        }
        assertThrows(IllegalArgumentException.class, () -> Settings.validateIce(List.of(Map.of())));
    }
}
