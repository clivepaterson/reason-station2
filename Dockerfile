# syntax=docker/dockerfile:1

FROM --platform=$BUILDPLATFORM maven:3.10.2-eclipse-temurin-27@sha256:27c36fb228e89fe27f40eec007c1031592ec584bc7fb4f13b8d4b74b5651eb20 AS build
WORKDIR /workspace

COPY pom.xml .
RUN mvn -B -ntp dependency:go-offline
COPY src src
RUN mvn -B -ntp package

FROM eclipse-temurin:27.0.1.1_4-jre-alpine@sha256:51f686a5322c0b762dff27e8e94b4b6582d7e71321d3a23b1f3c53b4078aabc5

RUN apk add --no-cache ffmpeg \
    && addgroup -S -g 10001 reasonstation \
    && adduser -S -D -H -u 10001 -G reasonstation reasonstation

WORKDIR /app
COPY --from=build --chown=10001:10001 /workspace/target/reasonstation-1.0-SNAPSHOT.jar app.jar

ENV JAVA_TOOL_OPTIONS="-XX:InitialRAMPercentage=25.0 -XX:MaxRAMPercentage=75.0 -XX:+ExitOnOutOfMemoryError"

USER 10001:10001
EXPOSE 8080
STOPSIGNAL SIGTERM
HEALTHCHECK --interval=30s --timeout=5s --start-period=60s --retries=3 \
    CMD wget -q -T 5 -O /dev/null http://127.0.0.1:8080/actuator/health/liveness || exit 1

ENTRYPOINT ["java", "-jar", "/app/app.jar"]
