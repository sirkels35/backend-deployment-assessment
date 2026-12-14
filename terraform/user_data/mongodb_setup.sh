#!/bin/bash
# MongoDB server bootstrap: installs and starts MongoDB 7.0 Community.
# Runs once on first boot via EC2 user data. Log: /var/log/user-data.log
set -euxo pipefail
exec > >(tee /var/log/user-data.log) 2>&1

yum update -y

# Add the official MongoDB 7.0 repository for Amazon Linux 2
cat > /etc/yum.repos.d/mongodb-org-7.0.repo <<'REPO'
[mongodb-org-7.0]
name=MongoDB Repository
baseurl=https://repo.mongodb.org/yum/amazon/2/mongodb-org/7.0/x86_64/
gpgcheck=1
enabled=1
gpgkey=https://pgp.mongodb.com/server-7.0.asc
REPO

# Install MongoDB
yum install -y mongodb-org

# Listen on all interfaces so the backend can connect.
# Access is still restricted to the backend security group on port 27017.
sed -i 's/^\(\s*bindIp:\).*/\1 0.0.0.0/' /etc/mongod.conf

# Start MongoDB now and on every boot
systemctl enable --now mongod

# Verify
systemctl is-active mongod
echo "MongoDB setup complete"
