package com.ludoworldfree.backend.admin;

import org.springframework.boot.ApplicationArguments;
import org.springframework.boot.ApplicationRunner;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Component;

/** Makes the portal tables available in the local H2 profile as well as Postgres. */
@Component
public class AdminSchemaInitializer implements ApplicationRunner {
    private final JdbcTemplate jdbc;

    public AdminSchemaInitializer(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    @Override
    public void run(ApplicationArguments args) {
        jdbc.execute("CREATE TABLE IF NOT EXISTS ludo_admin_announcements ("
                + "id VARCHAR(64) PRIMARY KEY, category VARCHAR(40) NOT NULL, title VARCHAR(50) NOT NULL, "
                + "message VARCHAR(200) NOT NULL, display_type VARCHAR(16) NOT NULL, "
                + "expires_at TIMESTAMP WITH TIME ZONE NOT NULL, active BOOLEAN NOT NULL DEFAULT TRUE, "
                + "received_count INTEGER NOT NULL DEFAULT 0, created_at TIMESTAMP WITH TIME ZONE NOT NULL, "
                + "sent_at TIMESTAMP WITH TIME ZONE NOT NULL)");
        jdbc.execute("CREATE TABLE IF NOT EXISTS ludo_admin_announcement_reads ("
                + "announcement_id VARCHAR(64) NOT NULL, player_id VARCHAR(128) NOT NULL, "
                + "read_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP, "
                + "PRIMARY KEY (announcement_id, player_id), "
                + "CONSTRAINT fk_ludo_admin_announcement_reads_announcement "
                + "FOREIGN KEY (announcement_id) REFERENCES ludo_admin_announcements(id) ON DELETE CASCADE)");
        jdbc.execute("CREATE TABLE IF NOT EXISTS ludo_admin_feedback ("
                + "id VARCHAR(64) PRIMARY KEY, player_id VARCHAR(128) NOT NULL, player_name VARCHAR(80) NOT NULL, "
                + "platform VARCHAR(16) NOT NULL, app_version VARCHAR(40) NOT NULL, category VARCHAR(32) NOT NULL, "
                + "message VARCHAR(2000) NOT NULL, status VARCHAR(16) NOT NULL DEFAULT 'unread', "
                + "admin_note VARCHAR(2000) NOT NULL DEFAULT '', reply VARCHAR(500) NOT NULL DEFAULT '', "
                + "reply_read_at TIMESTAMP WITH TIME ZONE, "
                + "created_at TIMESTAMP WITH TIME ZONE NOT NULL, updated_at TIMESTAMP WITH TIME ZONE NOT NULL)");
        jdbc.execute("ALTER TABLE ludo_admin_feedback ADD COLUMN IF NOT EXISTS "
                + "reply_read_at TIMESTAMP WITH TIME ZONE");
        jdbc.execute("CREATE TABLE IF NOT EXISTS ludo_admin_feedback_messages ("
                + "id VARCHAR(64) PRIMARY KEY, feedback_id VARCHAR(64) NOT NULL, "
                + "sender VARCHAR(16) NOT NULL, message VARCHAR(2000) NOT NULL, "
                + "created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP, "
                + "CONSTRAINT fk_ludo_admin_feedback_messages_ticket FOREIGN KEY (feedback_id) "
                + "REFERENCES ludo_admin_feedback(id) ON DELETE CASCADE)");
        jdbc.execute("CREATE TABLE IF NOT EXISTS ludo_admin_online_presence ("
                + "session_id VARCHAR(160) PRIMARY KEY, player_id VARCHAR(128) NOT NULL, "
                + "expires_at TIMESTAMP WITH TIME ZONE NOT NULL, "
                + "connected_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP, "
                + "last_seen_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP)");
        jdbc.execute("ALTER TABLE ludo_admin_online_presence ADD COLUMN IF NOT EXISTS "
                + "connected_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP");
        jdbc.execute("ALTER TABLE ludo_admin_online_presence ADD COLUMN IF NOT EXISTS "
                + "last_seen_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP");
        jdbc.execute("CREATE INDEX IF NOT EXISTS idx_ludo_admin_announcements_active_expiry "
                + "ON ludo_admin_announcements (active, expires_at)");
        jdbc.execute("CREATE INDEX IF NOT EXISTS idx_ludo_admin_announcement_reads_player "
                + "ON ludo_admin_announcement_reads (player_id, read_at)");
        jdbc.execute("CREATE INDEX IF NOT EXISTS idx_ludo_admin_feedback_inbox "
                + "ON ludo_admin_feedback (status, created_at)");
        jdbc.execute("CREATE INDEX IF NOT EXISTS idx_ludo_admin_feedback_player "
                + "ON ludo_admin_feedback (player_id, updated_at)");
        jdbc.execute("CREATE INDEX IF NOT EXISTS idx_ludo_admin_feedback_reply_unread "
                + "ON ludo_admin_feedback (player_id, reply_read_at)");
        jdbc.execute("CREATE INDEX IF NOT EXISTS idx_ludo_admin_feedback_messages_thread "
                + "ON ludo_admin_feedback_messages (feedback_id, created_at)");
        jdbc.execute("CREATE INDEX IF NOT EXISTS idx_ludo_admin_online_presence_expiry "
                + "ON ludo_admin_online_presence (expires_at, player_id)");
    }
}
