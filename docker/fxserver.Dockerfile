# FiveM (FXServer) image for Kubernetes. Downloads the FiveM Linux artifacts and
# adds an entrypoint that boots either directly from server.cfg (default) or into
# the txAdmin web panel. Set FXSERVER_VERSION to a build from the artifacts list:
#   https://runtime.fivem.net/artifacts/fivem/build_proot_linux/master/
FROM debian:bookworm-slim

ARG FXSERVER_VERSION
RUN test -n "$FXSERVER_VERSION" || { \
      echo "ERROR: FXSERVER_VERSION build-arg is required (FiveM Linux artifacts build number)."; \
      echo "See https://runtime.fivem.net/artifacts/fivem/build_proot_linux/master/"; \
      exit 1; \
    }

RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl xz-utils git tini \
 && rm -rf /var/lib/apt/lists/*

# Download + extract the server artifacts.
WORKDIR /opt/cfx-server
RUN curl -fSL "https://runtime.fivem.net/artifacts/fivem/build_proot_linux/master/${FXSERVER_VERSION}/fx.tar.xz" -o /tmp/fx.tar.xz \
 && tar -xJf /tmp/fx.tar.xz -C /opt/cfx-server \
 && rm /tmp/fx.tar.xz

# Skeleton seeded into a fresh data volume by the entrypoint (only when empty, so
# it never clobbers existing data). The image ships NO resources — you bring them
# (bake under docker/server-data-skel/resources/, git-sync, or copy in).
COPY docker/server-data-skel/ /opt/fivem-skel/

COPY docker/entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

# server.cfg + resources/ live here (a PersistentVolume in k8s).
WORKDIR /server-data
EXPOSE 30120/tcp
EXPOSE 30120/udp
EXPOSE 40120/tcp

# tini reaps the proot child processes cleanly on pod termination.
ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/entrypoint.sh"]
