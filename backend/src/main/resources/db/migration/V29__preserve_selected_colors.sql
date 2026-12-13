ALTER TABLE online_match_rooms
    ADD COLUMN IF NOT EXISTS player_a_selected_color VARCHAR(8),
    ADD COLUMN IF NOT EXISTS player_b_selected_color VARCHAR(8),
    ADD COLUMN IF NOT EXISTS player_c_selected_color VARCHAR(8),
    ADD COLUMN IF NOT EXISTS player_d_selected_color VARCHAR(8);

UPDATE online_match_rooms
SET player_a_selected_color = COALESCE(player_a_selected_color, player_a_color, 'red'),
    player_b_selected_color = COALESCE(player_b_selected_color, player_b_color, 'yellow'),
    player_c_selected_color = COALESCE(player_c_selected_color, player_c_color),
    player_d_selected_color = COALESCE(player_d_selected_color, player_d_color);

ALTER TABLE online_match_rooms
    ALTER COLUMN player_a_selected_color SET NOT NULL,
    ALTER COLUMN player_a_selected_color SET DEFAULT 'red',
    ALTER COLUMN player_b_selected_color SET NOT NULL,
    ALTER COLUMN player_b_selected_color SET DEFAULT 'yellow';
