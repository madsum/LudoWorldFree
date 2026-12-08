CREATE TABLE online_match_timer_vote_sessions (
    room_id VARCHAR(64) PRIMARY KEY,
    request_id UUID NOT NULL,
    requester_id UUID NOT NULL,
    eligible_voter_ids TEXT NOT NULL,
    expires_at BIGINT NOT NULL,
    status VARCHAR(16) NOT NULL,
    approve_count INTEGER NOT NULL DEFAULT 0,
    deny_count INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE online_match_timer_votes (
    room_id VARCHAR(64) NOT NULL,
    request_id UUID NOT NULL,
    voter_id UUID NOT NULL,
    accepted BOOLEAN NOT NULL,
    PRIMARY KEY (room_id, request_id, voter_id)
);
