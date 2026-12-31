#!/bin/sh
set -eu

# Generate SSH host keys on first start.
ssh-keygen -A >/dev/null 2>&1 || true

# Ensure the home directory is usable (e.g. when a volume is mounted).
mkdir -p /home/ubuntu /run/sshd
chown ubuntu:ubuntu /home/ubuntu
chmod 750 /home/ubuntu

# Set root and ubuntu passwords from the environment.
# ROOT_PASSWORD defaults to SSH_PASSWORD when not set separately.
# Never hardcode a real password in this repository.
if [ -n "${SSH_PASSWORD:-}" ]; then
  echo "ubuntu:${SSH_PASSWORD}" | chpasswd
  echo "root:${ROOT_PASSWORD:-$SSH_PASSWORD}" | chpasswd
else
  echo "WARNING: SSH_PASSWORD is not set; password login will not work." >&2
  echo "Set SSH_PASSWORD in .env (see .env.example) and restart." >&2
fi

# Optional: install a public key for key-based login (root + ubuntu).
if [ -n "${SSH_PUBLIC_KEY:-}" ]; then
  mkdir -p /home/ubuntu/.ssh /root/.ssh
  printf '%s\n' "$SSH_PUBLIC_KEY" > /home/ubuntu/.ssh/authorized_keys
  printf '%s\n' "$SSH_PUBLIC_KEY" > /root/.ssh/authorized_keys
  chmod 700 /home/ubuntu/.ssh /root/.ssh
  chmod 600 /home/ubuntu/.ssh/authorized_keys /root/.ssh/authorized_keys
  chown -R ubuntu:ubuntu /home/ubuntu/.ssh
  chown -R root:root /root/.ssh
fi

exec /usr/sbin/sshd -D -e
