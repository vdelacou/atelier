# Spring Boot variant

Applies to a Java service on Spring Boot 4 built with Maven. The hard rules keep their numbers from `references/standard.md`; this file gives their Java form. Every claim marked with a gate below was seen to fail on a violation.

## Layout

```
src/main/java/com/example/app/
├── domain/            # value records, sealed types, pure logic: the JDK only
├── usecases/          # application services, one job each: plain final classes
│   └── ports/         # interfaces that return Result
├── infra/             # adapters: JdbcClient, RestClient, the log redactor
├── api/               # controllers and their request and response records
└── composition/       # Application, @Configuration classes, settings, schedules
src/main/resources/
├── application.properties
└── db/migration/      # Flyway V*__*.sql
src/test/java/...      # mirrors the tree; fakes in testsupport/
```

A larger service puts the five packages under each feature (`com.example.app.orders.domain`); the gates read both shapes. `Application` sits in `composition`, so it names the root: `@SpringBootApplication(scanBasePackages = "com.example.app")`.

## The hard rules in Java

| Rule | In Spring | Held by |
|:---|:---|:---|
| 1, 3 | Records for data, sealed interfaces for alternatives, small `final` classes with constructor injection. Interfaces are the ports. No inheritance for reuse | `SpringRulesTest` for field injection, review for the rest |
| 4 | SLF4J, never `System.out` or `printStackTrace` | PMD |
| 5 | `./mvnw` only | review |
| 8 | google-java-format through Spotless, no wildcard import | `spotless:check` |
| 10, 16 | A business failure is an `Err` value, never an exception class | review |
| 12 | A value record with a validating constructor and a `parse` factory that returns `Result` | review |
| 13 | Hand-written fakes. Every Spring test starter brings Mockito, so each one excludes it | the enforcer, `check-pom.sh` |
| 15 | `-Xlint:all,-classfile -Werror`, no `@SuppressWarnings` or `NOPMD` | compiler, `check-no-suppressions.sh`, PMD |
| 17 | `try/catch` in `infra` and in one `@RestControllerAdvice` | review |
| 19 | Exact versions; the Spring Boot parent decides the rest | the enforcer, `check-pom.sh` |
| 20 | No file access in `domain` or `usecases` | `LayerRulesTest` |
| 21, 22 | Not applicable, no user interface | |
| 27 | Redaction once, in the JSON log writer | `check-pii-channels.sh`, the redactor's test |
| 29 | No `RestTemplate`, no `RestClient.create()` or `RestClient.builder()` | `SpringRulesTest` |
| 35 | Complexity at most 10 per method | PMD |
| 36 | Random test order | `junit-platform.properties` |
| 37 | The five layers; no Spring in `domain` or `usecases`; no SQL in `api` | `LayerRulesTest`, `SpringRulesTest` |

Coverage is 100 percent of lines in `domain` and `usecases` and 80 in the rest. PIT holds every class of `domain` and `usecases` at 90.

## Use-cases and beans

A use-case is a plain class. Spring learns about it in `composition`, so the class needs no `@Service`:

```java
@Configuration(proxyBeanMethods = false)
public class UseCaseConfiguration {
  @Bean
  Orders orders(JdbcClient database) {
    return new JdbcOrders(database);
  }

  @Bean
  FindOrder findOrder(Orders orders) {
    return new FindOrder(orders);
  }
}
```

Settings are one `@ConfigurationProperties` record. Secrets come from the environment, with no default value, so a missing one stops the start. Time arrives as an `InstantSource`.

## Controllers

A controller parses the input, calls one use-case and maps the `Result` with an exhaustive `switch`:

```java
@GetMapping("/api/orders/{id}")
public ResponseEntity<Object> one(@PathVariable String id, @AuthenticationPrincipal Jwt token) {
  return switch (OrderId.parse(id)) {
    case Ok<OrderId, OrderId.Error>(var known) -> find(new OwnerId(token.getSubject()), known);
    case Err<OrderId, OrderId.Error>(var ignored) -> problem(HttpStatus.NOT_FOUND);
  };
}
```

- Request and response bodies are records of `api`, never a domain type.
- Errors are `ProblemDetail`, with a stable code and no internal detail.
- One `@RestControllerAdvice` turns an unexpected exception into a 500 and logs it once.
- A search with personal data is a POST with a body (rule 27).
- Lists use keyset pagination and a maximum page size.
- A stale write answers 409 with the current state (rule 31).

