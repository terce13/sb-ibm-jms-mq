package com.sm.handler;

import com.amazonaws.services.lambda.runtime.Context;
import com.amazonaws.services.lambda.runtime.RequestHandler;
import com.amazonaws.services.lambda.runtime.events.SQSEvent;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.sm.model.NotificationRequest;

public class NotificationSqsHandler implements RequestHandler<SQSEvent, Void> {

    private static final ObjectMapper objectMapper = new ObjectMapper();

    @Override
    public Void handleRequest(SQSEvent sqsEvent, Context context) {
        for (SQSEvent.SQSMessage record : sqsEvent.getRecords()) {
            try {
                NotificationRequest notification = objectMapper.readValue(
                        record.getBody(), NotificationRequest.class);

                context.getLogger().log(String.format(
                        "Notification Receive Message: %s and correlation id: %s",
                        notification.getMessage(), notification.getIdentifier()));

            } catch (Exception e) {
                context.getLogger().log(String.format(
                        "Failed to deserialize SQS message [messageId=%s]: %s",
                        record.getMessageId(), e.getMessage()));
            }
        }
        return null;
    }
}
