# ---------------------------------------------------------------------------
# AIStudioToAPI — production image for Diploi
#
# This is a thin layer over the upstream multi-arch image. Everything heavy is
# already inside it and is never re-downloaded here:
#
#   - Node.js 24 runtime and all production npm dependencies
#   - Camoufox 135 (hardened Firefox build) at /app/camoufox-linux/camoufox
#   - Xvfb + x11vnc + websockify for the in-browser VNC login
#   - The pre-built Vue 3 web console (ui/dist)
#
# To move to a newer upstream release, bump UPSTREAM_VERSION and nothing else.
# Available tags: https://github.com/iBUHub/AIStudioToAPI/pkgs/container/aistudio-to-api
# ---------------------------------------------------------------------------
ARG UPSTREAM_VERSION=v1.3.5

FROM ghcr.io/ibuhub/aistudio-to-api:${UPSTREAM_VERSION}

# Set by the Diploi build action to the folder holding this component.
ARG FOLDER=/app

LABEL org.opencontainers.image.title="AIStudioToAPI for Diploi" \
      org.opencontainers.image.source="https://github.com/iBUHub/AIStudioToAPI" \
      org.opencontainers.image.licenses="CC-BY-NC-4.0"

WORKDIR /app

# State directories. Diploi mounts a persistent volume over both of these, but
# creating them here keeps the image runnable standalone (plain docker run).
RUN mkdir -p /app/configs/auth /app/data

ENV NODE_ENV=production \
    PORT=7860 \
    HOST=0.0.0.0 \
    CAMOUFOX_EXECUTABLE_PATH=/app/camoufox-linux/camoufox

EXPOSE 7860

# The REST APIs, the web console and the noVNC websocket are all on this port.
CMD ["node", "main.js"]
