# JDK 25 / Spring Boot 4.1.2 Upgrade Results

- Command: `source ../scripts/use-java.sh --jdk 25` then `./mvnw -B clean test`; JDK OpenJDK 25.0.5.1 LTS, Maven 3.9.9 wrapper; exit 0 (BUILD SUCCESS)
- Spring Boot 4.1.2 verified on Maven Central (GA; 4.1.3 also exists, 4.1.2 kept per task).

| Module | Baseline (JDK 8) | JDK 25 |
|---|---|---|
| web | 30 | 30 pass |
| worker | 21 | 21 pass |
| Total | 51 | 51, 0 fail/err/skip |

## Changes
- parent pom: Boot 4.1.2, java.version 25, maven-compiler-plugin `annotationProcessorPaths` for Lombok (JDK 23+ disables implicit annotation processing).
- web/worker poms: AWS SDK 2.25.13 -> 2.31.78; web `starter-web` -> `starter-webmvc`; worker `com.fasterxml.jackson.core:jackson-databind` -> `tools.jackson.core:jackson-databind` (Jackson 3).
- javax.persistence/annotation/servlet -> jakarta.*; `Jackson2JsonMessageConverter` -> `JacksonJsonMessageConverter`; `SimpleRabbitListenerContainerFactoryConfigurer` package -> `org.springframework.boot.amqp.autoconfigure`.
- WebMvcConfig: `WebMvcConfigurerAdapter`/`HandlerInterceptorAdapter` -> `WebMvcConfigurer`/`HandlerInterceptor`.
- Removed `spring.jpa.properties.hibernate.dialect` from both application.properties.
- Tests untouched. Not verified: live RabbitMQ/PostgreSQL/S3 runtime (unit tests mock them).
