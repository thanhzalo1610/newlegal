#!/bin/bash

set -e

echo "=========================================================="
echo "🚀 Legal Integrity Analytics - Clean Ubuntu Deployment"
echo "=========================================================="
echo ""

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

# Check if running as root
if [ "$EUID" -eq 0 ]; then 
    echo -e "${RED}❌ Không chạy script này với sudo/root!${NC}"
    echo "Chạy: bash deploy-ubuntu.sh"
    exit 1
fi

# Configuration
DOMAIN="phanmembmf.com"
EMAIL="admin@${DOMAIN}"
APP_DIR="/var/www/legalv1"
APP_USER="ubuntu"

echo -e "${YELLOW}📋 Cấu hình:${NC}"
echo "   Domain: ${DOMAIN}"
echo "   App Directory: ${APP_DIR}"
echo ""
echo -e "${RED}⚠️  CẢNH BÁO: Script này sẽ XÓA tất cả cài đặt cũ!${NC}"
read -p "Bạn có chắc chắn muốn tiếp tục? (yes/no): " confirm
if [ "$confirm" != "yes" ]; then
    echo "Đã hủy."
    exit 0
fi

echo ""
echo -e "${GREEN}[1/12] Dọn dẹp cài đặt cũ...${NC}"

# Stop và xóa services cũ
sudo systemctl stop legalapp 2>/dev/null || true
sudo systemctl disable legalapp 2>/dev/null || true
sudo rm -f /etc/systemd/system/legalapp.service
sudo systemctl daemon-reload

# Stop Nginx
sudo systemctl stop nginx 2>/dev/null || true

