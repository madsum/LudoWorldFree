CREATE TABLE IF NOT EXISTS ludo_admin_announcement_reads (
    announcement_id text NOT NULL
        REFERENCES ludo_admin_announcements(id) ON DELETE CASCADE,
    player_id varchar(128) NOT NULL,
    read_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (announcement_id, player_id)
);

CREATE INDEX IF NOT EXISTS idx_ludo_admin_announcement_reads_player
    ON ludo_admin_announcement_reads (player_id, read_at);
