#!/bin/bash
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
  echo "Please run this script as root or with sudo."
  exit 1
fi

# Variables
whoami="${WHO_AM_I:-$(hostname)}"
ip="${IPV4_ADDR:-192.168.1.4/24}"
bw_folder="${BW_FOLDER:-HOME_LAB}"
bw_ssh_entry="${BW_SSH_ENTRY:-${whoami^^}_PRIVATE_SSH_KEY}"

# Install a few stuff, network and SSH configs, user and group
export DEBIAN_FRONTEND=noninteractive
ln -fs /usr/share/zoneinfo/Asia/Ho_Chi_Minh /etc/localtime
apt update && apt install ansible ssh git libnss-mdns avahi-daemon nmap build-essential ufw jq curl wget netplan.io iputils-ping iproute2 net-tools -y
groupadd ansible
useradd -m ansible -g ansible
tee /etc/ssh/sshd_config.d/ansible.conf > /dev/null << 'EOF'
Match User ansible
    PubkeyAuthentication yes
    PasswordAuthentication no
    KbdInteractiveAuthentication no
    ChallengeResponseAuthentication no
EOF
systemctl enable --now ssh
tee /etc/avahi/avahi-daemon.conf > /dev/null << EOF
[server]
host-name=$whoami
domain-name=local
EOF
systemctl enable --now avahi-daemon
ufw allow 5353/udp
iface=$(ip -o -4 route show to default | awk '{print $5}' | head -n1)
if [ -z "$iface" ]; then
  iface=$(ls /sys/class/net | grep -vE '^(lo|docker|veth|br-|virbr)' | head -n1)
fi
if [ -n "$iface" ]; then
  netplan set "ethernets.${iface}.dhcp4=false"
  netplan set "ethernets.${iface}.addresses=[\"$ip\"]"
fi

# Bitwarden installation and login, checks for existing BW entry for SSH key
curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.42.0/install.sh | bash
export NVM_DIR="$HOME/.nvm"
[ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"
nvm install node
nvm alias default node
npm install -g npm@latest
npm install -g @bitwarden/cli
bw login
export BW_SESSION="$(bw unlock --raw)"
bw_folder_id=$(bw list folders --search "$bw_folder" | jq -r '.[] | select(.name == "'"$bw_folder"'") | .id')
if [ -z "$bw_folder_id" ]; then
  bw_folder_id=$(echo "{\"name\":\"$bw_folder\"}" | bw encode | bw create folder | jq -r '.id')
fi
bw_ssh_entry_id=$(bw list items --search "$bw_ssh_entry" --folderid "$bw_folder_id" | jq -r '.[] | select(.name == "'"$bw_ssh_entry"'") | .id')
if [ -n "$bw_ssh_entry_id" ]; then
  exit 0
fi

# If not then create
echo y | -u ansible ssh-keygen -t ed25519 -N "" -f /tmp/id_ed25519
-u ansible mkdir -p ~ansible/.ssh/
-u ansible touch ~ansible/.ssh/authorized_keys
-u ansible tee ~ansible/.ssh/authorized_keys < /tmp/id_ed25519.pub > /dev/null
systemctl reload ssh
jq -n \
  --arg name "$bw_ssh_entry" \
  --arg private_key "$(cat "/tmp/id_ed25519")" \
  --arg folder_id "$bw_folder_id" \
  '{
    type: 5,
    name: $name,
    folderId: $folder_id,
    notes: null,
    sshKey: {
      privateKey: $private_key,
      publicKey: "",
      keyFingerprint: ""
    }
  }' | bw encode | bw create item
rm -f /tmp/id_ed25519.pub /tmp/id_ed25519
