ALTER TABLE matchmaking_tickets
    ALTER COLUMN country_flag TYPE VARCHAR(255);

ALTER TABLE online_match_rooms
    ALTER COLUMN player_a_flag TYPE VARCHAR(255),
    ALTER COLUMN player_b_flag TYPE VARCHAR(255),
    ALTER COLUMN player_c_flag TYPE VARCHAR(255),
    ALTER COLUMN player_d_flag TYPE VARCHAR(255);
