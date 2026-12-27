FROM ubuntu:latest

ENV DEBIAN_FRONTEND=noninteractive
ENV container=docker

RUN apt-get update && apt-get install -y \
    systemd \
    systemd-sysv \
    dbus-daemon \
    iputils-ping \
    iproute2 \
    net-tools \
    nmap \
    sudo \
    util-linux \
    gosu \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/*

RUN systemctl mask \
    dev-hugepages.mount \
    sys-fs-fuse-connections.mount \
    sys-kernel-config.mount \
    sys-kernel-debug.mount \
    sys-kernel-tracing.mount \
    systemd-remount-fs.service \
    getty@tty1.service \
    systemd-logind.service \
    systemd-logind-varlink.socket \
    systemd-logind-metrics.socket

STOPSIGNAL SIGRTMIN+3
CMD ["/sbin/init"]