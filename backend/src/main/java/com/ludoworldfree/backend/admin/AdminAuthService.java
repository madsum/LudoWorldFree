package com.ludoworldfree.backend.admin;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.time.Instant;
import java.time.temporal.ChronoUnit;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;
import org.springframework.security.oauth2.jose.jws.MacAlgorithm;
import org.springframework.security.oauth2.jwt.JwtClaimsSet;
import org.springframework.security.oauth2.jwt.JwtEncoder;
import org.springframework.security.oauth2.jwt.JwtEncoderParameters;
import org.springframework.security.oauth2.jwt.JwsHeader;
import org.springframework.stereotype.Service;
import org.springframework.web.server.ResponseStatusException;

@Service
public class AdminAuthService {
    private final String username;
    private final String password;
    private final String passwordHash;
    private final JwtEncoder jwtEncoder;
    private final BCryptPasswordEncoder bcrypt = new BCryptPasswordEncoder();

    public AdminAuthService(
            @Value("${admin.username:admin}") String username,
            @Value("${admin.password:}") String password,
            @Value("${admin.password-hash:}") String passwordHash,
            @Qualifier("adminJwtEncoder") JwtEncoder jwtEncoder) {
        this.username = username;
        this.password = password;
        this.passwordHash = passwordHash;
        this.jwtEncoder = jwtEncoder;
    }

    public String login(String requestedUsername, String requestedPassword) {
        if (requestedUsername == null || requestedPassword == null
                || password.isBlank() && passwordHash.isBlank()) {
            throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE,
                    "Admin credentials are not configured.");
        }
        boolean usernameMatches = MessageDigest.isEqual(
                username.getBytes(StandardCharsets.UTF_8),
                requestedUsername.getBytes(StandardCharsets.UTF_8));
        boolean passwordMatches;
        if (!passwordHash.isBlank()) {
            String encodedHash = passwordHash.startsWith("{bcrypt}")
                    ? passwordHash.substring("{bcrypt}".length()) : passwordHash;
            passwordMatches = bcrypt.matches(requestedPassword, encodedHash);
        } else {
            passwordMatches = MessageDigest.isEqual(
                    password.getBytes(StandardCharsets.UTF_8),
                    requestedPassword.getBytes(StandardCharsets.UTF_8));
        }
        if (!usernameMatches || !passwordMatches) {
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED,
                    "Invalid username or password.");
        }

        Instant now = Instant.now();
        JwtClaimsSet claims = JwtClaimsSet.builder()
                .issuer("ludo-admin")
                .subject(username)
                .claim("scope", "admin")
                .issuedAt(now)
                .expiresAt(now.plus(12, ChronoUnit.HOURS))
                .build();
        return jwtEncoder.encode(JwtEncoderParameters.from(
                JwsHeader.with(MacAlgorithm.HS256).type("JWT").build(), claims)).getTokenValue();
    }
}
