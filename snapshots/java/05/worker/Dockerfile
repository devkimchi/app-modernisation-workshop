# syntax=docker/dockerfile:1
# Build context: java/ root (parent pom required). Official Eclipse Temurin JDK 25 (GA).
# Run the Maven build on the host architecture ($BUILDPLATFORM) to produce a platform-independent JAR cleanly on ARM64 and AMD64 hosts.
FROM --platform=$BUILDPLATFORM eclipse-temurin:25-jdk AS build
WORKDIR /src
COPY .mvn .mvn
COPY mvnw pom.xml ./
COPY web/pom.xml web/pom.xml
COPY worker/pom.xml worker/pom.xml
COPY web/src web/src
COPY worker/src worker/src
RUN chmod +x mvnw && ./mvnw -B -q -pl worker -am package -DskipTests \
 && cp worker/target/assets-manager-worker-*-SNAPSHOT.jar /tmp/app.jar

FROM eclipse-temurin:25-jre AS runtime
RUN groupadd --system --gid 10001 app && useradd --system --uid 10001 --gid app --no-create-home app
WORKDIR /app
COPY --from=build --chown=10001:10001 /tmp/app.jar app.jar
USER 10001:10001
ENV JAVA_TOOL_OPTIONS="-XX:MaxRAMPercentage=75"
# Worker is a headless Service Bus consumer (no HTTP port); health = JVM process alive
HEALTHCHECK --interval=30s --timeout=3s --start-period=60s --retries=3 \
  CMD pgrep -f app.jar >/dev/null || exit 1
ENTRYPOINT ["java","-jar","/app/app.jar"]
