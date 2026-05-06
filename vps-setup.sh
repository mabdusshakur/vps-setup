#!/bin/bash

# =============================================================================
# VPS FULL STACK SETUP SCRIPT
# Ubuntu 24.04 LTS
# Installs: PHP, Node.js, Python, MySQL, Redis, Nginx, Supervisor,
# PM2, Docker, Netdata, phpMyAdmin, UFW Firewall,
# SSL (Certbot), and optional web-based GUI tools
# =============================================================================

set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

log()    { echo -e "${GREEN}[✔]${NC} $1"; }
warn()   { echo -e "${YELLOW}[!]${NC} $1"; }
info()   { echo -e "${BLUE}[→]${NC} $1"; }
header() { echo -e "\n${CYAN}========== $1 ==========${NC}\n"; }
error()  { echo -e "${RED}[✘]${NC} $1"; exit 1; }

wait_for_apt() {
    info "Waiting for apt/dpkg lock to be released..."
    while fuser /var/lib/dpkg/lock-frontend >/dev/null 2>&1 || \
          fuser /var/lib/dpkg/lock >/dev/null 2>&1 || \
          fuser /var/lib/apt/lists/lock >/dev/null 2>&1 || \
          fuser /var/cache/apt/archives/lock >/dev/null 2>&1; do
        sleep 3
    done
}

apt_fix_if_needed() {
    dpkg --configure -a || true
    apt-get -f install -y || true
}

apt_safe() {
    wait_for_apt
    DEBIAN_FRONTEND=noninteractive apt-get "$@"
}

repo_exists() {
    local needle="$1"
    grep -Rqs "$needle" /etc/apt/sources.list /etc/apt/sources.list.d 2>/dev/null
}

# =============================================================================
# PRE-FLIGHT CHECKS
# =============================================================================

[ "$EUID" -ne 0 ] && error "Please run as root: sudo bash vps-setup.sh"

header "VPS Setup Starting"
info "This will install a full stack server environment."
info "Estimated time: 10-20 minutes depending on VPS speed."
echo ""

systemctl stop unattended-upgrades 2>/dev/null || true
wait_for_apt
apt_fix_if_needed

read -r -p "Enter your domain or server IP (e.g. example.com or 123.123.123.123): " SERVER_DOMAIN
read -r -p "Enter MySQL root password to set: " -s MYSQL_ROOT_PASS; echo
read -r -p "Enter a new sudo username to create (leave blank to skip): " NEW_USER
if [ -n "$NEW_USER" ]; then
    read -r -p "Password for $NEW_USER: " -s NEW_USER_PASS; echo
fi

read -r -p "Install Webmin? (y/N): " INSTALL_WEBMIN_INPUT
INSTALL_WEBMIN_INPUT="${INSTALL_WEBMIN_INPUT,,}"
INSTALL_WEBMIN="no"
if [ "$INSTALL_WEBMIN_INPUT" = "y" ] || [ "$INSTALL_WEBMIN_INPUT" = "yes" ]; then
    INSTALL_WEBMIN="yes"
fi

SUPERVISOR_USER="admin"
SUPERVISOR_PASS=$(openssl rand -base64 12)
NETDATA_PORT=19999
WEBMIN_PORT=10000
PM2_GUI_PORT=9002
WEBMIN_STATUS="Skipped"

# =============================================================================
# SYSTEM UPDATE
# =============================================================================

header "System Update"
apt_safe update -y
apt_safe upgrade -y
apt_safe install -y \
    curl wget git unzip zip gnupg2 ca-certificates lsb-release \
    software-properties-common apt-transport-https \
    build-essential htop nano vim ufw fail2ban \
    openssl net-tools dnsutils debconf-utils
log "System packages installed"

# =============================================================================
# CREATE SUDO USER (optional)
# =============================================================================

if [ -n "$NEW_USER" ]; then
    header "Creating User: $NEW_USER"
    id -u "$NEW_USER" >/dev/null 2>&1 || useradd -m -s /bin/bash "$NEW_USER"
    echo "$NEW_USER:$NEW_USER_PASS" | chpasswd
    usermod -aG sudo "$NEW_USER"
    log "User $NEW_USER created with sudo access"
fi

