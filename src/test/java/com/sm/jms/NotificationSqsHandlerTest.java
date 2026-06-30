package com.sm.jms;

import com.amazonaws.services.lambda.runtime.events.SQSEvent;
import com.amazonaws.services.lambda.runtime.events.SQSEvent.SQSMessage;
import org.junit.jupiter.api.Test;

import java.util.Arrays;
import java.util.Collections;

import static org.junit.jupiter.api.Assertions.assertDoesNotThrow;
import static org.junit.jupiter.api.Assertions.assertNull;

class NotificationSqsHandlerTest {

    private final NotificationSqsHandler handler = new NotificationSqsHandler();

    @Test
    void handlesValidPayload() {
        SQSEvent event = eventWith(message("{\"message\":\"hello world\",\"identifier\":\"U123-123\"}"));
        assertNull(handler.handleRequest(event, null));
    }

    @Test
    void deserializationFailureIsHandledGracefully() {
        SQSEvent event = eventWith(message("this-is-not-json"));
        assertDoesNotThrow(() -> handler.handleRequest(event, null));
    }

    @Test
    void emptyOrNullBodyIsSkippedGracefully() {
        SQSEvent event = eventWith(message(""), message(null));
        assertDoesNotThrow(() -> handler.handleRequest(event, null));
    }

    @Test
    void oneBadMessageDoesNotStopTheBatch() {
        SQSEvent event = eventWith(
                message("not-json"),
                message("{\"message\":\"ok\",\"identifier\":\"id-1\"}"));
        assertDoesNotThrow(() -> handler.handleRequest(event, null));
    }

    @Test
    void emptyEventIsHandledGracefully() {
        SQSEvent event = new SQSEvent();
        event.setRecords(Collections.emptyList());
        assertDoesNotThrow(() -> handler.handleRequest(event, null));
        assertDoesNotThrow(() -> handler.handleRequest(new SQSEvent(), null));
        assertDoesNotThrow(() -> handler.handleRequest(null, null));
    }

    private static SQSEvent eventWith(SQSMessage... messages) {
        SQSEvent event = new SQSEvent();
        event.setRecords(Arrays.asList(messages));
        return event;
    }

    private static SQSMessage message(String body) {
        SQSMessage message = new SQSMessage();
        message.setMessageId("test-message-id");
        message.setBody(body);
        return message;
    }
}
