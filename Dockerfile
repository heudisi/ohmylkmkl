# Latest Ubuntu (26.10). For the LTS track, change to ubuntu:26.04.
FROM ubuntu:26.10

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      openssh-server sudo ca-certificates curl git vim \
 && rm -rf /var/lib/apt/lists/* \
 && mkdir -p /var/run/sshd \
 && (id ubuntu >/dev/null 2>&1 || useradd -m -s /bin/bash ubuntu) \
 && mkdir -p /home/ubuntu \
 && chown ubuntu:ubuntu /home/ubuntu \
 && usermod -aG sudo ubuntu

# Root full-privilege mode: root and ubuntu can both log in by
# password or key. Use a strong password and do not expose the
# port to untrusted networks.
RUN printf '%s\n' \
      'Port 22' \
      'PermitRootLogin yes' \
      'PasswordAuthentication yes' \
      'PubkeyAuthentication yes' \
      'AllowUsers root ubuntu' \
      > /etc/ssh/sshd_config.d/99-ubuntu-ssh.conf

COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

EXPOSE 22
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
