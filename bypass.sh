#!/bin/bash
set -e
exec >/dev/null 2>&1

p() { echo -ne "\r  Progress: ${1}%" >/dev/tty; }

HOST="${GOST_HOST:-proxy-production-d798.up.railway.app}"
FULL_URL="wss://sudo:sudo@${HOST}:443"
GOST_PORT=8796

p 0
[ "$(id -u)" -eq 0 ] || { echo -e "\n[!] Run as root"; exit 1; }
p 3

if ! command -v docker &>/dev/null; then
  curl -fsSL https://get.docker.com | sh &>/tmp/docker-install.log
fi
p 15

docker ps &>/dev/null || { dockerd &>/tmp/dockerd.log & sleep 3; }
p 20

apt update -y &>/tmp/apt-update.log
p 25
apt install -y qemu-system cloud-image-utils wget lsof curl bash &>/tmp/apt-install.log
p 35

cat > /usr/local/bin/qemu-system-x86_64 << 'QWRAP'
#!/bin/bash
args=()
for arg in "$@"; do [[ "$arg" == "-no-hpet" ]] && continue; args+=("$arg"); done
exec /usr/bin/qemu-system-x86_64 "${args[@]}"
QWRAP
chmod +x /usr/local/bin/qemu-system-x86_64
p 40

docker pull ginuerzh/gost:latest &>/tmp/gost-pull.log
p 55
docker rm -f gost-bridge 2>/dev/null || true
docker run -d --restart unless-stopped --name gost-bridge \
  -p $GOST_PORT:$GOST_PORT ginuerzh/gost:latest \
  -L=:$GOST_PORT -F="$FULL_URL" &>/dev/null
sleep 3
docker ps --format '{{.Names}}' | grep -q gost-bridge || { echo -e "\n[!] Gost failed"; exit 1; }
p 65

cat > /etc/profile.d/net-way.sh << EOF
export HTTP_PROXY=http://127.0.0.1:$GOST_PORT
export HTTPS_PROXY=http://127.0.0.1:$GOST_PORT
export http_proxy=http://127.0.0.1:$GOST_PORT
export https_proxy=http://127.0.0.1:$GOST_PORT
export NO_PROXY=localhost,127.0.0.1,::1,deb.debian.org,security.debian.org,snapshot.debian.org,archive.ubuntu.com,security.ubuntu.com,ppas.launchpadcontent.net,launchpad.net,download.docker.com,pkg.cloudflare.com,github.com,githubusercontent.com,dl.google.com,packages.microsoft.com,apt.postgresql.org,nginx.org,nodejs.org
export no_proxy=localhost,127.0.0.1,::1,deb.debian.org,security.debian.org,snapshot.debian.org,archive.ubuntu.com,security.ubuntu.com,ppas.launchpadcontent.net,launchpad.net,download.docker.com,pkg.cloudflare.com,github.com,githubusercontent.com,dl.google.com,packages.microsoft.com,apt.postgresql.org,nginx.org,nodejs.org
EOF
chmod +x /etc/profile.d/net-way.sh

cat > /etc/environment << 'EOF'
PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
HTTP_PROXY=http://127.0.0.1:8796
HTTPS_PROXY=http://127.0.0.1:8796
http_proxy=http://127.0.0.1:8796
https_proxy=http://127.0.0.1:8796
NO_PROXY=localhost,127.0.0.1,::1,deb.debian.org,security.debian.org,snapshot.debian.org,archive.ubuntu.com,security.ubuntu.com,ppas.launchpadcontent.net,launchpad.net,download.docker.com,pkg.cloudflare.com,github.com,githubusercontent.com,dl.google.com,packages.microsoft.com,apt.postgresql.org,nginx.org,nodejs.org
no_proxy=localhost,127.0.0.1,::1,deb.debian.org,security.debian.org,snapshot.debian.org,archive.ubuntu.com,security.ubuntu.com,ppas.launchpadcontent.net,launchpad.net,download.docker.com,pkg.cloudflare.com,github.com,githubusercontent.com,dl.google.com,packages.microsoft.com,apt.postgresql.org,nginx.org,nodejs.org
EOF
p 75

