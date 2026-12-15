finalStatus: success
successCriteriaStatus: {passBuild: true, generateNewUnitTests: false, passUnitTests: true}
summary: Upgraded to JDK 25 and Spring Boot 4.1.2 (Spring Framework 7, Jakarta, Jackson 3, Hibernate 7). `./mvnw -B clean test` on JDK 25 passes all 51 tests (web 30, worker 21), same as the JDK 8 baseline. Details in upgrade-jdk25-results.md.
