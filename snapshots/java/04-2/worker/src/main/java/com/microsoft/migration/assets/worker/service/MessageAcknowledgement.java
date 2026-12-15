package com.microsoft.migration.assets.worker.service;

/**
 * Settlement operations for a message received from Azure Service Bus (PEEK_LOCK mode).
 */
public interface MessageAcknowledgement {

    /** Completes (removes) the message from the queue. */
    void complete();

    /** Abandons the lock so the message is redelivered; after max delivery count it moves to the dead-letter queue. */
    void abandon();

    /** Moves the message directly to the dead-letter queue. */
    void deadLetter(String reason, String description);
}
