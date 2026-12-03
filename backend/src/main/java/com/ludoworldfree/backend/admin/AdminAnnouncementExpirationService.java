package com.ludoworldfree.backend.admin;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;

/** Marks TTL-expired announcements inactive while retaining their audit rows. */
@Component
public class AdminAnnouncementExpirationService {
    private final JdbcTemplate jdbc;

    public AdminAnnouncementExpirationService(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    @Scheduled(fixedDelayString = "${admin.announcements.expiration-check-ms:60000}")
    public int expireAnnouncements() {
        return jdbc.update("UPDATE ludo_admin_announcements SET active=FALSE "
                + "WHERE active=TRUE AND expires_at<=CURRENT_TIMESTAMP");
    }
}
