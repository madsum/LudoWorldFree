ALTER TABLE online_match_rooms
    ADD COLUMN IF NOT EXISTS left_player_ids TEXT NOT NULL DEFAULT '';
