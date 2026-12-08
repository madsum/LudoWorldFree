package com.ludoworldfree.backend.model;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

@Entity
@Table(name = "online_match_timer_vote_sessions")
public class OnlineMatchTimerVoteSession {
    @Id
    @Column(name = "room_id", length = 64)
    private String roomId;

    @Column(name = "request_id", nullable = false)
    private java.util.UUID requestId;

    @Column(name = "requester_id", nullable = false)
    private java.util.UUID requesterId;

    @Column(name = "eligible_voter_ids", nullable = false, columnDefinition = "TEXT")
    private String eligibleVoterIds;

    @Column(name = "expires_at", nullable = false)
    private long expiresAt;

    @Column(nullable = false, length = 16)
    private String status;

    @Column(name = "approve_count", nullable = false)
    private int approveCount;

    @Column(name = "deny_count", nullable = false)
    private int denyCount;

    protected OnlineMatchTimerVoteSession() {}
}
