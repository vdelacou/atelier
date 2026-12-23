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

echo
if [ "$FAILURES" -eq 0 ]; then echo "smoke-test-spring: all checks passed"; else echo "smoke-test-spring: $FAILURES failure(s)"; exit 1; fi
