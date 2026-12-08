package com.ludoworldfree.backend.model;

import jakarta.persistence.Column;
import jakarta.persistence.EmbeddedId;
import jakarta.persistence.Entity;
import jakarta.persistence.Table;

@Entity
@Table(name = "online_match_timer_votes")
public class OnlineMatchTimerVote {
    @EmbeddedId
    private OnlineMatchTimerVoteId id;

    @Column(nullable = false)
    private boolean accepted;

    protected OnlineMatchTimerVote() {}
}
