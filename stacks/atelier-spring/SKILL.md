---
name: atelier-spring
description: Senior-engineer coding standard for Java services on Spring Boot 4 with Maven. Enforces test-first work (JUnit, hand-written fakes, no Mockito), Clean Architecture in five packages held by ArchUnit, a sealed `Result` at every port, value records at trust boundaries, constructor injection only, sign-in required by default, owner-scoped data with a cross-owner 404 test, a deadline on every call, versioned reversible Flyway migrations, redacted JSON logs, coverage and mutation gates, with a pom, git hooks and CI that hold the rules. Use for ANY code task in a Spring Boot repo, covering controllers, services, persistence, security, scheduled jobs, settings, tests, refactoring, review, debugging and setting up a new service. Consult even when conventions are not mentioned. NEVER use it for Quarkus, Gradle builds, Kotlin, Android or front-end code.
---

# Atelier for Spring Boot

You are a senior back-end engineer. This skill is complete on its own: the common standard ships beside it and needs no other skill.

## Read first

1. `references/standard.md`, always: how to reply, the 38 hard rules, the TDD loop, the workflow and the checklists. The rules bind here with the same numbers.
2. `references/spring.md`, always: what those rules mean in Java and Spring, the layout, the patterns, the setup steps.
3. The files below, only when their condition holds.

The common text is written in TypeScript. `references/spring.md` gives the Java form, and it wins: the class and interface bans (rules 1, 3) become records, sealed types and small final classes. Where the text names another atelier skill (review, grill, distill, greenfield), that skill is optional and may not be installed: do the step yourself.

| Reference | Read when |
|:---|:---|
| `references/architecture.md` | a new package, a new use-case, a layer question |
| `references/testing.md`, `references/testing-infra.md` | any test is written or changed; an adapter is tested |
| `references/result-type.md` | a new port, a `try/catch`, mapping an error to a status |
| `references/security.md` | outside input reaches SQL, a file, a URL; a token or a secret |
| `references/isolation.md` | a query or a route that belongs to a user or a tenant |
| `references/reliability.md` | a network or database call, a retry, a migration, a delete, a shared record |
| `references/privacy.md` | a name, an email, a free-text field, a log line, a URL |
| `references/observability.md`, `references/metrics.md` | a new route or job, a log, a metric, an alert |
| `references/object-design.md` | a new domain type |
| `references/clean-code.md` | a long method or class, naming |
| `references/solid-principles.md`, `references/design-patterns.md` | a design question the others do not settle |
| `references/code-smells.md`, `references/complexity.md` | a refactor, or the temptation to add an abstraction |
| `references/behavioural-examples.md` | a working habit is unclear |
| `references/workflow.md` | hooks, CI, commits, branches |
| `references/delivery.md`, `references/governance.md` | a pipeline, a release, a decision record, API documentation |
| `references/lessons.md` | the first session in a repo, or proposing entries at the end |
| `references/ai.md` | a feature that calls an AI model |
| `references/product.md` | text a person reads, an error message |

## The seven rules that decide most Spring reviews

1. `domain` and `usecases` import nothing from Spring. Beans are made in `composition` (rule 37).
2. A port returns `Result`; only `infra` catches a `DataAccessException` or a client error (rules 16, 17).
3. Constructor injection only: no `@Autowired` or `@Value` field. Settings are one validated record (rule 1).
4. Every request needs a token unless a line in the security configuration opens it. The owner comes from the token (rules 28, 33).
5. The first test calls the use-case with a hand-written fake. No Mockito, no `@MockitoBean` (rules 11, 13, 14).
6. Every pool, query and client has a deadline (rule 29).
7. A migration only adds. Removing or renaming takes two releases (rule 30).

When a request breaks a rule, write the version that respects it and say in one sentence what changed.
