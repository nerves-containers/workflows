# The Raspberry Pi 4 needs QEMU 9. The 32-bit Raspberry Pi 3 system needs the version in backports.
FROM debian:trixie-slim
ARG TARGETARCH
ARG FWUP_VERSION=1.17.2
RUN echo 'deb http://deb.debian.org/debian trixie-backports main' > /etc/apt/sources.list.d/backports.list \
  && apt-get update \
  && apt-get install -y --no-install-recommends ca-certificates curl device-tree-compiler ovmf python3 unzip \
  && apt-get install -y --no-install-recommends -t trixie-backports qemu-system-arm qemu-system-x86 \
  && cd /tmp \
  && curl -fsSLO "https://github.com/fwup-home/fwup/releases/download/v${FWUP_VERSION}/fwup_${FWUP_VERSION}_${TARGETARCH}.deb" \
  && curl -fsSL "https://github.com/fwup-home/fwup/releases/download/v${FWUP_VERSION}/SHA256SUMS" | grep "fwup_${FWUP_VERSION}_${TARGETARCH}.deb" | sha256sum -c - \
  && apt-get install -y --no-install-recommends "./fwup_${FWUP_VERSION}_${TARGETARCH}.deb" \
  && rm -rf /tmp/* /var/lib/apt/lists/*
COPY run.py /usr/local/bin/run.py
ENTRYPOINT ["python3", "-u", "/usr/local/bin/run.py"]