# =============================================================================
# FIREWALL (UFW)
# =============================================================================

header "Firewall Setup (UFW)"
ufw --force reset
ufw default deny incoming
ufw default allow outgoing
ufw allow OpenSSH
ufw allow 80/tcp
ufw allow 443/tcp
ufw allow ${NETDATA_PORT}/tcp
ufw allow 9001/tcp
ufw allow ${PM2_GUI_PORT}/tcp
if [ "$INSTALL_WEBMIN" = "yes" ]; then
    ufw allow ${WEBMIN_PORT}/tcp
fi
ufw --force enable
log "UFW firewall configured"

# =============================================================================
# NGINX
# =============================================================================

header "Nginx Web Server"
apt_safe install -y nginx
systemctl enable nginx
systemctl restart nginx
log "Nginx installed"

# =============================================================================
# PHP (8.3 + common extensions)
# =============================================================================

header "PHP 8.3"
add-apt-repository ppa:ondrej/php -y
apt_safe update -y
apt_safe install -y \
    php8.3 php8.3-fpm php8.3-cli php8.3-common \
    php8.3-mysql php8.3-pgsql php8.3-sqlite3 \
    php8.3-gd php8.3-curl php8.3-mbstring \
    php8.3-xml php8.3-zip php8.3-bcmath \
    php8.3-intl php8.3-readline php8.3-redis \
    php8.3-imagick php8.3-soap php8.3-opcache
systemctl enable php8.3-fpm
systemctl restart php8.3-fpm
curl -fsSL https://getcomposer.org/installer | php -- --install-dir=/usr/local/bin --filename=composer
log "PHP 8.3 + Composer installed"

# =============================================================================
# NODE.JS (via NVM)
# =============================================================================

header "Node.js (via NVM)"
export NVM_DIR="/root/.nvm"
if [ ! -s "$NVM_DIR/nvm.sh" ]; then
    curl -fsSL https://raw.githubusercontent.com/nvm-sh/nvm/v0.39.7/install.sh | bash
fi
. "$NVM_DIR/nvm.sh"

nvm install 20
nvm use 20
nvm alias default 20

NODE_BIN_DIR="$(dirname "$(nvm which current)")"
ln -sf "$NODE_BIN_DIR/node" /usr/local/bin/node
ln -sf "$NODE_BIN_DIR/npm" /usr/local/bin/npm
ln -sf "$NODE_BIN_DIR/npx" /usr/local/bin/npx

npm install -g pm2
pm2 startup systemd -u root --hp /root || true
pm2 save || true
log "Node.js 20 + PM2 installed"

# =============================================================================
# PYTHON
# =============================================================================

header "Python 3.12"
apt_safe install -y python3 python3-pip python3-venv python3-dev
pip3 install --break-system-packages virtualenv gunicorn uvicorn
log "Python 3.12 + pip installed"

# =============================================================================
# MYSQL 8
# =============================================================================

header "MySQL 8"
apt_safe install -y mysql-server
systemctl enable mysql
systemctl start mysql

mysql -e "ALTER USER 'root'@'localhost' IDENTIFIED WITH mysql_native_password BY '${MYSQL_ROOT_PASS}';" || true
mysql -u root -p"${MYSQL_ROOT_PASS}" -e "DELETE FROM mysql.user WHERE User='';" || true
mysql -u root -p"${MYSQL_ROOT_PASS}" -e "DELETE FROM mysql.user WHERE User='root' AND Host NOT IN ('localhost', '127.0.0.1', '::1');" || true
mysql -u root -p"${MYSQL_ROOT_PASS}" -e "DROP DATABASE IF EXISTS test;" || true
mysql -u root -p"${MYSQL_ROOT_PASS}" -e "FLUSH PRIVILEGES;" || true
log "MySQL 8 installed and secured"

# =============================================================================
# phpMyAdmin
# =============================================================================

