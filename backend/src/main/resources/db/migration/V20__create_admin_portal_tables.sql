CREATE TABLE IF NOT EXISTS ludo_admin_announcements (
    id text PRIMARY KEY,
    category text NOT NULL,
    title varchar(50) NOT NULL,
    message varchar(200) NOT NULL,
    display_type text NOT NULL,
    expires_at timestamptz NOT NULL,
    active boolean NOT NULL DEFAULT true,
    received_count integer NOT NULL DEFAULT 0,
    created_at timestamptz NOT NULL,
    sent_at timestamptz NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_ludo_admin_announcements_active_expiry
    ON ludo_admin_announcements (active, expires_at DESC);

CREATE TABLE IF NOT EXISTS ludo_admin_feedback (
    id text PRIMARY KEY,
    player_id text NOT NULL,
    player_name text NOT NULL,
    platform text NOT NULL,
    app_version text NOT NULL,
    category text NOT NULL,
    message text NOT NULL,
    status text NOT NULL DEFAULT 'unread',
    admin_note text NOT NULL DEFAULT '',
    reply text NOT NULL DEFAULT '',
    created_at timestamptz NOT NULL,
    updated_at timestamptz NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_ludo_admin_feedback_inbox
    ON ludo_admin_feedback (status, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_ludo_admin_feedback_player
    ON ludo_admin_feedback (player_id, updated_at DESC);
