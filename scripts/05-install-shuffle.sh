#!/bin/bash
# Shuffle 2.3.0 with Docker on Amazon Linux 2023, tuned for 4 GB of memory.
set -euo pipefail
COMPOSE=v5.8.1
COMPOSE_SHA=cf2713394ca63900da5d00e0be12045634cea93a504e1ab2f2ae24eed7f2d359
IP="$(hostname -I | awk '{print $1}')"

dnf install -y docker git openssl
systemctl enable --now docker

plugin=/usr/local/lib/docker/cli-plugins/docker-compose
if [ ! -x "$plugin" ]; then
  mkdir -p "$(dirname "$plugin")"
  curl -fsSL -o /tmp/docker-compose "https://github.com/docker/compose/releases/download/$COMPOSE/docker-compose-linux-x86_64"
  echo "$COMPOSE_SHA  /tmp/docker-compose" | sha256sum -c -
  install -m 755 /tmp/docker-compose "$plugin"
fi

echo 'vm.max_map_count=262144' > /etc/sysctl.d/90-shuffle.conf
sysctl -q -p /etc/sysctl.d/90-shuffle.conf

[ -d /opt/shuffle ] || git -c advice.detachedHead=false clone -q --depth 1 -b v2.3.0 https://github.com/Shuffle/Shuffle /opt/shuffle
cd /opt/shuffle

if [ ! -f .lab-configured ]; then
  chmod 600 .env
  setting() { sed -i "/^$1=/d" .env; printf '%s=%s\n' "$1" "$2" >> .env; }
  setting SHUFFLE_OPENSEARCH_PASSWORD "Lab-$(openssl rand -hex 16)-A1"
  setting SHUFFLE_ENCRYPTION_MODIFIER "$(openssl rand -hex 32)"
  setting OUTER_HOSTNAME "$IP"
  setting SHUFFLE_APP_REPLICAS 1
  setting DB_LOCATION /opt/shuffle/shuffle-database
  setting TZ UTC
  # Administrator account, created by Shuffle on its first start.
  setting SHUFFLE_DEFAULT_USERNAME admin
  setting SHUFFLE_DEFAULT_PASSWORD "$(openssl rand -hex 12)"
  setting SHUFFLE_DEFAULT_APIKEY "$(cat /proc/sys/kernel/random/uuid)"
  touch .lab-configured
fi

# The original file reserves 3 GB for OpenSearch: too much for a machine with 4 GB.
cat > docker-compose.override.yml <<'CONF'
services:
  shuffle-security:
    profiles: ["unused"]
  frontend:
    image: ghcr.io/shuffle/shuffle-frontend:2.3.0
  backend:
    image: ghcr.io/shuffle/shuffle-backend:2.3.0
  orborus:
    image: ghcr.io/shuffle/shuffle-orborus:2.3.0
    environment:
      - SHUFFLE_WORKER_IMAGE=ghcr.io/shuffle/shuffle-worker:2.3.0
  opensearch:
    environment:
      - "OPENSEARCH_JAVA_OPTS=-Xms1024m -Xmx1024m"
    ports: !reset []
CONF

mkdir -p shuffle-database shuffle-apps shuffle-files
chown -R 1000:1000 shuffle-database
docker compose up -d

echo "Waiting for the interface (up to 5 minutes)..."
ready=no
for _ in $(seq 1 30); do
  if curl -fs -o /dev/null -m 5 http://localhost:3001; then ready=yes; break; fi
  sleep 10
done
docker compose ps --format 'table {{.Name}}\t{{.Status}}'
free -m | awk '/^Mem:/{print "Available memory: " $7 " MB"}'
[ "$ready" = yes ] || { echo "The interface does not answer yet."; exit 1; }
echo "Shuffle is answering."
