package dev.aditusan.koibeam;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.scheduling.annotation.EnableScheduling;

@EnableScheduling
@SpringBootApplication
public class KoiBeamApplication {
    public static void main(String[] args) {
        SpringApplication.run(KoiBeamApplication.class, args);
    }
}
