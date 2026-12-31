package dev.aditusan.koibeam;

import org.springframework.context.annotation.Configuration;
import org.springframework.web.socket.config.annotation.*;

@Configuration(proxyBeanMethods = false)
@EnableWebSocket
class SocketConfig implements WebSocketConfigurer {
    private final SignalingHandler handler;

    SocketConfig(SignalingHandler handler) { this.handler = handler; }

    @Override
    public void registerWebSocketHandlers(WebSocketHandlerRegistry registry) {
        // RequestPolicy verifies Origin before upgrade, native clients omit this header.
        registry.addHandler(handler, "/signal").setAllowedOrigins("*");
    }
}