header "phpMyAdmin"
echo "phpmyadmin phpmyadmin/reconfigure-webserver multiselect none" | debconf-set-selections
echo "phpmyadmin phpmyadmin/dbconfig-install boolean true" | debconf-set-selections
echo "phpmyadmin phpmyadmin/mysql/admin-user string root" | debconf-set-selections
echo "phpmyadmin phpmyadmin/mysql/admin-pass password ${MYSQL_ROOT_PASS}" | debconf-set-selections
echo "phpmyadmin phpmyadmin/mysql/app-pass password ${MYSQL_ROOT_PASS}" | debconf-set-selections
echo "phpmyadmin phpmyadmin/app-password-confirm password ${MYSQL_ROOT_PASS}" | debconf-set-selections
apt_safe install -y phpmyadmin

mkdir -p /etc/nginx/snippets
cat > /etc/nginx/snippets/phpmyadmin.conf <<'EOF'
location /phpmyadmin {
    root /usr/share/;
    index index.php index.html index.htm;

    location ~ ^/phpmyadmin/(.+\.php)$ {
        try_files $uri =404;
        root /usr/share/;
        fastcgi_pass unix:/run/php/php8.3-fpm.sock;
        fastcgi_index index.php;
        fastcgi_param SCRIPT_FILENAME $document_root$fastcgi_script_name;
        include fastcgi_params;
    }

    location ~* ^/phpmyadmin/(.+\.(jpg|jpeg|gif|css|png|js|ico|html|xml|txt))$ {
        root /usr/share/;
    }
}
EOF
log "phpMyAdmin installed at /phpmyadmin"

# =============================================================================
# REDIS
# =============================================================================

header "Redis"
apt_safe install -y redis-server
sed -i 's/^supervised .*/supervised systemd/' /etc/redis/redis.conf || true
systemctl enable redis-server
systemctl restart redis-server
log "Redis installed"

# =============================================================================
# SUPERVISOR
# =============================================================================

header "Supervisor + Web GUI"
apt_safe install -y supervisor

cat > /etc/supervisor/conf.d/inet_http_server.conf <<EOF
[inet_http_server]
port=*:9001
username=${SUPERVISOR_USER}
password=${SUPERVISOR_PASS}
EOF

mkdir -p /etc/supervisor/sites
cat > /etc/supervisor/sites/example-laravel-worker.conf.template <<'EOF'
[program:laravel-worker]
process_name=%(program_name)s_%(process_num)02d
command=php /var/www/YOUR_PROJECT/artisan queue:work redis --sleep=3 --tries=3 --max-time=3600
autostart=true
autorestart=true
stopasgroup=true
killasgroup=true
user=www-data
numprocs=4
redirect_stderr=true
stdout_logfile=/var/www/YOUR_PROJECT/storage/logs/worker.log
stopwaitsecs=3600
EOF

systemctl enable supervisor
systemctl restart supervisor
log "Supervisor installed — Web GUI on port 9001"

# =============================================================================
# PM2 WEB UI
# =============================================================================

header "PM2 Dashboard"
npm install -g @pm2/io || true
npm install -g pm2-gui || warn "pm2-gui install failed; use pm2 monit instead"

if command -v pm2-gui >/dev/null 2>&1; then
    mkdir -p /etc/pm2-gui
    cat > /etc/pm2-gui/config.ini <<EOF
[setting]
port = ${PM2_GUI_PORT}
refresh = 3000
EOF

    cat > /etc/systemd/system/pm2-gui.service <<EOF
[Unit]
Description=PM2 GUI Web Dashboard
After=network.target

[Service]
Type=simple
ExecStart=$(command -v pm2-gui) start /etc/pm2-gui/config.ini
Restart=on-failure
RestartSec=5
WorkingDirectory=/root
Environment=PATH=${NODE_BIN_DIR}:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

[Install]
WantedBy=multi-user.target
EOF

    systemctl daemon-reload
    systemctl enable pm2-gui || true
    systemctl restart pm2-gui || warn "pm2-gui service could not start; use pm2 monit"
    log "PM2 Dashboard configured on port ${PM2_GUI_PORT}"
else
    warn "pm2-gui unavailable; use 'pm2 monit' and 'pm2 list'"
fi

# =============================================================================
# NETDATA
# =============================================================================

header "Netdata (Server Monitoring)"
curl -fsSL https://get.netdata.cloud/kickstart.sh -o /tmp/netdata-kickstart.sh
sh /tmp/netdata-kickstart.sh --non-interactive --stable-channel
mkdir -p /etc/netdata
if ! grep -q "bind to = 0.0.0.0" /etc/netdata/netdata.conf 2>/dev/null; then
    cat >> /etc/netdata/netdata.conf <<EOF

