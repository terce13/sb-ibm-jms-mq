package com.sm.jms;

import com.amazonaws.services.lambda.runtime.Context;
import com.amazonaws.services.lambda.runtime.RequestHandler;
import com.amazonaws.services.lambda.runtime.events.SQSEvent;
import com.amazonaws.services.lambda.runtime.events.SQSEvent.SQSMessage;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.sm.model.NotificationRequest;
import lombok.extern.slf4j.Slf4j;

@Slf4j
public class NotificationSqsHandler implements RequestHandler<SQSEvent, Void> {

    private static final ObjectMapper OBJECT_MAPPER = new ObjectMapper();

    @Override
    public Void handleRequest(SQSEvent event, Context context) {
        if (event == null || event.getRecords() == null) {
            log.warn("Received empty SQS event with no records");
            return null;
        }

        for (SQSMessage record : event.getRecords()) {
            handleRecord(record);
        }

        return null;
    }

    private void handleRecord(SQSMessage record) {
        NotificationRequest notification = deserialize(record);
        if (notification == null) {
            return;
        }

        log.info("Notification Receive Message: {} and correlation id: {}",
                notification.getMessage(), notification.getIdentifier());
    }

    private NotificationRequest deserialize(SQSMessage record) {
        String body = record == null ? null : record.getBody();
        if (body == null || body.trim().isEmpty()) {
            log.error("Skipping SQS message with empty body (messageId: {})",
                    record == null ? null : record.getMessageId());
            return null;
        }

        try {
            return OBJECT_MAPPER.readValue(body, NotificationRequest.class);
        } catch (Exception e) {
            log.error("Failed to deserialize SQS message body (messageId: {}): {}",
                    record.getMessageId(), body, e);
            return null;
        }
    }
}
