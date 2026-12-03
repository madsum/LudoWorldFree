ALTER TABLE ludo_admin_announcements
    ADD COLUMN IF NOT EXISTS announcement_seq bigserial;

UPDATE ludo_admin_announcements
SET display_type = 'mailbox'
WHERE display_type IN ('popup', 'marquee');

CREATE UNIQUE INDEX IF NOT EXISTS idx_ludo_admin_announcements_sequence
    ON ludo_admin_announcements (announcement_seq);

CREATE TABLE IF NOT EXISTS ludo_admin_player_announcement_state (
    announcement_id text NOT NULL
        REFERENCES ludo_admin_announcements(id) ON DELETE CASCADE,
    player_id varchar(128) NOT NULL,
    read_at timestamptz,
    deleted_at timestamptz,
    PRIMARY KEY (announcement_id, player_id)
);

CREATE INDEX IF NOT EXISTS idx_ludo_admin_player_announcement_state
    ON ludo_admin_player_announcement_state (player_id, deleted_at, read_at);

INSERT INTO ludo_admin_player_announcement_state (announcement_id, player_id, read_at)
SELECT announcement_id, player_id, read_at
FROM ludo_admin_announcement_reads
ON CONFLICT (announcement_id, player_id) DO NOTHING;