## Sign-in

Every request needs a valid token. The signature, issuer, audience and expiry are all checked, and the key download has a deadline:

```java
package com.example.app.composition;

import com.nimbusds.jose.jwk.source.JWKSourceBuilder;
import com.nimbusds.jose.proc.SecurityContext;
import com.nimbusds.jose.util.DefaultResourceRetriever;
import java.net.MalformedURLException;
import java.util.List;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.security.config.Customizer;
import org.springframework.security.config.annotation.web.builders.HttpSecurity;
import org.springframework.security.config.annotation.web.configurers.AbstractHttpConfigurer;
import org.springframework.security.config.http.SessionCreationPolicy;
import org.springframework.security.oauth2.jwt.JwtAudienceValidator;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtIssuerValidator;
import org.springframework.security.oauth2.jwt.JwtValidators;
import org.springframework.security.oauth2.jwt.NimbusJwtDecoder;
import org.springframework.security.web.SecurityFilterChain;

@Configuration(proxyBeanMethods = false)
public class SecurityConfiguration {
  private static final int LARGEST_KEY_SET_BYTES = 100_000;

  @Bean
  SecurityFilterChain everyRequestNeedsAToken(HttpSecurity http) {
    return http.authorizeHttpRequests(
            requests ->
                requests
                    .requestMatchers("/actuator/health/**")
                    .permitAll()
                    .anyRequest()
                    .authenticated())
        .oauth2ResourceServer(server -> server.jwt(Customizer.withDefaults()))
        // the token travels in a header that a browser never adds by itself, so CSRF cannot apply;
        // a service that signs people in with a cookie keeps the protection on
        .csrf(AbstractHttpConfigurer::disable)
        .sessionManagement(
            session -> session.sessionCreationPolicy(SessionCreationPolicy.STATELESS))
        .build();
  }

  @Bean
  JwtDecoder jwtDecoder(AppSettings settings) throws MalformedURLException {
    var signIn = settings.signIn();
    int timeout = Math.toIntExact(signIn.keysTimeout().toMillis());
    var keys =
        JWKSourceBuilder.<SecurityContext>create(
                signIn.keysUrl().toURL(),
                new DefaultResourceRetriever(timeout, timeout, LARGEST_KEY_SET_BYTES))
            .build();
    var decoder = NimbusJwtDecoder.withJwkSource(keys).build();
    decoder.setJwtValidator(
        JwtValidators.createDefaultWithValidators(
            List.of(
                new JwtIssuerValidator(signIn.issuer()),
                new JwtAudienceValidator(signIn.audience()))));
    return decoder;
  }
}
```

The owner is `token.getSubject()` or a verified claim, never a header or a parameter. Each route on owned data ships a test where owner B asks for owner A's record and gets 404 (rule 28). Rate limits stand in front of every open route.

## Persistence

- `JdbcClient` with named parameters and the SQL in a text block. JPA is accepted where the repository already has it: entities stay in `infra`, are mapped to domain records there, and `spring.jpa.open-in-view` is `false`.
- The owner is part of every `WHERE`, and row-level security is the second layer.
- Reads exclude soft-deleted rows. A hard delete lives in a `retention` or `erasure` package (rule 30).
- A record that two people can edit has a `version` column: `UPDATE ... WHERE id = :id AND version = :version`, and zero rows updated is a conflict (rule 31).
- `@Transactional` sits on a public adapter method in `infra`, one transaction per port call. A call inside the same class bypasses it. A use-case that needs two writes to succeed together asks one port method for both.
- An event or an email that follows a write is recorded in the same transaction, in an outbox table, and a scheduled worker sends it (rule 29).
- Flyway migrations only add. A rename is: add, write both, backfill, switch reads, then a later `*contract*` migration removes.
- The service's database account cannot change the schema; migrations run with another one.

## Outbound calls

Inject the auto-configured `RestClient.Builder`. It carries `spring.http.clients.connect-timeout`, `spring.http.clients.read-timeout` and tracing; a client made by hand carries none of them, and `SpringRulesTest` rejects it. The adapter turns a client exception into an `Err` with a kind the use-case can act on. Retry only an idempotent call, a bounded number of times, with jitter.

## Jobs

A schedule is a small class in `composition` that calls one use-case or retention adapter and logs the result. With several running copies of the service, a job takes a database lock or claims its rows with `FOR UPDATE SKIP LOCKED`. Every job can run twice without harm.

