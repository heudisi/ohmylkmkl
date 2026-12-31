#!/bin/sh
set -eu

# Generate SSH host keys on first start.
ssh-keygen -A >/dev/null 2>&1 || true

# Ensure the home directory is usable (e.g. when a volume is mounted).
mkdir -p /home/ubuntu /run/sshd
chown ubuntu:ubuntu /home/ubuntu
chmod 750 /home/ubuntu

# Set the ubuntu user's password from the environment.
# Never hardcode a real password in this repository.
if [ -n "${SSH_PASSWORD:-}" ]; then
  echo "ubuntu:${SSH_PASSWORD}" | chpasswd
else
  echo "WARNING: SSH_PASSWORD is not set; password login will not work." >&2
  echo "Set SSH_PASSWORD in .env (see .env.example) and restart." >&2
fi

# Optional: install a public key for key-based login.
if [ -n "${SSH_PUBLIC_KEY:-}" ]; then
  mkdir -p /home/ubuntu/.ssh
  printf '%s\n' "$SSH_PUBLIC_KEY" > /home/ubuntu/.ssh/authorized_keys
  chmod 700 /home/ubuntu/.ssh
  chmod 600 /home/ubuntu/.ssh/authorized_keys
  chown -R ubuntu:ubuntu /home/ubuntu/.ssh
fi

exec /usr/sbin/sshd -D -e
