# Tier 1 test rig: Arch container + shim `omarchy` CLI. No real secrets, no systemd.
FROM archlinux:latest
RUN pacman -Syu --noconfirm --needed base-devel git stow sudo curl openssh which procps-ng uv nodejs npm docker docker-compose \
 && pacman -Scc --noconfirm >/dev/null \
 && useradd -m -s /bin/bash tester \
 && echo 'tester ALL=(ALL) NOPASSWD: ALL' >/etc/sudoers.d/tester
COPY shim/omarchy /usr/local/bin/omarchy
COPY shim/omarchy-stub /usr/local/bin/omarchy-default-terminal
COPY shim/omarchy-stub /usr/local/bin/omarchy-state
COPY entrypoint.sh /usr/local/bin/vm-entrypoint
RUN chmod +x /usr/local/bin/omarchy /usr/local/bin/omarchy-default-terminal /usr/local/bin/omarchy-state /usr/local/bin/vm-entrypoint
USER tester
ENV HOME=/home/tester USER=tester PATH=/home/tester/.local/bin:/usr/local/bin:/usr/bin:/bin
WORKDIR /home/tester
ENTRYPOINT ["/usr/local/bin/vm-entrypoint"]
