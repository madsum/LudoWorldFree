package com.ludoworldfree.backend.model;

import jakarta.persistence.Column;
import jakarta.persistence.Embeddable;
import java.io.Serializable;
import java.util.Objects;
import java.util.UUID;

@Embeddable
public class OnlineMatchTimerVoteId implements Serializable {
    @Column(name = "room_id", length = 64)
    private String roomId;

    @Column(name = "request_id")
    private UUID requestId;

    @Column(name = "voter_id")
    private UUID voterId;

    protected OnlineMatchTimerVoteId() {}

    @Override
    public boolean equals(Object other) {
        if (this == other) return true;
        if (!(other instanceof OnlineMatchTimerVoteId that)) return false;
        return Objects.equals(roomId, that.roomId)
                && Objects.equals(requestId, that.requestId)
                && Objects.equals(voterId, that.voterId);
    }

    @Override
    public int hashCode() {
        return Objects.hash(roomId, requestId, voterId);
    }
}
