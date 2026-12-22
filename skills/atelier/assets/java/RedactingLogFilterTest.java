package com.example.app.infra;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.util.logging.Level;
import org.jboss.logmanager.ExtLogRecord;
import org.jboss.logmanager.formatters.PatternFormatter;
import org.junit.jupiter.api.Test;

class RedactingLogFilterTest {
  private static ExtLogRecord logged(String message, Object... values) {
    var event = new ExtLogRecord(Level.INFO, message, ExtLogRecord.FormatStyle.PRINTF, "test");
    event.setParameters(values);
    event.putMdc("userEmail", "ada@example.test");
    event.putMdc("orderId", "o-1");
    assertTrue(new RedactingLogFilter().isLoggable(event));
    return event;
  }

  private static String message(ExtLogRecord event) {
    return new PatternFormatter("%s").format(event);
  }

  @Test
  void aPersonalFieldInTheContextIsMaskedAndAnOpaqueIdIsKept() {
    var event = logged("order placed");
    assertEquals("[REDACTED]", event.getMdc("userEmail"));
    assertEquals("o-1", event.getMdc("orderId"));
    assertEquals("order placed", message(event));
  }

  @Test
  void aKeyedValueInTheMessageIsMaskedAfterFormatting() {
    assertEquals(
        "signup email=[REDACTED] plan=pro",
        message(logged("signup email=%s plan=%s", "ada@example.test", "pro")));
  }

  @Test
  void aJsonBodyKeepsItsShape() {
    assertEquals(
        "{\"user\": {\"API_KEY\": \"[REDACTED]\", \"plan\": \"pro $1\"}}",
        RedactingLogFilter.redact("{\"user\": {\"API_KEY\": \"k 1\", \"plan\": \"pro $1\"}}"));
  }

  @Test
  void aBearerTokenIsMaskedWhole() {
    assertEquals(
        "Authorization: [REDACTED], status=401",
        RedactingLogFilter.redact("Authorization: Bearer abc.def, status=401"));
  }

  @Test
  void aWordThatOnlyContainsAKeyIsKept() {
    assertEquals(
        "filename=a.txt tokens_used=3 at 10:32",
        RedactingLogFilter.redact("filename=a.txt tokens_used=3 at 10:32"));
  }

  @Test
  void aNullMessageIsAnEmptyLine() {
    assertEquals("", RedactingLogFilter.redact(null));
  }
}
