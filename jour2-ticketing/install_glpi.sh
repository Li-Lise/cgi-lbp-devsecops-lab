#!/usr/bin/env bash
# =============================================================
# install_glpi.sh — Déploiement automatisé GLPI
# CGI / La Banque Postale — Étude de Cas DevOps Jour 2
# Auteur : Portfolio DevSecOps — Sup de Vinci
# Usage  : sudo bash install_glpi.sh
# =============================================================

set -euo pipefail
IFS=$'\n\t'

# ---- Couleurs -----------------------------------------------
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
BLUE='\033[0;34m'; CYAN='\033[0;36m'; NC='\033[0m'

# ---- Variables ----------------------------------------------
GLPI_VERSION="10.0.14"
GLPI_DIR="/var/www/html/glpi"
GLPI_FILES_DIR="/var/lib/glpi"
GLPI_LOG_DIR="/var/log/glpi"
GLPI_CONFIG_DIR="/etc/glpi"
WEB_USER="www-data"
DB_HOST="localhost"
DB_NAME="glpidb"
DB_USER="glpiuser"
LOG_FILE="/var/log/install_glpi_$(date +%Y%m%d_%H%M%S).log"

# ---- Fonctions utilitaires ----------------------------------
log()     { echo -e "${GREEN}[✔]${NC} $*" | tee -a "$LOG_FILE"; }
warn()    { echo -e "${YELLOW}[⚠]${NC} $*" | tee -a "$LOG_FILE"; }
error()   { echo -e "${RED}[✘]${NC} $*" | tee -a "$LOG_FILE"; exit 1; }
info()    { echo -e "${CYAN}[ℹ]${NC} $*" | tee -a "$LOG_FILE"; }
section() { echo -e "\n${BLUE}══════════════════════════════════════${NC}"; \
            echo -e "${BLUE}  $*${NC}"; \
            echo -e "${BLUE}══════════════════════════════════════${NC}"; }

check_root() { [[ $EUID -eq 0 ]] || error "Exécuter en tant que root."; }

# ---- Installation LAMP (Linux, Apache, MariaDB, PHP) --------
install_lamp() {
    section "Installation de la stack LAMP"
    apt-get update -qq

    # PHP 8.2 + extensions requises par GLPI
    PHP_PACKAGES=(
        php8.2 php8.2-cli php8.2-fpm php8.2-mysql
        php8.2-xml php8.2-curl php8.2-gd php8.2-mbstring
        php8.2-zip php8.2-intl php8.2-ldap php8.2-imap
        php8.2-apcu php8.2-opcache php8.2-bz2
    )

    apt-get install -y -qq apache2 mariadb-server "${PHP_PACKAGES[@]}" \
        wget curl unzip rsync

    systemctl enable apache2 mariadb
    systemctl start apache2 mariadb
    log "Stack LAMP installée et démarrée."
}

# ---- Sécurisation MariaDB -----------------------------------
configure_mariadb() {
    section "Configuration MariaDB"
    
    DB_PASSWORD=$(openssl rand -base64 20)
    
    mysql -u root <<SQL
-- Suppression des utilisateurs anonymes
DELETE FROM mysql.user WHERE User='';

-- Suppression de la base test
DROP DATABASE IF EXISTS test;
DELETE FROM mysql.db WHERE Db='test' OR Db='test\\_%';

-- Création utilisateur et base GLPI
CREATE DATABASE IF NOT EXISTS ${DB_NAME}
    CHARACTER SET utf8mb4
    COLLATE utf8mb4_unicode_ci;

CREATE USER IF NOT EXISTS '${DB_USER}'@'localhost'
    IDENTIFIED BY '${DB_PASSWORD}';

GRANT ALL PRIVILEGES ON ${DB_NAME}.* TO '${DB_USER}'@'localhost';
FLUSH PRIVILEGES;
SQL

    # Sauvegarde sécurisée des credentials
    mkdir -p "$GLPI_CONFIG_DIR"
    cat > "${GLPI_CONFIG_DIR}/db.env" <<CREDENTIALS
DB_HOST=${DB_HOST}
DB_NAME=${DB_NAME}
DB_USER=${DB_USER}
DB_PASSWORD=${DB_PASSWORD}
CREDENTIALS
    chmod 600 "${GLPI_CONFIG_DIR}/db.env"
    chown root:root "${GLPI_CONFIG_DIR}/db.env"

    log "MariaDB configuré. Credentials dans ${GLPI_CONFIG_DIR}/db.env"
}