[web]
    bind to = 0.0.0.0
    port = ${NETDATA_PORT}
EOF
fi
systemctl enable netdata
systemctl restart netdata
log "Netdata installed — Real-time stats on port ${NETDATA_PORT}"

# =============================================================================
# WEBMIN (optional, auto-skipped if repo fails)
# =============================================================================

if [ "$INSTALL_WEBMIN" = "yes" ]; then
    header "Webmin (Server Management GUI)"
    mkdir -p /etc/apt/keyrings
    curl -fsSL https://www.webmin.com/jcameron-key.asc -o /etc/apt/keyrings/jcameron-key.asc || true
    echo "deb [signed-by=/etc/apt/keyrings/jcameron-key.asc] https://download.webmin.com/download/repository sarge contrib" > /etc/apt/sources.list.d/webmin.list

    if apt_safe update -y; then
        if apt_safe install -y webmin; then
            systemctl enable webmin
            systemctl restart webmin
            WEBMIN_STATUS="Installed"
            log "Webmin installed on port ${WEBMIN_PORT}"
        else
            WEBMIN_STATUS="Skipped (install failed)"
            warn "Webmin install failed, removing repo and continuing."
            rm -f /etc/apt/sources.list.d/webmin.list /etc/apt/keyrings/jcameron-key.asc
            apt_fix_if_needed
            apt_safe update -y || true
        fi
    else
        WEBMIN_STATUS="Skipped (repo signature issue)"
        warn "Webmin repo is not accepted on this Ubuntu release. Skipping Webmin."
        rm -f /etc/apt/sources.list.d/webmin.list /etc/apt/keyrings/jcameron-key.asc
        apt_fix_if_needed
        apt_safe update -y || true
    fi
else
    header "Webmin"
    WEBMIN_STATUS="Skipped by choice"
    warn "Webmin skipped by user choice."
fi

# =============================================================================
# DOCKER
# =============================================================================

header "Docker"
install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
chmod a+r /etc/apt/keyrings/docker.asc
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $(lsb_release -cs) stable" > /etc/apt/sources.list.d/docker.list
apt_safe update -y
apt_safe install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
systemctl enable docker
systemctl restart docker
[ -n "$NEW_USER" ] && usermod -aG docker "$NEW_USER"
log "Docker + Docker Compose installed"

# =============================================================================
# CERTBOT
# =============================================================================

header "Certbot (SSL)"
apt_safe install -y certbot python3-certbot-nginx
log "Certbot installed — run: certbot --nginx -d yourdomain.com"

# =============================================================================
# FAIL2BAN
# =============================================================================

header "Fail2Ban"
systemctl enable fail2ban
systemctl restart fail2ban
log "Fail2Ban installed and active"

# =============================================================================
# DEFAULT NGINX SITE CONFIG
# =============================================================================

header "Default Nginx Config"
cat > /etc/nginx/sites-available/default <<'EOF'
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;
    root /var/www/html;
    index index.php index.html index.htm;

    include snippets/phpmyadmin.conf;

    location / {
        try_files $uri $uri/ =404;
    }

    location ~ \.php$ {
        include snippets/fastcgi-php.conf;
        fastcgi_pass unix:/run/php/php8.3-fpm.sock;
    }

    location ~ /\.ht {
        deny all;
    }
}
EOF

mkdir -p /etc/nginx/templates

cat > /etc/nginx/templates/laravel.conf.template <<'EOF'
server {
    listen 80;
    server_name YOUR_DOMAIN.com;
    root /var/www/YOUR_PROJECT/public;
    index index.php;

    add_header X-Frame-Options "SAMEORIGIN";
    add_header X-Content-Type-Options "nosniff";
    charset utf-8;

    location / {
        try_files $uri $uri/ /index.php?$query_string;
    }

    location = /favicon.ico { access_log off; log_not_found off; }
    location = /robots.txt  { access_log off; log_not_found off; }

    error_page 404 /index.php;

    location ~ \.php$ {
        include fastcgi_params;
        fastcgi_pass unix:/run/php/php8.3-fpm.sock;
        fastcgi_param SCRIPT_FILENAME $realpath_root$fastcgi_script_name;
    }

    location ~ /\.(?!well-known).* {
        deny all;
    }
}
EOF

