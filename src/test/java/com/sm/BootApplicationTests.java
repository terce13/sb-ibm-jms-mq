package com.sm;

import org.junit.jupiter.api.Test;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.mock.mockito.MockBean;
import software.amazon.awssdk.services.sqs.SqsClient;

@SpringBootTest
class BootApplicationTests {

	@MockBean
	private SqsClient sqsClient;

	@Test
	void contextLoads() {
	}

}