# ---- Téléchargement GLPI ------------------------------------
download_glpi() {
    section "Téléchargement de GLPI $GLPI_VERSION"
    
    GLPI_ARCHIVE="glpi-${GLPI_VERSION}.tgz"
    DOWNLOAD_URL="https://github.com/glpi-project/glpi/releases/download/${GLPI_VERSION}/${GLPI_ARCHIVE}"
    
    if [[ ! -f "/tmp/$GLPI_ARCHIVE" ]]; then
        info "Téléchargement de GLPI..."
        wget -q --show-progress -O "/tmp/$GLPI_ARCHIVE" "$DOWNLOAD_URL"
        log "Téléchargement terminé."
    else
        warn "Archive déjà présente, utilisation du cache."
    fi
    
    info "Extraction de l'archive..."
    tar -xzf "/tmp/$GLPI_ARCHIVE" -C /tmp/
    
    # Déplacement vers le répertoire web
    [[ -d "$GLPI_DIR" ]] && { warn "Répertoire GLPI existant, sauvegarde..."; mv "$GLPI_DIR" "${GLPI_DIR}.bak.$(date +%Y%m%d)"; }
    mv /tmp/glpi "$GLPI_DIR"
    log "GLPI extrait dans $GLPI_DIR"
}

# ---- Structure de répertoires sécurisée ---------------------
configure_directories() {
    section "Configuration des répertoires (sécurité)"
    
    # Séparation des données hors du webroot (bonne pratique sécurité)
    mkdir -p "${GLPI_FILES_DIR}"/{_cache,_cron,_dumps,_graphs,_lock,_pictures,_plugins,_rss,_sessions,_tmp,_uploads}
    mkdir -p "${GLPI_LOG_DIR}"
    
    # Déplacement des répertoires sensibles hors webroot
    for dir in files config; do
        if [[ -d "${GLPI_DIR}/${dir}" ]]; then
            case $dir in
                files)  mv "${GLPI_DIR}/${dir}" "${GLPI_FILES_DIR}" ;;
                config) mv "${GLPI_DIR}/${dir}" "${GLPI_CONFIG_DIR}/glpi" ;;
            esac
        fi
    done

    # Fichier de configuration des chemins
    cat > "${GLPI_DIR}/config_path.php" <<'PHP'
<?php
define('GLPI_CONFIG_DIR', '/etc/glpi/glpi');
define('GLPI_VAR_DIR',    '/var/lib/glpi');
define('GLPI_LOG_DIR',    '/var/log/glpi');
PHP

    # Permissions
    chown -R "${WEB_USER}:${WEB_USER}" "$GLPI_DIR" "$GLPI_FILES_DIR" "$GLPI_LOG_DIR" "$GLPI_CONFIG_DIR"
    find "$GLPI_DIR" -type f -exec chmod 644 {} \;
    find "$GLPI_DIR" -type d -exec chmod 755 {} \;
    
    log "Structure de répertoires configurée avec séparation des données."
}

