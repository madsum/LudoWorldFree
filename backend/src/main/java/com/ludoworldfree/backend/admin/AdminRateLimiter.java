package com.ludoworldfree.backend.admin;

import java.time.Duration;
import java.util.ArrayDeque;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ConcurrentMap;
import org.springframework.stereotype.Component;

/** Process-local abuse guard. Use an edge rate limiter for a distributed limit. */
@Component
public class AdminRateLimiter {
    private final ConcurrentMap<String, Bucket> buckets = new ConcurrentHashMap<>();

    public boolean allow(String key, int limit, Duration window) {
        long now = System.currentTimeMillis();
        long cutoff = now - window.toMillis();
        Bucket bucket = buckets.computeIfAbsent(key, ignored -> new Bucket());
        synchronized (bucket) {
            while (!bucket.timestamps.isEmpty() && bucket.timestamps.peekFirst() <= cutoff) {
                bucket.timestamps.removeFirst();
            }
            if (bucket.timestamps.size() >= limit) return false;
            bucket.timestamps.addLast(now);
        }
        if (buckets.size() > 10_000) buckets.entrySet().removeIf(entry -> {
            synchronized (entry.getValue()) {
                return entry.getValue().timestamps.isEmpty()
                        || entry.getValue().timestamps.peekFirst() <= cutoff;
            }
        });
        return true;
    }

    private static final class Bucket {
        private final ArrayDeque<Long> timestamps = new ArrayDeque<>();
    }
}
