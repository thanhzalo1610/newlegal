#!/bin/bash

# Script để xóa sạch mọi thứ cũ trước khi deploy mới

echo "🗑️  Cleaning up old installation..."

# Stop services
sudo systemctl stop legalapp 2>/dev/null || true
sudo systemctl disable legalapp 2>/dev/null || true
sudo systemctl stop nginx 2>/dev/null || true

# Remove service files
sudo rm -f /etc/systemd/system/legalapp.service
sudo systemctl daemon-reload

# Remove Nginx configs
sudo rm -f /etc/nginx/sites-enabled/*
sudo rm -f /etc/nginx/sites-available/legalapp*
sudo rm -f /etc/nginx/sites-available/default

# Remove app directories (old and new)
sudo rm -rf /var/www/legalapp /var/www/legalv1 /var/www/legalai

# Remove Docker if exists
if command -v docker &> /dev/null; then
    echo "Removing Docker containers..."
    docker stop $(docker ps -aq) 2>/dev/null || true
    docker rm $(docker ps -aq) 2>/dev/null || true
    docker-compose down 2>/dev/null || true
fi

echo "✅ Cleanup completed!"
echo "Now run: bash deploy-ubuntu.sh"
