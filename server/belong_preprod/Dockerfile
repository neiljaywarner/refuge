FROM dart:3.13.5 AS build

WORKDIR /app
COPY pubspec.yaml pubspec.lock ./
RUN dart pub get

COPY bin/ bin/
COPY lib/ lib/
COPY config/ config/
COPY migrations/ migrations/
RUN rm -f config/passwords.yaml
RUN dart build cli --target bin/main.dart --output build
RUN mv build/bundle/bin/main build/bundle/bin/server
RUN mkdir -p config lib/src/generated migrations

FROM alpine:3.21
RUN apk add --no-cache wget ca-certificates
WORKDIR /app

ENV runmode=production
ENV serverid=default
ENV logging=normal
ENV role=monolith

COPY --from=build /runtime/ /
COPY --from=build /app/build/bundle/ ./
COPY --from=build /app/config/ config/
COPY --from=build /app/migrations/ migrations/

EXPOSE 8080 8081 8082

ENTRYPOINT ["./bin/server", "--mode=production", "--role=monolith"]
