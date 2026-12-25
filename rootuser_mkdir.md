sudo mkdir /home/mosgarage
sudo chown mosgarage:mosgarage /home/u
sudo chown mosgarage:mosgarage /home/mosgarage

sudo addmosgarage --system --disabled-password --gecos '' --shell /bin/bash --home /home/mosgarage mosgarage

sudo mkdir /home/mosgarage
sudo cp -r /etc/skel/. /home/mosgarage/
sudo chown -R mosgarage:mosgarage /home/mosgarage

sudo -u mosgarage ssh-keygen -t rsa -b 4096 -C "<mosgarage@github.com>" -f /home/mosgarage/.ssh/id_ed25519

sudo -u mosgarage mkdir -p /home/mosgarage/.ssh
sudo -u mosgarage chmod 700 /home/mosgarage/.ssh
sudo -u mosgarage cp ~/.ssh/public_key.pub /home/mosgarage/.ssh/authorized_keys
sudo -u mosgarage chmod 600 /home/mosgarage/.ssh/authorized_keys
sudo -u mosgarage chown mosgarage:mosgarage /home/mosgarage/.ssh/authorized_keys

for ext in \
ms-vscode-remote.vscode-remote-extensionpack \
ms-vscode-remote.remote-containers; do
code-insiders --install-extension "$ext"
done

configure a linux compatible powershell/windows dev environment and this proposed alias script to open same directory

netsh interface ip set address name="Ethernet" static 192.168.1.10 255.255.255.0 192.168.1.1

netsh interface ip set dns name="Ethernet" static 8.8.8.8 netsh interface ip set address name="Ethernet" static 192.168.1.10 255.255.255.0 192.168.1.1

npm install -g @devcontainers/cli
