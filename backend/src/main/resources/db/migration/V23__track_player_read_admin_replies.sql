ALTER TABLE ludo_admin_feedback
    ADD COLUMN IF NOT EXISTS reply_read_at timestamptz;

CREATE INDEX IF NOT EXISTS idx_ludo_admin_feedback_reply_unread
    ON ludo_admin_feedback (player_id, reply_read_at);
