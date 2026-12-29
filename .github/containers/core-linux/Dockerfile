FROM ubuntu:26.04

ARG TARGETARCH
ARG ODIN=dev-2026-11
ARG ODIN_SHA256_AMD64=65c9f6e97d6f8a30930e151f270ce5aeaa98fe8b2ba49fe067394e2af04f7618
ARG ODIN_SHA256_ARM64=5bdba22447ea46a99765235e401c2ad83930f967f987aab1531ed76c3aa7ea3b

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        ca-certificates clang curl \
        libcairo2-dev libfontconfig-dev libfreetype-dev libfribidi-dev \
        libegl-dev libgles-dev libharfbuzz-dev libthai-dev libunibreak-dev \
        libegl-mesa0 libgl1-mesa-dri pkg-config \
        fonts-dejavu-core fonts-noto-cjk fonts-noto-color-emoji fonts-noto-core fonts-noto-mono \
    && rm -rf /var/lib/apt/lists/*

RUN case "$TARGETARCH" in \
        amd64) SHA256="$ODIN_SHA256_AMD64" ;; \
        arm64) SHA256="$ODIN_SHA256_ARM64" ;; \
        *) echo "no Odin for $TARGETARCH" >&2; exit 1 ;; \
    esac \
    && curl -fsSL -o /tmp/odin.tar.gz "https://github.com/odin-lang/Odin/releases/download/$ODIN/odin-linux-$TARGETARCH-$ODIN.tar.gz" \
    && echo "$SHA256  /tmp/odin.tar.gz" | sha256sum -c \
    && mkdir /opt/odin \
    && tar -xzf /tmp/odin.tar.gz -C /opt/odin --strip-components=1 \
    && rm /tmp/odin.tar.gz

ENV PATH=/opt/odin:$PATH