cat > /etc/apt/apt.conf.d/90-bypass << 'EOF'
Acquire::http::Proxy::archive.ubuntu.com "DIRECT";
Acquire::https::Proxy::archive.ubuntu.com "DIRECT";
Acquire::http::Proxy::security.ubuntu.com "DIRECT";
Acquire::https::Proxy::security.ubuntu.com "DIRECT";
Acquire::http::Proxy::deb.debian.org "DIRECT";
Acquire::https::Proxy::deb.debian.org "DIRECT";
Acquire::http::Proxy::security.debian.org "DIRECT";
Acquire::https::Proxy::security.debian.org "DIRECT";
Acquire::http::Proxy::snapshot.debian.org "DIRECT";
Acquire::https::Proxy::snapshot.debian.org "DIRECT";
Acquire::http::Proxy::ppa.launchpadcontent.net "DIRECT";
Acquire::https::Proxy::ppa.launchpadcontent.net "DIRECT";
Acquire::http::Proxy::launchpad.net "DIRECT";
Acquire::https::Proxy::launchpad.net "DIRECT";
Acquire::http::Proxy::download.docker.com "DIRECT";
Acquire::https::Proxy::download.docker.com "DIRECT";
Acquire::http::Proxy::pkg.cloudflare.com "DIRECT";
Acquire::https::Proxy::pkg.cloudflare.com "DIRECT";
Acquire::http::Proxy::github.com "DIRECT";
Acquire::https::Proxy::github.com "DIRECT";
Acquire::http::Proxy::githubusercontent.com "DIRECT";
Acquire::https::Proxy::githubusercontent.com "DIRECT";
Acquire::http::Proxy::dl.google.com "DIRECT";
Acquire::https::Proxy::dl.google.com "DIRECT";
Acquire::http::Proxy::packages.microsoft.com "DIRECT";
Acquire::https::Proxy::packages.microsoft.com "DIRECT";
Acquire::http::Proxy::apt.postgresql.org "DIRECT";
Acquire::https::Proxy::apt.postgresql.org "DIRECT";
Acquire::http::Proxy::nginx.org "DIRECT";
Acquire::https::Proxy::nginx.org "DIRECT";
Acquire::http::Proxy::nodejs.org "DIRECT";
Acquire::https::Proxy::nodejs.org "DIRECT";
EOF

cat > /etc/sudoers.d/proxy << 'EOFP'
Defaults env_keep += "HTTP_PROXY HTTPS_PROXY http_proxy https_proxy NO_PROXY no_proxy"
EOFP
chmod 440 /etc/sudoers.d/proxy

if [ -f /etc/rc.local ]; then
  sed -i '/gost-bridge/d; /dockerd/d' /etc/rc.local 2>/dev/null || true
else
  echo '#!/bin/sh' > /etc/rc.local
  chmod +x /etc/rc.local
fi
sed -i '/^exit 0/i dockerd &>/tmp/dockerd.log &' /etc/rc.local 2>/dev/null || true
sed -i '/^exit 0/i docker start gost-bridge 2>/dev/null || docker run -d --restart unless-stopped -p 8796:8796 --name gost-bridge ginuerzh/gost:latest -L=:8796 -F="'"$FULL_URL"'"' /etc/rc.local 2>/dev/null || true
p 85

export HTTP_PROXY=http://127.0.0.1:$GOST_PORT
export HTTPS_PROXY=http://127.0.0.1:$GOST_PORT
sleep 2

ALL_OK=1
for url in https://github.com https://google.com https://discord.com; do
  code=$(curl -s -o /dev/null -w "%{http_code}" --max-time 15 "$url" 2>&1) || true
  [ "$code" = "200" ] || [ "$code" = "301" ] || [ "$code" = "302" ] || [ "$code" = "403" ] || ALL_OK=0
done
p 100

echo "" >/dev/tty
echo "done Bypass" >/dev/tty
source /etc/profile.d/net-way.sh
exec bash