## Logs and traces

`assets/application.properties` writes one JSON object per line and masks personal fields through `RedactingLogCustomizer`. Log an event name and opaque ids: `LOG.info("order paid: order={}", id.value())`. A value with no key cannot be masked, so never write `"signup " + email`. The OpenTelemetry starter exports traces and metrics; its endpoint comes from the environment.

## Testing

- The use-case test is the first one: a hand-written fake for each port, no Spring context, milliseconds to run.
- The controller test starts the application once with `@SpringBootTest` and `MockMvc`, which is Spring's in-process client and not a mock library. It covers 200, 401, the cross-owner 404 and each error status. `jwt()` from `spring-security-test` provides the token.
- The adapter test runs on the real database engine through Testcontainers and `@ServiceConnection`. H2 accepts SQL that the real engine refuses.
- An HTTP adapter is tested against a small local server (`com.sun.net.httpserver`), with a slow answer to prove the deadline.
- Give all context tests the same configuration, so Spring starts it once.
- To replace a bean, use a `@TestConfiguration` with a `@Primary` fake.

## Bootstrap checklist

1. Create the Maven wrapper (`mvn wrapper:wrapper`) and commit it. Copy `assets/pom.xml` to the root and set `<groupId>`, `<artifactId>` and `<app.package>`; the coverage and mutation gates read that property. Remove a starter the service does not need. For another database, change the driver, the Flyway module and the Testcontainers module together.
2. Copy `assets/jvm.config` to `.mvn/jvm.config`, `assets/java/pmd-ruleset.xml` to the root and `assets/gitattributes` to `.gitattributes`. Ignore `target/`.
3. Copy `assets/application.properties` to `src/main/resources/` and `assets/junit-platform.properties` to `src/test/resources/`.
4. Copy, and rename the package in each: `assets/java/Result.java`, `assets/java/Ok.java`, `assets/java/Err.java` and the example `assets/java/Email.java` to `domain`; `assets/java/RedactingLogCustomizer.java` to `infra`, with `assets/java/RedactingLogCustomizerTest.java` in the tests; `assets/java/LayerRulesTest.java` and `assets/java/SpringRulesTest.java` to `architecture` in the tests.
5. Copy to `scripts/`: `assets/check-commit-size.sh`, `assets/check-commit-messages.sh`, `assets/check-commit-range.sh`, `assets/check-pom.sh`, `assets/check-no-suppressions.sh`, `assets/check-disciplines.sh`, `assets/check-pii-channels.sh`, `assets/check-io-deadlines.sh`, `assets/check-data-lifecycle.sh`, `assets/check-isolation-tests.sh`, `assets/check-docs.sh`, `assets/pit-changed.sh`, `assets/check-pit-score.py`, `assets/check-reply.py`.
6. Copy `assets/pre-commit-java` to `.githooks/pre-commit` and `assets/commit-msg` to `.githooks/commit-msg`, make them executable, and run `git config core.hooksPath .githooks`.
7. Copy to `.github/workflows/`: `assets/ci-java.yml` as `ci.yml`, `assets/mutation-java.yml` and `assets/audit-java.yml`. Set the Java version there and in the pom to the same number. Copy `assets/claude-settings.json` to `.claude/settings.json`, or merge it.
8. Put the text of `assets/claude-md-pointer.md` at the top of `CLAUDE.md`.
9. Write one use-case through its first failing test, then its route with the 401 and 404 cases. `./mvnw verify` passes before the first commit.

## Moving an existing service

One landing per step, and ask before each commit: the pom gates with thresholds at today's level, the hooks and CI, `SpringRulesTest`, then one feature at a time into the five packages, with its Mockito tests replaced by fakes as it moves. Raise the thresholds with each feature. A service built with Gradle stays outside this skill.

## Red flags

- `@Service`, `@Transactional` or `@Autowired` in `domain` or `usecases`.
- A controller that builds SQL, catches an exception or returns an entity.
- `Optional.get()`, a `null` returned from a port, `catch (Exception e)` in an adapter.
- `permitAll()` on anything but health, or `csrf` disabled in a service that uses a cookie.
- `findAll()` on a table that grows, or a query without the owner.
- `@MockitoBean`, `@DirtiesContext`, `Thread.sleep` in a test.
- A migration that was edited after it ran.
