ALTER TABLE ludo_admin_online_presence
    ADD COLUMN IF NOT EXISTS connected_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP;

ALTER TABLE ludo_admin_online_presence
    ADD COLUMN IF NOT EXISTS last_seen_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP;
