package com.example.app.architecture;

import static com.tngtech.archunit.core.domain.JavaCall.Predicates.target;
import static com.tngtech.archunit.core.domain.properties.HasName.Predicates.nameMatching;
import static com.tngtech.archunit.core.domain.properties.HasOwner.Predicates.With.owner;
import static com.tngtech.archunit.lang.syntax.ArchRuleDefinition.noClasses;
import static com.tngtech.archunit.lang.syntax.ArchRuleDefinition.noFields;

import com.tngtech.archunit.core.importer.ImportOption;
import com.tngtech.archunit.junit.AnalyzeClasses;
import com.tngtech.archunit.junit.ArchTest;
import com.tngtech.archunit.lang.ArchRule;

/** What LayerRulesTest cannot say about Spring. Rename the package and the analysed root. */
@AnalyzeClasses(packages = "com.example.app", importOptions = ImportOption.DoNotIncludeTests.class)
final class SpringRulesTest {

  /** Rule 1: the constructor states every dependency; settings arrive as one record. */
  @ArchTest
  static final ArchRule noFieldInjection =
      noFields()
          .should()
          .beAnnotatedWith("org.springframework.beans.factory.annotation.Autowired")
          .orShould()
          .beAnnotatedWith("org.springframework.beans.factory.annotation.Value")
          .orShould()
          .beAnnotatedWith("jakarta.annotation.Resource")
          .orShould()
          .beAnnotatedWith("jakarta.inject.Inject")
          .allowEmptyShould(true);

  /** Rule 29: a client made by hand skips the timeouts that the injected builder carries. */
  @ArchTest
  static final ArchRule httpClientsComeFromTheConfiguredBuilder =
      noClasses()
          .should()
          .callMethodWhere(
              target(nameMatching("create|builder"))
                  .and(
                      target(
                          owner(
                              nameMatching(
                                  "org\\.springframework\\.web\\.(client\\.RestClient"
                                      + "|reactive\\.function\\.client\\.WebClient)")))))
          .orShould()
          .dependOnClassesThat()
          .haveFullyQualifiedName("org.springframework.web.client.RestTemplate");

  /** Rule 37: the web stays in api, SQL in infra; composition only wires them. */
  @ArchTest
  static final ArchRule sqlStaysInInfra =
      noClasses()
          .that()
          .resideInAPackage("..api..")
          .should()
          .dependOnClassesThat()
          .resideInAnyPackage("org.springframework.jdbc..", "java.sql..", "javax.sql..")
          .allowEmptyShould(true);
}
