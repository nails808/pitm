#!/usr/bin/env bash
set -euo pipefail
if id pitm &>/dev/null; then
  echo "user pitm exists"
else
  useradd -m -s /bin/bash -G sudo,netdev,adm,dialout,gpio,i2c,spi pitm 2>/dev/null || \
  useradd -m -s /bin/bash -G sudo,netdev,adm pitm
fi
echo 'pitm:Phoenix3398!' | chpasswd
# passwordless sudo — full root without typing sudo password
echo 'pitm ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/010-pitm
chmod 440 /etc/sudoers.d/010-pitm
# optional: allow passwordless root shell via sudo -i
usermod -aG sudo pitm 2>/dev/null || true
