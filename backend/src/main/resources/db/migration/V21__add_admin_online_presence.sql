CREATE TABLE IF NOT EXISTS ludo_admin_online_presence (
    session_id varchar(160) PRIMARY KEY,
    player_id varchar(128) NOT NULL,
    expires_at timestamptz NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_ludo_admin_online_presence_expiry
    ON ludo_admin_online_presence (expires_at, player_id);