# Xóa Nginx configs cũ
sudo rm -f /etc/nginx/sites-enabled/*
sudo rm -f /etc/nginx/sites-available/legalapp*
sudo rm -f /etc/nginx/sites-available/default

# Xóa app directory cũ (nếu tồn tại và khác với thư mục hiện tại)
if [ -d "${APP_DIR}" ]; then
    sudo rm -rf ${APP_DIR}
fi
sudo rm -rf /var/www/legalai /var/www/legalapp

# Xóa Docker nếu có
if command -v docker &> /dev/null; then
    echo -e "${YELLOW}Removing Docker containers...${NC}"
    docker stop $(docker ps -aq) 2>/dev/null || true
    docker rm $(docker ps -aq) 2>/dev/null || true
fi

echo -e "${GREEN}✓ Đã dọn dẹp xong${NC}"

# 2. Update system
echo -e "${GREEN}[2/12] Cập nhật hệ thống...${NC}"
sudo apt update && sudo apt upgrade -y

# 3. Install .NET 8 Runtime
echo -e "${GREEN}[3/12] Cài đặt .NET 8 Runtime...${NC}"
if ! command -v dotnet &> /dev/null; then
    wget https://packages.microsoft.com/config/ubuntu/$(lsb_release -rs)/packages-microsoft-prod.deb -O packages-microsoft-prod.deb
    sudo dpkg -i packages-microsoft-prod.deb
    rm packages-microsoft-prod.deb
    sudo apt update
    sudo apt install -y aspnetcore-runtime-8.0
fi
dotnet --version


# 6. Install Nginx
echo -e "${GREEN}[6/12] Cài đặt Nginx...${NC}"
if ! command -v nginx &> /dev/null; then
    sudo apt install -y nginx
fi

# 7. Install Certbot
echo -e "${GREEN}[7/12] Cài đặt Certbot...${NC}"
if ! command -v certbot &> /dev/null; then
    sudo apt install -y certbot python3-certbot-nginx
fi


# 9. Create app directory and copy files
echo -e "${GREEN}[9/12] Setup application...${NC}"
sudo mkdir -p ${APP_DIR}
sudo cp -r . ${APP_DIR}/
sudo chown -R ${APP_USER}:${APP_USER} ${APP_DIR}

# Create necessary directories
sudo mkdir -p ${APP_DIR}/Data
sudo mkdir -p ${APP_DIR}/secrets
sudo mkdir -p ${APP_DIR}/wwwroot
sudo chown -R ${APP_USER}:${APP_USER} ${APP_DIR}

# Generate JWT keys
if [ ! -f "${APP_DIR}/secrets/jwt_rsa_priv.pem" ]; then
    echo -e "${YELLOW}🔐 Generating JWT RSA keys...${NC}"
    sudo openssl genrsa -out ${APP_DIR}/secrets/jwt_rsa_priv.pem 2048
    sudo openssl rsa -in ${APP_DIR}/secrets/jwt_rsa_priv.pem -pubout -out ${APP_DIR}/secrets/jwt_rsa_pub.pem
    sudo chmod 600 ${APP_DIR}/secrets/jwt_rsa_priv.pem
    sudo chmod 644 ${APP_DIR}/secrets/jwt_rsa_pub.pem
    sudo chown ${APP_USER}:${APP_USER} ${APP_DIR}/secrets/*.pem
    echo -e "${GREEN}✓ JWT keys generated${NC}"
fi

# 10. Create systemd service
echo -e "${GREEN}[10/12] Tạo systemd service...${NC}"
sudo tee /etc/systemd/system/legalapp.service > /dev/null <<EOF
[Unit]
Description=Legal Integrity Analytics Web Application
After=network.target postgresql.service

[Service]
Type=simple
NotifyAccess=all
WorkingDirectory=${APP_DIR}
ExecStart=/usr/bin/dotnet ${APP_DIR}/Cms.Legal.Web.dll
Restart=always
RestartSec=10
KillSignal=SIGINT
SyslogIdentifier=legalapp
User=${APP_USER}
Environment=ASPNETCORE_ENVIRONMENT=Production
Environment=DOTNET_PRINT_TELEMETRY_MESSAGE=false
Environment=ASPNETCORE_URLS=http://localhost:5000

[Install]
WantedBy=multi-user.target
EOF

# Start service
sudo systemctl daemon-reload
sudo systemctl enable legalapp
sudo systemctl start legalapp

# Wait for app to start
echo -e "${YELLOW}Waiting for application to start...${NC}"
sleep 10

# Check if app is running
if curl -s http://localhost:5000 > /dev/null 2>&1; then
    echo -e "${GREEN}✓ Application is running on port 5000${NC}"
else
    echo -e "${YELLOW}⚠ Application may still be starting...${NC}"
fi

# 11. Get SSL certificate
echo -e "${GREEN}[11/12] Lấy SSL certificate...${NC}"

# Create temporary Nginx config for SSL
sudo tee /etc/nginx/sites-available/legalapp-temp > /dev/null <<'EOF'
server {
    listen 80;
    listen [::]:80;
    server_name phanmembmf.com www.phanmembmf.com;
    
    location /.well-known/acme-challenge/ {
        root /var/www/html;
    }
    
    location / {
        return 200 'OK';
        add_header Content-Type text/plain;
    }
}
EOF

sudo ln -sf /etc/nginx/sites-available/legalapp-temp /etc/nginx/sites-enabled/legalapp-temp
sudo nginx -t && sudo systemctl start nginx

# Get SSL certificate
if [ ! -f "/etc/letsencrypt/live/${DOMAIN}/fullchain.pem" ]; then
    echo -e "${YELLOW}Getting SSL certificate from Let's Encrypt...${NC}"
    sudo certbot certonly --nginx \
        --agree-tos \
        --email ${EMAIL} \
        --non-interactive \
        -d ${DOMAIN} \
        -d www.${DOMAIN}
    echo -e "${GREEN}✓ SSL certificate obtained${NC}"
else
    echo -e "${YELLOW}SSL certificate already exists${NC}"
fi

# 12. Configure Nginx with SSL
echo -e "${GREEN}[12/12] Cấu hình Nginx...${NC}"

# Remove temp config
sudo rm -f /etc/nginx/sites-enabled/legalapp-temp

# Create final Nginx config
sudo tee /etc/nginx/sites-available/legalapp > /dev/null <<'NGINXCONF'
# HTTP - Redirect to HTTPS
server {
    listen 80;
    listen [::]:80;
    server_name phanmembmf.com www.phanmembmf.com;
    
    location /.well-known/acme-challenge/ {
        root /var/www/html;
    }
    
    location / {
        return 301 https://$server_name$request_uri;
    }
}

# HTTPS - Main Application
server {
    listen 443 ssl http2;
    listen [::]:443 ssl http2;
    server_name phanmembmf.com www.phanmembmf.com;

    ssl_certificate /etc/letsencrypt/live/phanmembmf.com/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/phanmembmf.com/privkey.pem;
    include /etc/letsencrypt/options-ssl-nginx.conf;
    ssl_dhparam /etc/letsencrypt/ssl-dhparams.pem;

    # Security headers
    add_header Strict-Transport-Security "max-age=31536000; includeSubDomains" always;
    add_header X-Frame-Options "SAMEORIGIN" always;
    add_header X-Content-Type-Options "nosniff" always;
    add_header X-XSS-Protection "1; mode=block" always;

    client_max_body_size 100M;

    location / {
        proxy_pass http://localhost:5000;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection keep-alive;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_cache_bypass $http_upgrade;
        proxy_buffering off;
        proxy_read_timeout 300s;
        proxy_connect_timeout 75s;
    }
}

# Block ALL access by IP or unknown domains
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    listen 443 ssl http2 default_server;
    listen [::]:443 ssl http2 default_server;
    server_name _;
    
    ssl_certificate /etc/letsencrypt/live/phanmembmf.com/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/phanmembmf.com/privkey.pem;
    
    return 444;
}
NGINXCONF

# Enable site
sudo ln -sf /etc/nginx/sites-available/legalapp /etc/nginx/sites-enabled/

# Test and reload Nginx
sudo nginx -t
sudo systemctl reload nginx

# Setup auto-renewal for SSL
echo "0 0 * * * root certbot renew --quiet --post-hook 'systemctl reload nginx'" | sudo tee -a /etc/crontab > /dev/null

echo ""
echo "=========================================================="
echo -e "${GREEN}✅ CÀI ĐẶT HOÀN TẤT!${NC}"
echo "=========================================================="
echo ""
echo -e "${GREEN}🌐 Website:${NC} https://${DOMAIN}"
echo ""
echo -e "${YELLOW}📝 Quản lý:${NC}"
echo "   Status:          sudo systemctl status legalapp"
echo "   Logs:            sudo journalctl -u legalapp -f"
echo "   Restart:         sudo systemctl restart legalapp"
echo "   Nginx logs:      sudo tail -f /var/log/nginx/error.log"
echo ""
echo -e "${YELLOW}🔒 Bảo mật:${NC}"
echo "   ✅ Chỉ cho phép: ${DOMAIN}"
echo "   ❌ Chặn: localhost, IP, port trực tiếp"
echo "   🔐 HTTPS bắt buộc"
echo ""
echo -e "${GREEN}🎉 Truy cập: https://${DOMAIN}${NC}"
echo ""
