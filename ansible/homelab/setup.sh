#!/bin/bash
# set -e

# Variables
whoami="${WHO_AM_I:-$(hostname)}"
ip="${IPV4_ADDR:-192.168.1.4/24}"
bw_folder="${BW_FOLDER:-HOME_LAB}"
bw_ssh_entry="${BW_SSH_ENTRY:-${whoami^^}_PRIVATE_SSH_KEY}"

# Install a few stuff, network and SSH configs, user and group
sudo apt update && sudo apt install ansible ssh git libnss-mdns avahi-daemon nmap build-essential ufw jq -y
sudo groupadd ansible
sudo useradd -m ansible -g ansible
sudo tee /etc/ssh/sshd_config.d/ansible.conf > /dev/null << 'EOF'
Match User ansible
    PubkeyAuthentication yes
    PasswordAuthentication no
    KbdInteractiveAuthentication no
    ChallengeResponseAuthentication no
EOF
sudo systemctl reload ssh
sudo tee /etc/avahi/avahi-daemon.conf > /dev/null << EOF
[server]
host-name=$whoami
domain-name=local
EOF
sudo systemctl reload avahi-daemon
sudo ufw allow 5353/udp
sudo netplan set ethernets.ens33.dhcp4=false
sudo netplan set ethernets.ens33.addresses='["$ip"]'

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
if [ -z "$folder_id" ]; then
  bw_folder_id=$(echo "{\"name\":\"$bw_folder\"}" | bw encode | bw create folder | jq -r '.id')
fi
bw_ssh_entry_id=$(bw list items --search "$bw_ssh_entry" --folderid "$bw_folder_id" | jq -r '.[] | select(.name == "'"$bw_ssh_entry"'") | .id')
if [ -n "$ssh_entry_id" ]; then
  exit 0
fi

# If not then create
echo y | sudo -u ansible ssh-keygen -t ed25519 -N "" -f /tmp/id_ed25519
sudo -u ansible mkdir -p ~ansible/.ssh/
sudo -u ansible touch ~ansible/.ssh/authorized_keys
sudo -u ansible tee ~ansible/.ssh/authorized_keys < /tmp/id_ed25519.pub > /dev/null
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
sudo rm -f /tmp/id_ed25519.pub /tmp/id_ed25519
sudo systemctl reload ssh
