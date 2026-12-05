# Generator kodu Dart z proto/sztafeta.proto (rozwiązuje brak protoc na Windows).
# protoc_plugin 21.x jest zgodny z pakietem protobuf 3.x (mobile/pubspec.lock: protobuf 3.1.0).
FROM dart:3.9

ARG PROTOC_PLUGIN_VERSION=21.1.2

# Opcjonalne certyfikaty CA (proxy/antywirus przechwytujący TLS) — zob. docker/certs/README.
COPY docker/certs/ /usr/local/share/ca-certificates/extra/
RUN update-ca-certificates

RUN apt-get update \
    && apt-get install -y --no-install-recommends protobuf-compiler \
    && rm -rf /var/lib/apt/lists/* \
    && dart pub global activate protoc_plugin ${PROTOC_PLUGIN_VERSION}

ENV PATH="/root/.pub-cache/bin:${PATH}"
WORKDIR /work

# Repozytorium jest podmontowane w /work; wynik trafia do mobile/lib/gen/.
CMD ["sh", "-c", "protoc --version && mkdir -p mobile/lib/gen && protoc -I proto --dart_out=mobile/lib/gen proto/sztafeta.proto && ls -l mobile/lib/gen"]
