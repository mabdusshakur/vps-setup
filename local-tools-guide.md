# 🛠️ Local Dev Tools Setup Guide
### For managing your VPS without pain

---

## 🖥️ SSH & Remote File Editing

### VS Code Remote SSH (Best Tool — Free)
Edit server files exactly like local files. Full IntelliSense, terminal, everything.

**Install:**
1. Install [VS Code](https://code.visualstudio.com/)
2. Install extension: `Remote - SSH` (by Microsoft)
3. Press `Ctrl+Shift+P` → `Remote-SSH: Connect to Host`
4. Enter: `root@YOUR_SERVER_IP`
5. Done — your server files open like local folders

**SSH Config (save in `~/.ssh/config`):**
```
Host myserver
    HostName YOUR_SERVER_IP
    User root
    IdentityFile ~/.ssh/id_rsa
    ServerAliveInterval 60
```
Then connect with: `ssh myserver`

---

## 🗄️ Database GUI (Free)

### TablePlus (Free tier — best UI)
- Connect MySQL, Redis, PostgreSQL all in one
- Download: https://tableplus.com
- Free tier: 2 open tabs (enough for most tasks)

### DBeaver (100% Free, open source)
- Full-featured, supports every database
- Download: https://dbeaver.io
- Heavier UI but no limits at all

**MySQL Connection Settings:**
```
Host: YOUR_SERVER_IP
Port: 3306
User: root
Pass: (your MySQL root password)
```
> ⚠️ Open port 3306 in UFW first:
> `ufw allow from YOUR_LOCAL_IP to any port 3306`

---

## 📁 SFTP File Manager (Drag & Drop)

### Cyberduck (Free, Mac + Windows)
- Drag & drop files to/from server
- Download: https://cyberduck.io
- Connect via SFTP → YOUR_SERVER_IP → port 22

### FileZilla (Free, all platforms)
- Download: https://filezilla-project.org
- Same SFTP setup

---

## 📱 SSH Mobile Client

### Termius (Free tier)
- Beautiful SSH client for iOS + Android + Desktop
- Sync servers across devices
- https://termius.com
- Free tier supports multiple hosts

---

## 🌐 Browser-Based GUI Tools (Already on Your Server)

| Tool | URL | Purpose |
|------|-----|---------|
| **Netdata** | `http://IP:19999` | Real-time CPU, RAM, disk, network graphs |
| **Webmin** | `https://IP:10000` | Full server management GUI |
| **phpMyAdmin** | `http://IP/phpmyadmin` | MySQL database management |
| **Supervisor Web** | `http://IP:9001` | PHP queue workers — start/stop/restart |
| **PM2 Web** | `http://IP:9002` | Node.js process management GUI |

---

## ⚡ Useful Server Commands (Quick Reference)

### Laravel Project Setup
```bash
# Clone and setup a Laravel project
cd /var/www
git clone https://github.com/you/project.git myapp
cd myapp
composer install
cp .env.example .env
php artisan key:generate
php artisan migrate

# Set permissions
chown -R www-data:www-data /var/www/myapp
chmod -R 755 /var/www/myapp/storage

# Create Nginx site
cp /etc/nginx/templates/laravel.conf.template /etc/nginx/sites-available/myapp
nano /etc/nginx/sites-available/myapp   # Edit domain + path
ln -s /etc/nginx/sites-available/myapp /etc/nginx/sites-enabled/
nginx -t && systemctl reload nginx

# SSL
certbot --nginx -d yourdomain.com
```

### Node.js Project Setup
```bash
cd /var/www
git clone https://github.com/you/nodeapp.git nodeapp
cd nodeapp
npm install

# Start with PM2
pm2 start server.js --name "my-node-app"
pm2 save
pm2 startup

# Create Nginx reverse proxy
cp /etc/nginx/templates/nodejs.conf.template /etc/nginx/sites-available/nodeapp
nano /etc/nginx/sites-available/nodeapp   # Edit domain + port
ln -s /etc/nginx/sites-available/nodeapp /etc/nginx/sites-enabled/
nginx -t && systemctl reload nginx
```

### Python Project Setup
```bash
cd /var/www
git clone https://github.com/you/pyapi.git pyapi
cd pyapi

# Virtual environment
python3 -m venv venv
source venv/bin/activate
pip install -r requirements.txt

# Run with gunicorn (FastAPI/Flask)
gunicorn -w 4 -b 0.0.0.0:8000 main:app

# Or uvicorn for FastAPI
uvicorn main:app --host 0.0.0.0 --port 8000 --workers 4

# Keep alive with Supervisor
nano /etc/supervisor/sites/pyapi.conf
```

### Supervisor Config for Python API
```ini
[program:pyapi]
command=/var/www/pyapi/venv/bin/gunicorn -w 4 -b 0.0.0.0:8000 main:app
directory=/var/www/pyapi
user=www-data
autostart=true
autorestart=true
redirect_stderr=true
stdout_logfile=/var/log/supervisor/pyapi.log
```
```bash
supervisorctl reread
supervisorctl update
supervisorctl start pyapi
```

### Supervisor Commands
```bash
supervisorctl status          # See all workers
supervisorctl start myworker  # Start a worker
supervisorctl stop myworker   # Stop a worker
supervisorctl restart all     # Restart everything
supervisorctl tail myworker   # View live logs
```

### PM2 Commands
```bash
pm2 list                      # All running apps
pm2 start app.js --name myapp # Start app
pm2 restart myapp             # Restart
pm2 stop myapp                # Stop
pm2 logs myapp                # Live logs
pm2 monit                     # Terminal dashboard
pm2 save                      # Save process list
```

### Firewall (UFW)
```bash
ufw status                    # Current rules
ufw allow 3000/tcp            # Open a port
ufw deny 3000/tcp             # Close a port
ufw allow from 1.2.3.4        # Allow specific IP
ufw delete allow 3000/tcp     # Remove rule
```

### MySQL Quick Commands
```bash
mysql -u root -p                       # Login
mysql -u root -p -e "SHOW DATABASES;"  # List DBs
mysqldump -u root -p mydb > backup.sql # Backup DB
mysql -u root -p mydb < backup.sql     # Restore DB
```

### Redis
```bash
redis-cli ping        # Check if running (returns PONG)
redis-cli monitor     # Watch live commands
redis-cli flushall    # Clear all cache
redis-cli info        # Stats
```

---

## 🔐 SSH Key Setup (No Password Login)

**On your local machine:**
```bash
# Generate key (if you don't have one)
ssh-keygen -t ed25519 -C "your@email.com"

# Copy to server
ssh-copy-id root@YOUR_SERVER_IP

# Now login without password
ssh root@YOUR_SERVER_IP
```

---

## 📦 Add a New Project Checklist

- [ ] Clone project to `/var/www/projectname`
- [ ] Install dependencies (composer / npm / pip)
- [ ] Set `.env` file with DB credentials
- [ ] Run migrations / build steps
- [ ] Copy Nginx template → edit domain + path
- [ ] Enable Nginx site + reload
- [ ] Run Certbot for SSL
- [ ] Add Supervisor config (if PHP workers needed)
- [ ] Add PM2 entry (if Node.js)
- [ ] Set file permissions (`chown -R www-data:www-data`)

---

## 🆘 Troubleshooting

```bash
# Nginx errors
nginx -t
tail -f /var/log/nginx/error.log

# PHP errors
tail -f /var/log/php8.3-fpm.log

# Laravel errors
tail -f /var/www/myapp/storage/logs/laravel.log

# Check what's using a port
ss -tulnp | grep :80

# Restart everything
systemctl restart nginx php8.3-fpm mysql redis-server supervisor
```
