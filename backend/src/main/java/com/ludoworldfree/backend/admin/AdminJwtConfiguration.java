package com.ludoworldfree.backend.admin;

import java.nio.charset.StandardCharsets;
import javax.crypto.SecretKey;
import javax.crypto.spec.SecretKeySpec;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.security.oauth2.jose.jws.MacAlgorithm;
import org.springframework.security.oauth2.jwt.BadJwtException;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtEncoder;
import org.springframework.security.oauth2.jwt.NimbusJwtDecoder;
import org.springframework.security.oauth2.jwt.NimbusJwtEncoder;
import org.springframework.security.oauth2.jwt.JwtTimestampValidator;
import org.springframework.security.oauth2.core.DelegatingOAuth2TokenValidator;
import org.springframework.security.oauth2.jwt.JwtIssuerValidator;
import com.nimbusds.jose.jwk.source.ImmutableSecret;

@Configuration
public class AdminJwtConfiguration {
    private static final Logger log = LoggerFactory.getLogger(AdminJwtConfiguration.class);

    @Bean("adminJwtDecoder")
    JwtDecoder adminJwtDecoder(@Value("${admin.jwt.secret:}") String secret) {
        if (secret == null || secret.getBytes(StandardCharsets.UTF_8).length < 32) {
            log.error("Admin JWT authentication is unavailable: ADMIN_JWT_SECRET must contain at least 32 bytes.");
            return token -> { throw new BadJwtException("Admin JWT authentication is not configured."); };
        }
        SecretKey key = new SecretKeySpec(secret.getBytes(StandardCharsets.UTF_8), "HmacSHA256");
        NimbusJwtDecoder decoder = NimbusJwtDecoder.withSecretKey(key)
                .macAlgorithm(MacAlgorithm.HS256)
                .build();
        decoder.setJwtValidator(new DelegatingOAuth2TokenValidator<>
                (new JwtTimestampValidator(), new JwtIssuerValidator("ludo-admin")));
        return decoder;
    }

    @Bean("adminJwtEncoder")
    JwtEncoder adminJwtEncoder(@Value("${admin.jwt.secret:}") String secret) {
        if (secret == null || secret.getBytes(StandardCharsets.UTF_8).length < 32) {
            return parameters -> { throw new IllegalStateException("Admin JWT signing is not configured."); };
        }
        SecretKey key = new SecretKeySpec(secret.getBytes(StandardCharsets.UTF_8), "HmacSHA256");
        return new NimbusJwtEncoder(new ImmutableSecret<>(key));
    }
}
