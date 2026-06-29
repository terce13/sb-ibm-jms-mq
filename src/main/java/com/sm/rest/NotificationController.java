package com.sm.rest;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.sm.model.NotificationRequest;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import software.amazon.awssdk.services.sqs.SqsClient;
import software.amazon.awssdk.services.sqs.model.MessageAttributeValue;
import software.amazon.awssdk.services.sqs.model.SendMessageRequest;

import java.util.HashMap;
import java.util.Map;

@Slf4j
@RequestMapping("notification")
@RestController
public class NotificationController {

    private final SqsClient sqsClient;
    private final ObjectMapper objectMapper;
    private final String queueUrl;

    public NotificationController(SqsClient sqsClient, ObjectMapper objectMapper,
                                  @Value("${aws.sqs.queue-url}") String queueUrl) {
        this.sqsClient = sqsClient;
        this.objectMapper = objectMapper;
        this.queueUrl = queueUrl;
    }

    @PostMapping
    public ResponseEntity<NotificationRequest> createOrder(@RequestBody NotificationRequest notification)
            throws JsonProcessingException {
        log.info("Notification Message : '{}' ", notification.getMessage());

        Map<String, MessageAttributeValue> messageAttributes = new HashMap<>();
        messageAttributes.put("correlationId", MessageAttributeValue.builder()
                .dataType("String")
                .stringValue(notification.getIdentifier())
                .build());

        SendMessageRequest sendMessageRequest = SendMessageRequest.builder()
                .queueUrl(queueUrl)
                .messageBody(objectMapper.writeValueAsString(notification))
                .messageAttributes(messageAttributes)
                .build();

        sqsClient.sendMessage(sendMessageRequest);

        return new ResponseEntity<>(notification, HttpStatus.OK);
    }
}
