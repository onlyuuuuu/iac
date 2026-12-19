#!/bin/bash
# set -e

sudo apt install ansible ssh git avahi-daemon nmap build-essential -y
sudo sshd -t && (sudo systemctl start ssh || sudo systemctl start sshd)
sudo systemctl enable --now avahi-daemon
sudo ufw allow 5353/udp
sudo netplan set ethernets.ens33.dhcp4=false
sudo netplan set ethernets.ens33.addresses='["192.168.1.4/24"]'
sudo groupadd ansible
sudo useradd -m ansible -g ansible
echo y | sudo -u ansible ssh-keygen -t ed25519 -N "" -f /tmp/id_ed25519_homelab_ansible
sudo -u ansible mkdir -p ~ansible/.ssh/
sudo -u ansible touch ~ansible/.ssh/authorized_keys
sudo -u ansible tee -a ~ansible/.ssh/authorized_keys < /tmp/id_ed25519_homelab_ansible.pub > /dev/null
sudo rm -f /tmp/id_ed25519_homelab_ansible.pub
sudo tee /etc/ssh/sshd_config.d/ansible.conf > /dev/null << 'EOF'
Match User ansible
    PubkeyAuthentication yes
    PasswordAuthentication no
    KbdInteractiveAuthentication no
    ChallengeResponseAuthentication no
EOF
sudo sshd -t && sudo systemctl reload ssh
sudo tee /etc/avahi/avahi-daemon.conf > /dev/null << 'EOF'
[server]
host-name=sauron
domain-name=local
EOF
NVM_LATEST=$(curl -sL https://github.com | grep '"tag_name":' | sed -E 's/.*"([^"]+)".*/\1/')
curl -fsSL "https://githubusercontent.com{NVM_LATEST}/install.sh" | bash
export NVM_DIR="$HOME/.nvm"
[ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"
nvm install node
nvm alias default node
npm install -g npm@latest
npm install -g @bitwarden/cli
bw login
