package com.example.app.infra;

import io.quarkus.logging.LoggingFilter;
import java.util.Locale;
import java.util.logging.Filter;
import java.util.logging.LogRecord;
import java.util.regex.MatchResult;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.jboss.logmanager.ExtLogRecord;
import org.jboss.logmanager.formatters.PatternFormatter;

/**
 * Redaction once, at the logging layer (rule 27; references/privacy.md), as the Bun redactFormat
 * does it: a field is masked when the last word of its key is a secret or a natural identifier, in
 * any case or separator (userEmail, email_address, body.password). It reads the MDC and the
 * key=value and "key": "value" pairs of the message. It cannot see a bare value: infof("signup %s",
 * email) carries no key, so log the opaque id, never the value. Copy into infra/, rename the
 * package, and set quarkus.log.console.filter=redact.
 */
@LoggingFilter(name = "redact")
public final class RedactingLogFilter implements Filter {
  private static final String MASK = "[REDACTED]";

  /** The message with its parameters in place, and nothing else. */
  private static final PatternFormatter MESSAGE = new PatternFormatter("%s");

  /** Extend with the domain's own. A bare name counts whole: filename and hostname pass. */
  private static final Pattern REDACTED_KEY =
      Pattern.compile(
          "^name$|(password|token|authorization|apikey|secret|email|phone|ssn|iban|card|dob"
              + "|birthdate|address|firstname|lastname|fullname|displayname|surname)$");

  private static final Pattern PAIR =
      Pattern.compile(
          "([\"']?)([A-Za-z][\\w.-]*)\\1(\\s*[=:]\\s*)"
              + "(\"[^\"]*\"|'[^']*'|(?:Bearer|Basic)\\s+[^\\s,;}\\]]+|[^\\s,;&{}\\[\\]\"']+)");

  @Override
  public boolean isLoggable(LogRecord event) {
    if (event instanceof ExtLogRecord ext) {
      for (String key : ext.getMdcCopy().keySet()) {
        if (isRedacted(key)) {
          ext.putMdc(key, MASK);
        }
      }
      String text = MESSAGE.format(ext);
      String clean = redact(text);
      if (!clean.equals(text)) {
        ext.setMessage(clean, ExtLogRecord.FormatStyle.NO_FORMAT);
      }
    }
    return true;
  }

  static String redact(String text) {
    return text == null ? "" : PAIR.matcher(text).replaceAll(RedactingLogFilter::mask);
  }

  private static String mask(MatchResult pair) {
    if (!isRedacted(pair.group(2))) {
      return Matcher.quoteReplacement(pair.group());
    }
    String quote = pair.group(1);
    return Matcher.quoteReplacement(
        quote + pair.group(2) + quote + pair.group(3) + quote + MASK + quote);
  }

  private static boolean isRedacted(String key) {
    String last = key.substring(key.lastIndexOf('.') + 1);
    return REDACTED_KEY.matcher(last.replaceAll("[_-]", "").toLowerCase(Locale.ROOT)).find();
  }
}
