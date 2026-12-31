# Build stage
FROM golang:1.27.5-alpine3.25@sha256:8a75a689dd0c842764e6df05ff6d8a06fd2c2824f3668352f747bef28e6b39fa AS builder
RUN apk add --no-cache git
WORKDIR /app
ENV CGO_ENABLED=0 GOOS=linux
COPY go.mod go.sum ./
RUN go mod download
COPY . .

# Build args for version info (CI/release)
ARG VERSION=dev
ARG COMMIT=unknown
ARG BUILD_DATE
RUN BUILD_DATE=${BUILD_DATE:-$(date +%FT%T%z)} && \
    go build -ldflags "-w -s \
      -X main.Version=${VERSION} \
      -X main.Commit=${COMMIT} \
      -X main.BuildDate=${BUILD_DATE}" \
      -o stargate-suite ./cmd/suite

# Runtime stage
FROM alpine:3.25.1@sha256:deacde40308b959536d03736c06b3d40e090189155a25fe244ec5c606cf9dc2e AS runtime
# curl is used by the container HEALTHCHECK and by compose-level health probes.
# Upgrade the base packages before installing runtime dependencies so a cached
# Alpine point-release layer cannot retain security fixes published after it.
RUN apk upgrade --no-cache && \
    apk add --no-cache ca-certificates curl && \
    addgroup -S stargate-suite && \
    adduser -S -D -H -G stargate-suite stargate-suite
COPY --from=builder --chown=stargate-suite:stargate-suite /app/stargate-suite /bin/stargate-suite
# Config and the canonical compose file are embedded in the binary (go:embed),
# so the runtime image is self-contained and needs no source tree mounted.
EXPOSE 8085
HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
    CMD curl -fsS http://127.0.0.1:8085/healthz >/dev/null || exit 1
USER stargate-suite:stargate-suite
ENTRYPOINT ["/bin/stargate-suite"]
CMD ["serve", "--listen", "0.0.0.0:8085", "--allow-remote"]
