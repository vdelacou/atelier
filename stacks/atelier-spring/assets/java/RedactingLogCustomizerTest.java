package com.example.app.infra;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTimeoutPreemptively;

import java.time.Duration;
import java.util.List;
import org.junit.jupiter.api.Test;
import org.springframework.boot.json.JsonWriter;

class RedactingLogCustomizerTest {
  @Test
  void aPersonalFieldInTheContextIsMaskedAndAnOpaqueIdIsKept() {
    JsonWriter<Object> writer =
        JsonWriter.of(
            members -> {
              members.add("message", "signup email=ada@example.test plan=pro");
              members.add("userEmail", "ada@example.test");
              members.add("orderId", "o-1");
              new RedactingLogCustomizer().customize(members);
            });
    assertEquals(
        "{\"message\":\"signup email=[REDACTED] plan=pro\",\"userEmail\":\"[REDACTED]\","
            + "\"orderId\":\"o-1\"}",
        writer.writeToString("event"));
  }

  @Test
  void aJsonBodyKeepsItsShape() {
    assertEquals(
        "{\"user\": {\"API_KEY\": \"[REDACTED]\", \"plan\": \"pro $1\"}}",
        RedactingLogCustomizer.redact("{\"user\": {\"API_KEY\": \"k 1\", \"plan\": \"pro $1\"}}"));
  }

  @Test
  void aBearerTokenIsMaskedWhole() {
    assertEquals(
        "Authorization: [REDACTED], status=401",
        RedactingLogCustomizer.redact("Authorization: Bearer abc.def, status=401"));
  }

  @Test
  void aWordThatOnlyContainsAKeyIsKept() {
    assertEquals(
        "filename=a.txt tokens_used=3 at 10:32",
        RedactingLogCustomizer.redact("filename=a.txt tokens_used=3 at 10:32"));
  }

  @Test
  void aKeyBehindAnotherKeyIsStillRead() {
    assertEquals(
        "signup failed: email=[REDACTED]",
        RedactingLogCustomizer.redact("signup failed: email=ada@example.test"));
    assertEquals("error:password=[REDACTED]", RedactingLogCustomizer.redact("error:password=hunter2"));
  }

  @Test
  void aSecretInAUrlQueryIsMaskedAlone() {
    assertEquals(
        "GET uri=/reset?token=[REDACTED]&x=1",
        RedactingLogCustomizer.redact("GET uri=/reset?token=abc123&x=1"));
    assertEquals(
        "url=https://x.test/a?email=[REDACTED]",
        RedactingLogCustomizer.redact("url=https://x.test/a?email=ada@example.test"));
  }

  @Test
  void aCookiePairIsMaskedAlone() {
    assertEquals(
        "Cookie: token=[REDACTED]; b=2", RedactingLogCustomizer.redact("Cookie: token=abc; b=2"));
  }

  @Test
  void anEscapedQuoteDoesNotEndTheValue() {
    assertEquals(
        "{\"password\":\"[REDACTED]\",\"p\":1}",
        RedactingLogCustomizer.redact("{\"password\":\"ab\\\"TAILSECRET\",\"p\":1}"));
  }

  @Test
  void aValueWithSpacesIsMaskedToTheNextFieldOrKey() {
    assertEquals(
        "User[name=[REDACTED], address=[REDACTED], id=3]",
        RedactingLogCustomizer.redact("User[name=Ada Lovelace, address=12 Main Street, id=3]"));
    assertEquals(
        "address=[REDACTED] plan=pro",
        RedactingLogCustomizer.redact("address=12 Main Street plan=pro"));
    assertEquals(
        "name: [REDACTED] status: 3", RedactingLogCustomizer.redact("name: Ada Lovelace status: 3"));
  }

  @Test
  void anApostropheDoesNotEndTheValue() {
    assertEquals(
        "User{name='[REDACTED]', id=3}",
        RedactingLogCustomizer.redact("User{name='Ada O'Brien', id=3}"));
    assertEquals(
        "User[name=[REDACTED], id=3]", RedactingLogCustomizer.redact("User[name=Ada O'Brien, id=3]"));
  }

  @Test
  void aQuotedMessageKeepsItsClosingQuote() {
    assertEquals(
        "sent 'email=[REDACTED]' twice",
        RedactingLogCustomizer.redact("sent 'email=ada@example.test' twice"));
  }

  @Test
  void base64PaddingIsNotTheNextKey() {
    assertEquals(
        "Authorization: [REDACTED], status=401",
        RedactingLogCustomizer.redact("Authorization: Basic YWRhOnNlY3JldA==, status=401"));
    assertEquals(
        "Authorization: [REDACTED] status=401",
        RedactingLogCustomizer.redact("Authorization: Basic YWRhOnNlY3JldA= status=401"));
  }

  @Test
  void aCutOffQuotedValueIsMaskedToTheEnd() {
    assertEquals(
        "{\"password\":\"[REDACTED]\"", RedactingLogCustomizer.redact("{\"password\":\"hunter2, and"));
  }

  @Test
  void anEmptyValueIsKept() {
    assertEquals("email=, plan=pro", RedactingLogCustomizer.redact("email=, plan=pro"));
  }

  @Test
  void aLongMessageOfAnyShapeIsReadInLinearTime() {
    for (String shape :
        List.of(
            "a",
            "a.",
            "\"",
            "'",
            "a=",
            "a:   ",
            "{",
            " ",
            "\\\"",
            "a&",
            "a ",
            "email=",
            "email= \"",
            "email:   ",
            "'email'")) {
      String line = shape.repeat(200_000 / shape.length());
      for (String text : List.of(line, "email=" + line, "email=\"" + line, "email " + line)) {
        assertTimeoutPreemptively(Duration.ofSeconds(30), () -> RedactingLogCustomizer.redact(text));
      }
    }
  }

  @Test
  void aNullMessageIsAnEmptyLine() {
    assertEquals("", RedactingLogCustomizer.redact(null));
  }
}
