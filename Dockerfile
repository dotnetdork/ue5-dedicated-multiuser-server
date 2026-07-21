FROM debian:trixie-slim

RUN apt-get update && apt-get install -y --no-install-recommends iproute2 \
    && rm -rf /var/lib/apt/lists/*

RUN useradd --create-home --uid 10001 --shell /usr/sbin/nologin mus

WORKDIR /app
COPY --chown=mus:mus Engine /app/Engine
COPY --chown=mus:mus entrypoint.sh /app/entrypoint.sh

# UE's Linux module loader resolves plugin .so files relative to
# Engine/Binaries/Linux, but the build only places them under each
# plugin's own Binaries/Linux directory. Symlinking (rather than
# copying) avoids a duplicate on-disk copy, which causes dlopen to
# load the module twice and crash with "log suppression category
# declared twice" on startup.
RUN find /app/Engine/Plugins -name '*.so' -exec sh -c \
      'ln -sf "$1" "/app/Engine/Binaries/Linux/$(basename "$1")"' _ {} \; \
    && mkdir -p /app/Saved && chown mus:mus /app/Saved \
    && chmod +x /app/entrypoint.sh

USER mus

ENTRYPOINT ["/app/entrypoint.sh"]
CMD []
