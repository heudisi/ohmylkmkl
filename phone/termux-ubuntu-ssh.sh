#!/data/data/com.termux/files/usr/bin/bash
# Run Ubuntu + OpenSSH (root login) directly on an Android phone via
# Termux + proot-distro. Inside proot you are uid 0 (fake root);
# this does not need the phone itself to be rooted.
set -eu

echo "== 1/4 Installing proot-distro in Termux =="
pkg update -y
pkg install -y proot-distro

echo "== 2/4 Installing Ubuntu (skip if already installed) =="
proot-distro install ubuntu || true

echo "== 3/4 Setting root password =="
read -r -s -p "Set a strong root password for SSH: " ROOT_PASS
echo
if [ -z "$ROOT_PASS" ]; then
  echo "Password must not be empty." >&2
  exit 1
fi

echo "== 4/4 Installing and starting OpenSSH inside Ubuntu =="
ROOT_PASS="$ROOT_PASS" proot-distro login ubuntu -- bash -lc '
set -eu
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends openssh-server sudo ca-certificates curl git vim
echo "root:$ROOT_PASS" | chpasswd
mkdir -p /run/sshd /root/.ssh
chmod 700 /root/.ssh
ssh-keygen -A
cat > /etc/ssh/sshd_config.d/99-root-ssh.conf <<EOF
Port 2222
PermitRootLogin yes
PasswordAuthentication yes
PubkeyAuthentication yes
AllowUsers root
EOF
# Stop any previous sshd, then start a fresh one.
/usr/sbin/sshd -t
pkill sshd || true
/usr/sbin/sshd
echo
echo "Ubuntu SSH is running."
grep PRETTY_NAME /etc/os-release || true
id
'

echo
echo "Connect from your terminal app:"
echo "  Host: 127.0.0.1"
echo "  Port: 2222"
echo "  User: root"
echo "  Password: the one you just set"
echo
echo "Keep Termux running in the background, or SSH will stop."
echo "To restart SSH later, run this script again."
