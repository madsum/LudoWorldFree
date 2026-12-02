CREATE TABLE IF NOT EXISTS ludo_admin_feedback_messages (
    id varchar(64) PRIMARY KEY,
    feedback_id varchar(64) NOT NULL REFERENCES ludo_admin_feedback(id) ON DELETE CASCADE,
    sender varchar(16) NOT NULL CHECK (sender IN ('PLAYER', 'ADMIN')),
    message varchar(2000) NOT NULL,
    created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS idx_ludo_admin_feedback_messages_thread
    ON ludo_admin_feedback_messages (feedback_id, created_at, id);

INSERT INTO ludo_admin_feedback_messages (id, feedback_id, sender, message, created_at)
SELECT md5('player:' || feedback.id), feedback.id, 'PLAYER', feedback.message, feedback.created_at
FROM ludo_admin_feedback feedback
WHERE COALESCE(feedback.message, '') <> ''
  AND NOT EXISTS (
      SELECT 1 FROM ludo_admin_feedback_messages history
      WHERE history.feedback_id = feedback.id AND history.sender = 'PLAYER'
  );

INSERT INTO ludo_admin_feedback_messages (id, feedback_id, sender, message, created_at)
SELECT md5('admin:' || feedback.id), feedback.id, 'ADMIN', feedback.reply, feedback.updated_at
FROM ludo_admin_feedback feedback
WHERE COALESCE(feedback.reply, '') <> ''
  AND NOT EXISTS (
      SELECT 1 FROM ludo_admin_feedback_messages history
      WHERE history.feedback_id = feedback.id AND history.sender = 'ADMIN'
  );
