# Build from the repository root:  docker build -f relay/Dockerfile .
FROM dart:stable AS build
WORKDIR /src
COPY packages/audio_stream packages/audio_stream
COPY relay relay
WORKDIR /src/relay
RUN dart pub get && dart compile exe bin/relay.dart -o /relay

FROM scratch
COPY --from=build /runtime/ /
COPY --from=build /relay /relay
EXPOSE 8000
ENTRYPOINT ["/relay"]