cat > /etc/nginx/templates/nodejs.conf.template <<'EOF'
server {
    listen 80;
    server_name YOUR_DOMAIN.com;

    location / {
        proxy_pass http://localhost:3000;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_cache_bypass $http_upgrade;
    }
}
EOF

nginx -t
systemctl reload nginx
log "Default Nginx config applied"
log "Nginx templates created in /etc/nginx/templates/"

# =============================================================================
# USEFUL ALIASES
# =============================================================================

grep -q "# VPS Management Aliases" /root/.bashrc || cat >> /root/.bashrc <<'EOF'

# VPS Management Aliases
alias ll='ls -alF'
alias nginx-reload='nginx -t && systemctl reload nginx'
alias php-restart='systemctl restart php8.3-fpm'
alias sup='supervisorctl'
alias sup-status='supervisorctl status'
alias pm2-list='pm2 list'
alias check-ports='ss -tulnp'
alias server-stats='htop'
EOF

# =============================================================================
# OPTIONAL SSL
# =============================================================================

if [[ -n "$SERVER_DOMAIN" && ! "$SERVER_DOMAIN" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    warn "Domain entered: ${SERVER_DOMAIN}. After DNS points to this server, run: certbot --nginx -d ${SERVER_DOMAIN}"
fi

# =============================================================================
# SUMMARY REPORT
# =============================================================================

SERVER_IP=$(curl -4 -s ifconfig.me 2>/dev/null || hostname -I | awk '{print $1}')

header "SETUP COMPLETE"
echo -e "${GREEN}"
echo "╔════════════════════════════════════════════════════════════════════╗"
echo "║               VPS SETUP COMPLETE — ACCESS URLS                   ║"
echo "╠════════════════════════════════════════════════════════════════════╣"
echo "║  🌐 Server IP        : ${SERVER_IP}"
echo "║  📊 Netdata          : http://${SERVER_IP}:${NETDATA_PORT}"
echo "║  🗄️  phpMyAdmin       : http://${SERVER_IP}/phpmyadmin"
echo "║  ⚙️  Supervisor GUI   : http://${SERVER_IP}:9001"
echo "║     Username         : ${SUPERVISOR_USER}"
echo "║     Password         : ${SUPERVISOR_PASS}"
echo "║  📦 PM2 GUI          : http://${SERVER_IP}:${PM2_GUI_PORT}"
echo "║  🖥️  Webmin          : ${WEBMIN_STATUS}"
echo "╠════════════════════════════════════════════════════════════════════╣"
echo "║  NEXT STEPS                                                       ║"
echo "║  1. SSL: certbot --nginx -d yourdomain.com                        ║"
echo "║  2. PM2 monitor: pm2 monit                                        ║"
echo "║  3. Templates: /etc/nginx/templates/                              ║"
echo "║  4. Supervisor sites: /etc/supervisor/sites/                      ║"
echo "╚════════════════════════════════════════════════════════════════════╝"
echo -e "${NC}"

cat > /root/vps-credentials.txt <<EOF
VPS Setup Credentials - $(date)
================================
Server IP: ${SERVER_IP}
Domain/IP entered: ${SERVER_DOMAIN}

MySQL Root Password: ${MYSQL_ROOT_PASS}

Supervisor Web GUI:
  URL:  http://${SERVER_IP}:9001
  User: ${SUPERVISOR_USER}
  Pass: ${SUPERVISOR_PASS}

phpMyAdmin:
  URL:  http://${SERVER_IP}/phpmyadmin
  User: root
  Pass: ${MYSQL_ROOT_PASS}

Netdata:
  URL:  http://${SERVER_IP}:${NETDATA_PORT}

PM2 GUI:
  URL:  http://${SERVER_IP}:${PM2_GUI_PORT}

Webmin:
  Status: ${WEBMIN_STATUS}
  URL:    https://${SERVER_IP}:${WEBMIN_PORT}
EOF

chmod 600 /root/vps-credentials.txt
echo -e "${YELLOW}[!] Credentials saved to: /root/vps-credentials.txt${NC}"