# ---- Configuration Apache -----------------------------------
configure_apache() {
    section "Configuration Apache pour GLPI"
    
    cat > /etc/apache2/sites-available/glpi.conf <<APACHE
<VirtualHost *:80>
    ServerName glpi.local
    DocumentRoot ${GLPI_DIR}/public

    # Sécurité — Headers HTTP
    Header always set X-Content-Type-Options "nosniff"
    Header always set X-Frame-Options "SAMEORIGIN"
    Header always set X-XSS-Protection "1; mode=block"
    Header always set Referrer-Policy "strict-origin-when-cross-origin"

    <Directory "${GLPI_DIR}/public">
        Options -Indexes +FollowSymLinks
        AllowOverride All
        Require all granted

        # Réécriture pour GLPI router
        RewriteEngine On
        RewriteCond %{REQUEST_FILENAME} !-f
        RewriteRule ^(.*)$ index.php [QSA,L]
    </Directory>

    # Interdire l'accès aux répertoires sensibles
    <DirectoryMatch "^${GLPI_DIR}/(config|files|lib|vendor)/">
        Require all denied
    </DirectoryMatch>

    ErrorLog  /var/log/apache2/glpi_error.log
    CustomLog /var/log/apache2/glpi_access.log combined
</VirtualHost>
APACHE

    # Configuration PHP pour GLPI
    cat > /etc/php/8.2/apache2/conf.d/99-glpi.ini <<PHP
memory_limit = 256M
upload_max_filesize = 100M
post_max_size = 100M
max_execution_time = 600
session.cookie_httponly = On
session.use_strict_mode = On
session.cookie_secure = Off
date.timezone = Europe/Paris
PHP

    # Activation modules Apache
    a2enmod rewrite headers
    a2ensite glpi.conf
    a2dissite 000-default.conf
    
    apache2ctl configtest && systemctl reload apache2
    log "Apache configuré pour GLPI."
}

# ---- Installation CLI de GLPI -------------------------------
install_glpi_cli() {
    section "Installation de GLPI via CLI (sans interface web)"
    
    # Chargement des credentials DB
    source "${GLPI_CONFIG_DIR}/db.env"
    
    info "Lancement de l'installation GLPI en ligne de commande..."
    sudo -u "${WEB_USER}" php "${GLPI_DIR}/bin/console" \
        database:install \
        --db-host="${DB_HOST}" \
        --db-port=3306 \
        --db-name="${DB_NAME}" \
        --db-user="${DB_USER}" \
        --db-password="${DB_PASSWORD}" \
        --default-language=fr_FR \
        --no-interaction \
        2>&1 | tee -a "$LOG_FILE"
    
    log "GLPI installé via CLI."
    
    # Suppression du fichier install après installation (sécurité)
    [[ -f "${GLPI_DIR}/install/install.php" ]] && \
        warn "Pensez à supprimer ou protéger ${GLPI_DIR}/install/"
}

# ---- Configuration Firewall ---------------------------------
configure_firewall() {
    section "Pare-feu"
    if command -v ufw &>/dev/null; then
        ufw allow "Apache Full"
        log "Règles UFW Apache ajoutées."
    fi
}

# ---- Résumé -------------------------------------------------
print_summary() {
    section "Installation GLPI terminée ✔"
    source "${GLPI_CONFIG_DIR}/db.env"
    echo -e "${GREEN}"
    echo "  ┌─────────────────────────────────────────────────┐"
    echo "  │            GLPI ${GLPI_VERSION} — RÉSUMÉ                │"
    echo "  ├─────────────────────────────────────────────────┤"
    echo "  │  URL :        http://$(hostname -I | awk '{print $1}')/                │"
    echo "  │  Login :      glpi / glpi  (à changer!)         │"
    echo "  │  DB Creds :   ${GLPI_CONFIG_DIR}/db.env         │"
    echo "  │  Logs :       ${GLPI_LOG_DIR}                   │"
    echo "  │  Log install: ${LOG_FILE}    │"
    echo "  └─────────────────────────────────────────────────┘"
    echo -e "${NC}"
    warn "SÉCURITÉ : Changez le mot de passe admin par défaut (glpi/glpi) immédiatement !"
    warn "SÉCURITÉ : Supprimez ou protégez le répertoire /install après configuration."
}

# ---- MAIN ---------------------------------------------------
main() {
    touch "$LOG_FILE"
    check_root
    install_lamp
    configure_mariadb
    download_glpi
    configure_directories
    configure_apache
    install_glpi_cli
    configure_firewall
    print_summary
}

main "$@"
