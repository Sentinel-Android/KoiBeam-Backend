package dev.aditusan.koibeam;

import java.util.Map;
import org.springframework.web.bind.annotation.*;

@RestController
final class Health {
    @GetMapping("/health")
    Map<String, Object> health() {
        return Map.of("ok", true, "service", "koibeam", "protocol", 1);
    }
}
