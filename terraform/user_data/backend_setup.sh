#!/bin/bash
# Backend server bootstrap: installs Docker, Docker Compose v2 and git.
# Runs once on first boot via EC2 user data. Log: /var/log/user-data.log
set -euxo pipefail
exec > >(tee /var/log/user-data.log) 2>&1

yum update -y

# Install Docker and git
amazon-linux-extras install docker -y
yum install -y git

# Start Docker now and on every boot
systemctl enable --now docker

# Let ec2-user run docker without sudo
usermod -aG docker ec2-user

# Install the Docker Compose v2 plugin (system-wide)
COMPOSE_VERSION="v2.29.7"
mkdir -p /usr/local/lib/docker/cli-plugins
curl -fsSL "https://github.com/docker/compose/releases/download/${COMPOSE_VERSION}/docker-compose-linux-x86_64" \
  -o /usr/local/lib/docker/cli-plugins/docker-compose
chmod +x /usr/local/lib/docker/cli-plugins/docker-compose

# Install Buildx (docker compose build needs buildx >= 0.17)
BUILDX_VERSION="v0.19.3"
curl -fsSL "https://github.com/docker/buildx/releases/download/${BUILDX_VERSION}/buildx-${BUILDX_VERSION}.linux-amd64" \
  -o /usr/local/lib/docker/cli-plugins/docker-buildx
chmod +x /usr/local/lib/docker/cli-plugins/docker-buildx

# Verify
docker --version
docker compose version
docker buildx version
echo "Backend setup complete"
