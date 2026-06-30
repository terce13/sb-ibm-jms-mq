# Notification SQS Handler (AWS Lambda)

A cloud-native AWS Lambda that consumes notification alerts from an Amazon SQS
queue. It replaces the previous Spring Boot + IBM MQ / JMS implementation; all
IBM MQ and JMS dependencies have been removed.

## Handler

- Class: `com.sm.jms.NotificationSqsHandler`
- Signature: `implements RequestHandler<SQSEvent, Void>`
- Each SQS record body is expected to be JSON matching `NotificationRequest`:

      {
        "message": "hello world",
        "identifier": "U123-123"
      }

- JSON deserialization is handled gracefully: empty/null bodies and malformed
  payloads are logged and skipped, and a bad record never aborts the rest of the
  batch.

## Build

    ./mvnw clean package

Produces a deployable fat jar at `target/notification-sqs-handler.jar` (built
with the Maven Shade plugin).

## Deploy

Configure the Lambda handler entrypoint as:

    com.sm.jms.NotificationSqsHandler::handleRequest

and attach an SQS event source mapping to the function.
