#!/bin/bash
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
  echo "Please run this script as root or with sudo."
  exit 1
fi

# Variables
whoami="${WHO_AM_I:-$(hostname)}"
ip="${IPV4_ADDR:-192.168.1.4}"
bw_folder="${BW_FOLDER:-HOME_LAB}"
bw_ssh_entry="${BW_SSH_ENTRY:-${whoami^^}_PRIVATE_SSH_KEY}"

# Install a few stuff, network and SSH configs, user and group
export DEBIAN_FRONTEND=noninteractive
ln -fs /usr/share/zoneinfo/Asia/Ho_Chi_Minh /etc/localtime
apt update && apt install -y \
  ansible \
  ssh \
  git \
  libnss-mdns \
  avahi-daemon \
  nmap \
  build-essential \
  ufw \
  jq \
  curl \
  wget \
  netplan.io \
  iputils-ping \
  iproute2 \
  net-tools \
  sudo \
  util-linux \
  gosu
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
  if [[ "$ip" != */* ]]; then
    prefix=$(ip -4 -o addr show dev "$iface" 2>/dev/null | awk '{print $4}' | cut -d/ -f2 | head -n1)
    if [[ -z "$prefix" ]]; then
      prefix=$(ip -4 route show dev "$iface" proto kernel 2>/dev/null | awk '{print $1}' | cut -d/ -f2 | head -n1)
    fi
    ip="${ip}/${prefix:-24}"
  fi
  netplan set "ethernets.${iface}.addresses=[\"$ip\"]"
  netplan try && netplan apply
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
sudo -u ansible mkdir -p ~ansible/.ssh/
sudo -u ansible touch ~ansible/.ssh/authorized_keys
sudo -u ansible tee ~ansible/.ssh/authorized_keys < /tmp/id_ed25519.pub > /dev/null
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

# Begin modification of the internal network
ROUTER_IP="192.168.1.1"
USERNAME=$(bw get username "$ROUTER_IP")
PASSWORD=$(bw get password "$ROUTER_IP")
COOKIE_JAR="/tmp/router_cookies.txt"
NONCE=$(curl -s -k -c "$COOKIE_JAR" "https://$ROUTER_IP/?_type=loginData&_tag=login_token&_=0" | \
        sed -n 's/.*<ajax_response_xml_root>\(.*\)<\/ajax_response_xml_root>.*/\1/p')
if [ -z "$NONCE" ]; then
    exit 1
fi
PASS_HASH=$(echo -n "${PASSWORD}${NONCE}" | sha256sum | awk '{print $1}')
LOGIN_RESPONSE=$(curl -s -k -b "$COOKIE_JAR" -c "$COOKIE_JAR" \
    -X POST "https://$ROUTER_IP/?_type=loginData&_tag=login_entry" \
    -H "Content-Type: application/x-www-form-urlencoded; charset=UTF-8" \
    --data-urlencode "user=$USERNAME" \
    --data-urlencode "password=$PASS_HASH")
SESS_TOKEN=$(echo "$LOGIN_RESPONSE" | sed -n 's/.*"sess_token":"\([^"]*\)".*/\1/p')
if [ -z "$SESS_TOKEN" ]; then
    echo "Error: Login failed. Response: $LOGIN_RESPONSE"
    exit 1
fi
echo "Creating DHCP Binding..."
curl -s -k -b "$COOKIE_JAR" \
    -X POST "https://$ROUTER_IP/?_type=menuData&_tag=Localnet_LanMgrIpv4_DHCPStaticRule_lua.lua" \
    -H "Content-Type: application/x-www-form-urlencoded; charset=UTF-8" \
    -H "X-Requested-With: XMLHttpRequest" \
    -H "Check: $SESS_TOKEN" \
    -H "Referer: https://$ROUTER_IP/" \
    --data-urlencode "IF_ACTION=add" \
    --data-urlencode "Alias=$DEVICE_NAME" \
    --data-urlencode "MACAddress=$MAC_ADDR" \
    --data-urlencode "IPAddress=$IP_ADDR" \
    --data-urlencode "Enable=1"
rm -f "$COOKIE_JAR"
