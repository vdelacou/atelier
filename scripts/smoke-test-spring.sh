#!/usr/bin/env bash
#
# End-to-end smoke test of the atelier-spring stack skill.
#
# Unpacks the zip a developer receives, builds a small Spring Boot service from its files, and proves:
#   - conforming code passes the hook, verify (format, -Werror, tests, coverage tiers, PMD, layers) and PIT;
#   - the service refuses a request with no token, and answers 404 for another owner's order;
#   - each planted violation fails on its own rule. Plants that one Maven run can report together
#     share it, because a run costs far more than a check.
# The gate scripts and the shared pom sections have their own red cases in smoke-test-java.sh.
#
# H2 stands in for the database here only: a Windows runner has no Linux containers. The skill asks
# for Testcontainers on the real engine.
#
# Run locally: bash scripts/smoke-test-spring.sh   (JDK 21+, mvn, python3, git, network at first)
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FX="$(mktemp -d "${TMPDIR:-/tmp}/atelier-spring-smoke.XXXXXX")"
LOG="$FX.log"
ZIP="$FX.zip.d"
FAILURES=0
trap 'rm -rf "$FX" "$LOG" "$ZIP" 2>/dev/null || true' EXIT
pass() { echo "  ok:   $1"; }
fail() { echo "  FAIL: $1"; FAILURES=$((FAILURES + 1)); }
expect_ok() { local d="$1"; shift; if "$@" >"$LOG" 2>&1; then pass "$d"; else tail -60 "$LOG"; fail "$d"; fi; }
# $1 command output is read once; every following pair is a description and the words that prove it
expect_reds() {
  local cmd="$1" said; shift
  rm -f target/pmd.xml
  if bash -c "$cmd" >"$LOG" 2>&1; then tail -30 "$LOG"; fail "$cmd passed on planted violations"; return; fi
  said=$(cat "$LOG" target/pmd.xml 2>/dev/null || true)
  while [ $# -gt 0 ]; do
    if [[ "$said" == *"$2"* ]]; then pass "$1"; else tail -40 "$LOG"; fail "$1 (failed, but not on '$2')"; fi
    shift 2
  done
}
put() { mkdir -p "$(dirname "$1")"; cat > "$1"; }
command -v mvn >/dev/null 2>&1 || { echo "smoke-test-spring: 'mvn' not on PATH" >&2; exit 1; }

python3 "$REPO_ROOT/scripts/build-skill-zips.py" --out "$ZIP" && (cd "$ZIP" && python3 -m zipfile -e atelier-spring.zip .)
SKILL="$ZIP/atelier-spring"
A="$SKILL/assets"
cd "$FX"
git init -q && git config user.name smoke && git config user.email smoke@example.invalid && git config gc.auto 0

echo "== bootstrap from the zip =="
J=src/main/java/com/example/app T=src/test/java/com/example/app
mkdir -p .mvn .githooks scripts $J/{domain,infra} $T/{architecture,infra} src/main/resources src/test/resources
cp "$A/pom.xml" "$A/java/pmd-ruleset.xml" . && cp "$A/jvm.config" .mvn/ && cp "$A/gitattributes" .gitattributes
cp "$A/application.properties" src/main/resources/ && cp "$A/junit-platform.properties" src/test/resources/
cp "$A"/java/{Result,Ok,Err}.java $J/domain/ && cp "$A/java/RedactingLogCustomizer.java" $J/infra/
cp "$A/java/RedactingLogCustomizerTest.java" $T/infra/ && cp "$A"/java/{LayerRulesTest,SpringRulesTest}.java $T/architecture/
cp "$A/pre-commit-java" .githooks/pre-commit && cp "$A/commit-msg" .githooks/ && chmod +x .githooks/*
for name in $(grep -ohE 'scripts/[a-z-]+\.(sh|ts|py)' "$A/ci-java.yml" "$A/pre-commit-java" "$A/check-disciplines.sh" "$A/claude-settings.json" | sort -u) \
  $(sed -n 's/^for guard in \(.*\); do$/\1/p' "$A/check-disciplines.sh" | tr ' ' '\n' | sed 's/$/.sh/'); do
  file="${name#scripts/}"
  if grep -qF "\`assets/$file\`" "$SKILL/references/spring.md" && cp "$A/$file" scripts/; then :; else fail "spring.md's bootstrap does not copy $file, which a gate calls"; fi
done
cp "$A/check-isolation-tests.sh" scripts/   # opt-in where data has an owner, as it does here
printf '#!/usr/bin/env bash\nexec mvn "$@"\n' > mvnw && chmod +x mvnw
printf 'target/\n' > .gitignore
# H2 beside the shipped drivers, for this fixture's adapter test
python3 - <<'PY'
s = open('pom.xml').read()
h2 = '    <dependency>\n      <groupId>com.h2database</groupId>\n      <artifactId>h2</artifactId>\n      <scope>test</scope>\n    </dependency>\n  </dependencies>'
open('pom.xml', 'w', newline='\n').write(s.replace('  </dependencies>', h2, 1))
PY

put $J/domain/OrderId.java <<'X'
package com.example.app.domain;

import java.util.regex.Pattern;

public record OrderId(String value) {
  private static final Pattern SHAPE = Pattern.compile("^o-[0-9]{1,18}$");

  public OrderId {
    if (!SHAPE.matcher(value).matches()) {
      throw new IllegalArgumentException("order id");
    }
  }

  public enum Error {
    MALFORMED
  }

  public static Result<OrderId, Error> parse(String raw) {
    return SHAPE.matcher(raw).matches() ? new Ok<>(new OrderId(raw)) : new Err<>(Error.MALFORMED);
  }
}
X
put $J/domain/OwnerId.java <<'X'
package com.example.app.domain;

/** The person a verified token names; never a value from the request. */
public record OwnerId(String value) {}
X
put $J/domain/Order.java <<'X'
package com.example.app.domain;

public record Order(OrderId id, String status) {}
X
put $J/usecases/ports/Orders.java <<'X'
package com.example.app.usecases.ports;

import com.example.app.domain.Order;
import com.example.app.domain.OrderId;
import com.example.app.domain.OwnerId;
import com.example.app.domain.Result;
import java.util.Optional;

public interface Orders {
  Result<Optional<Order>, OrdersError> find(OwnerId owner, OrderId id);
}
X
put $J/usecases/ports/OrdersError.java <<'X'
package com.example.app.usecases.ports;

public record OrdersError(String cause) {}
X
put $J/usecases/FindOrder.java <<'X'
package com.example.app.usecases;

import com.example.app.domain.Err;
import com.example.app.domain.Ok;
import com.example.app.domain.Order;
import com.example.app.domain.OrderId;
import com.example.app.domain.OwnerId;
import com.example.app.domain.Result;
import com.example.app.usecases.ports.Orders;
import com.example.app.usecases.ports.OrdersError;
import java.util.Optional;

public final class FindOrder {
  private final Orders orders;

  public FindOrder(Orders orders) {
    this.orders = orders;
  }

  public enum Failure {
    NOT_FOUND,
    UNAVAILABLE
  }

  public Result<Order, Failure> forOwner(OwnerId owner, OrderId id) {
    return switch (orders.find(owner, id)) {
      case Ok<Optional<Order>, OrdersError>(var found) ->
          found.<Result<Order, Failure>>map(Ok::new).orElseGet(() -> new Err<>(Failure.NOT_FOUND));
      case Err<Optional<Order>, OrdersError>(var ignored) -> new Err<>(Failure.UNAVAILABLE);
    };
  }
}
X
put $J/infra/JdbcOrders.java <<'X'
package com.example.app.infra;

import com.example.app.domain.Err;
import com.example.app.domain.Ok;
import com.example.app.domain.Order;
import com.example.app.domain.OrderId;
import com.example.app.domain.OwnerId;
import com.example.app.domain.Result;
import com.example.app.usecases.ports.Orders;
import com.example.app.usecases.ports.OrdersError;
import java.util.Optional;
import org.springframework.dao.DataAccessException;
import org.springframework.jdbc.core.simple.JdbcClient;

public final class JdbcOrders implements Orders {
  private static final String FIND =
      """
      SELECT id, status FROM orders
      WHERE id = :id AND owner_id = :owner AND deleted_at IS NULL
      """;

  private final JdbcClient database;

  public JdbcOrders(JdbcClient database) {
    this.database = database;
  }

  @Override
  public Result<Optional<Order>, OrdersError> find(OwnerId owner, OrderId id) {
    try {
      return new Ok<>(
          database
              .sql(FIND)
              .param("id", id.value())
              .param("owner", owner.value())
              .query((row, at) -> new Order(new OrderId(row.getString(1)), row.getString(2)))
              .optional());
    } catch (DataAccessException e) {
      return new Err<>(new OrdersError(e.getClass().getSimpleName()));
    }
  }
}
X
put $J/api/OrdersController.java <<'X'
package com.example.app.api;

import com.example.app.domain.Err;
import com.example.app.domain.Ok;
import com.example.app.domain.Order;
import com.example.app.domain.OrderId;
import com.example.app.domain.OwnerId;
import com.example.app.usecases.FindOrder;
import org.springframework.http.HttpStatus;
import org.springframework.http.ProblemDetail;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RestController;

@RestController
public final class OrdersController {
  private final FindOrder findOrder;

  public OrdersController(FindOrder findOrder) {
    this.findOrder = findOrder;
  }

  public record OrderBody(String id, String status) {}

  @GetMapping("/api/orders/{id}")
  public ResponseEntity<Object> one(@PathVariable String id, @AuthenticationPrincipal Jwt token) {
    return switch (OrderId.parse(id)) {
      case Ok<OrderId, OrderId.Error>(var known) -> find(new OwnerId(token.getSubject()), known);
      case Err<OrderId, OrderId.Error>(var ignored) -> problem(HttpStatus.NOT_FOUND);
    };
  }

  private ResponseEntity<Object> find(OwnerId owner, OrderId id) {
    return switch (findOrder.forOwner(owner, id)) {
      case Ok<Order, FindOrder.Failure>(var order) ->
          ResponseEntity.ok(new OrderBody(order.id().value(), order.status()));
      case Err<Order, FindOrder.Failure>(var failure) ->
          problem(
              switch (failure) {
                case NOT_FOUND -> HttpStatus.NOT_FOUND;
                case UNAVAILABLE -> HttpStatus.SERVICE_UNAVAILABLE;
              });
    };
  }

  private static ResponseEntity<Object> problem(HttpStatus status) {
    return ResponseEntity.status(status).body(ProblemDetail.forStatus(status));
  }
}
X
put $J/composition/AppSettings.java <<'X'
package com.example.app.composition;

import java.net.URI;
import java.time.Duration;
import org.springframework.boot.context.properties.ConfigurationProperties;

@ConfigurationProperties("app")
public record AppSettings(SignIn signIn) {
  public record SignIn(String issuer, String audience, URI keysUrl, Duration keysTimeout) {}
}
X
put $J/composition/Application.java <<'X'
package com.example.app.composition;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.boot.context.properties.EnableConfigurationProperties;

@SpringBootApplication(scanBasePackages = "com.example.app")
@EnableConfigurationProperties(AppSettings.class)
public class Application {
  public static void main(String[] args) {
    SpringApplication.run(Application.class, args);
  }
}
X
put $J/composition/UseCaseConfiguration.java <<'X'
package com.example.app.composition;

import com.example.app.infra.JdbcOrders;
import com.example.app.usecases.FindOrder;
import com.example.app.usecases.ports.Orders;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.jdbc.core.simple.JdbcClient;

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
X
# The security configuration is the reference's own example, so the document cannot drift from working code.
awk '/^## Sign-in/{f=1} f' "$SKILL/references/spring.md" | awk '/^```/{n++; next} n==1' > $J/composition/SecurityConfiguration.java
put src/main/resources/db/migration/V1__orders.sql <<'X'
CREATE TABLE orders (
  id VARCHAR(20) PRIMARY KEY,
  owner_id VARCHAR(100) NOT NULL,
  status VARCHAR(20) NOT NULL,
  deleted_at TIMESTAMP
);
X
put $T/usecases/FindOrderTest.java <<'X'
package com.example.app.usecases;

import static org.junit.jupiter.api.Assertions.assertEquals;

import com.example.app.domain.Err;
import com.example.app.domain.Ok;
import com.example.app.domain.Order;
import com.example.app.domain.OrderId;
import com.example.app.domain.OwnerId;
import com.example.app.usecases.ports.OrdersError;
import java.util.Optional;
import org.junit.jupiter.api.Test;

class FindOrderTest {
  private static final Order PAID = new Order(new OrderId("o-1"), "paid");

  @Test
  void anOwnerFindsTheirOrder() {
    var find = new FindOrder((owner, id) -> new Ok<>(Optional.of(PAID)));
    assertEquals(new Ok<>(PAID), find.forOwner(new OwnerId("ada"), PAID.id()));
  }

  @Test
  void anOrderNobodyHasIsNotFound() {
    var find = new FindOrder((owner, id) -> new Ok<>(Optional.empty()));
    assertEquals(
        new Err<>(FindOrder.Failure.NOT_FOUND), find.forOwner(new OwnerId("ada"), PAID.id()));
  }

  @Test
  void aDatabaseThatDoesNotAnswerIsUnavailable() {
    var find = new FindOrder((owner, id) -> new Err<>(new OrdersError("timeout")));
    assertEquals(
        new Err<>(FindOrder.Failure.UNAVAILABLE), find.forOwner(new OwnerId("ada"), PAID.id()));
  }
}
X
put $T/domain/OrderIdTest.java <<'X'
package com.example.app.domain;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import org.junit.jupiter.api.Test;

class OrderIdTest {
  @Test
  void onlyAWellFormedIdIsAccepted() {
    assertEquals(new Ok<>(new OrderId("o-7")), OrderId.parse("o-7"));
    assertEquals(new Err<>(OrderId.Error.MALFORMED), OrderId.parse("7; DROP"));
    assertThrows(IllegalArgumentException.class, () -> new OrderId("x"));
  }
}
X
put $T/api/OrdersControllerTest.java <<'X'
package com.example.app.api;

import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.example.app.composition.Application;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.test.web.servlet.MockMvc;

@SpringBootTest(
    classes = Application.class,
    properties = {
      "SIGN_IN_ISSUER=https://sign-in.example.test",
      "SIGN_IN_AUDIENCE=app",
      "SIGN_IN_KEYS_URL=https://sign-in.example.test/keys",
      "DATABASE_URL=jdbc:h2:mem:orders;MODE=PostgreSQL;DB_CLOSE_DELAY=-1",
      "DATABASE_USER=sa",
      "DATABASE_PASSWORD="
    })
@AutoConfigureMockMvc
class OrdersControllerTest {
  private final MockMvc http;
  private final JdbcClient database;

  @Autowired
  OrdersControllerTest(MockMvc http, JdbcClient database) {
    this.http = http;
    this.database = database;
  }

  @BeforeEach
  void oneOrderOfAda() {
    database.sql("TRUNCATE TABLE orders").update();
    database.sql("INSERT INTO orders (id, owner_id, status) VALUES ('o-1', 'ada', 'paid')").update();
  }

  @Test
  void anOwnerReadsTheirOrder() throws Exception {
    http.perform(get("/api/orders/o-1").with(jwt().jwt(token -> token.subject("ada"))))
        .andExpect(status().isOk())
        .andExpect(jsonPath("$.status").value("paid"));
  }

  @Test
  void anotherOwnerGets404() throws Exception {
    http.perform(get("/api/orders/o-1").with(jwt().jwt(token -> token.subject("bob"))))
        .andExpect(status().isNotFound());
  }

  @Test
  void aMalformedIdIsNotFound() throws Exception {
    http.perform(get("/api/orders/x").with(jwt().jwt(token -> token.subject("ada"))))
        .andExpect(status().isNotFound());
  }

  @Test
  void aRequestWithoutATokenIsRefused() throws Exception {
    http.perform(get("/api/orders/o-1")).andExpect(status().isUnauthorized());
    http.perform(get("/anything")).andExpect(status().isUnauthorized());
  }
}
X
put $T/infra/JdbcOrdersTest.java <<'X'
package com.example.app.infra;

import static org.junit.jupiter.api.Assertions.assertInstanceOf;

import com.example.app.domain.Err;
import com.example.app.domain.OrderId;
import com.example.app.domain.OwnerId;
import org.junit.jupiter.api.Test;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.jdbc.datasource.DriverManagerDataSource;

class JdbcOrdersTest {
  @Test
  void aDatabaseWithoutTheTableIsAnErrorValueAndNotAnException() {
    var empty = JdbcClient.create(new DriverManagerDataSource("jdbc:h2:mem:empty"));
    var found = new JdbcOrders(empty).find(new OwnerId("ada"), new OrderId("o-1"));
    assertInstanceOf(Err.class, found);
  }
}
X
git config core.hooksPath .githooks
expect_ok "spotless formats the fixture" ./mvnw -q spotless:apply
expect_ok "verify passes: -Werror, tests, coverage tiers, PMD, layers, 401 and 404 cases" ./mvnw -q verify
expect_ok "PIT holds 90 on domain and usecases" ./mvnw -q org.pitest:pitest-maven:mutationCoverage
expect_ok "isolation gate finds the cross-owner test" bash scripts/check-isolation-tests.sh --all
git add .gitignore $J/domain $J/usecases   # a real first commit: the size gate allows ten files
expect_ok "the shipped hook accepts a clean commit" git commit -m "feat: find an order"
git add -A && git -c core.hooksPath=/dev/null commit -qm "chore: fixture"

echo "== planted violations =="
put $J/infra/Bad.java <<'X'
package com.example.app.infra;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.web.client.RestClient;

public class Bad {
  @Value("${x}")
  private String x;

  public String call() {
    return x + RestClient.create().get().uri("https://x.test").retrieve().body(String.class);
  }
}
X
put $J/usecases/BadUseCase.java <<'X'
package com.example.app.usecases;

import org.springframework.stereotype.Service;

@Service
public class BadUseCase {}
X
put $J/api/BadSql.java <<'X'
package com.example.app.api;

import org.springframework.jdbc.core.simple.JdbcClient;

public record BadSql(JdbcClient database) {}
X
expect_reds "./mvnw -q test -Dtest='*RulesTest'" \
  "a @Value field is rejected (rule 1)" "noFieldInjection" \
  "a RestClient made by hand is rejected (rule 29)" "httpClientsComeFromTheConfiguredBuilder" \
  "SQL in a controller package is rejected (rule 37)" "sqlStaysInInfra" \
  "a Spring annotation on a use-case is rejected (rule 37)" "useCasesKnowNoFrameworkBeyondTheCdiScope"
git clean -fdq src
put $J/domain/Untested.java <<'X'
package com.example.app.domain;

public final class Untested {
  public int twice(int n) {
    return n * 2;
  }
}
X
# the two plain unit tests cover domain in full, so only the plant is left; no application starts
# not -q: JaCoCo names the package in a warning
expect_reds "./mvnw -B verify -Dtest='OrderIdTest,FindOrderTest'" \
  "an untested domain class fails the coverage tier" "package com.example.app.domain: lines covered ratio is"
git clean -fdq src
# every exclusion goes: Maven keeps the first starter's, so dropping a later one brings nothing in
python3 - <<'PY'
import re
s = open('pom.xml').read()
bare, dropped = re.subn(r'\s*<exclusions>\s*<!-- rule 13.*?</exclusions>', '', s, flags=re.S)
assert dropped > 0, 'no rule 13 exclusion in the pom'
open('pom.xml', 'w', newline='\n').write(bare)
PY
expect_reds "./mvnw -q validate" "a test starter that brings Mockito is rejected (rule 13)" "No mock library in the pom"
git checkout -q -- pom.xml

echo
if [ "$FAILURES" -eq 0 ]; then echo "smoke-test-spring: all checks passed"; else echo "smoke-test-spring: $FAILURES failure(s)"; exit 1; fi
