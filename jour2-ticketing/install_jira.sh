#!/usr/bin/env bash
# =============================================================
# install_jira.sh — Déploiement automatisé Jira Software
# CGI / La Banque Postale — Étude de Cas DevOps Jour 2
# Auteur : Portfolio DevSecOps — Sup de Vinci
# Usage  : sudo bash install_jira.sh
# =============================================================

set -euo pipefail
IFS=$'\n\t'

# ---- Couleurs -----------------------------------------------
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
BLUE='\033[0;34m'; CYAN='\033[0;36m'; NC='\033[0m'

# ---- Variables ----------------------------------------------
JIRA_VERSION="9.12.0"
JIRA_INSTALL_DIR="/opt/atlassian/jira"
JIRA_HOME="/var/atlassian/application-data/jira"
JIRA_PORT=8080
JIRA_USER="jira"
JIRA_GROUP="jira"
JAVA_VERSION="17"
LOG_FILE="/var/log/install_jira_$(date +%Y%m%d_%H%M%S).log"

# ---- Fonctions utilitaires ----------------------------------
log()     { echo -e "${GREEN}[✔]${NC} $*" | tee -a "$LOG_FILE"; }
warn()    { echo -e "${YELLOW}[⚠]${NC} $*" | tee -a "$LOG_FILE"; }
error()   { echo -e "${RED}[✘]${NC} $*" | tee -a "$LOG_FILE"; exit 1; }
info()    { echo -e "${CYAN}[ℹ]${NC} $*" | tee -a "$LOG_FILE"; }
section() { echo -e "\n${BLUE}══════════════════════════════════════${NC}"; \
            echo -e "${BLUE}  $*${NC}"; \
            echo -e "${BLUE}══════════════════════════════════════${NC}"; }

# ---- Vérification root --------------------------------------
check_root() {
    [[ $EUID -eq 0 ]] || error "Ce script doit être exécuté en tant que root (sudo)."
}

# ---- Détection OS -------------------------------------------
detect_os() {
    section "Détection du système d'exploitation"
    if [[ -f /etc/os-release ]]; then
        source /etc/os-release
        OS=$NAME; VER=$VERSION_ID
        log "Système détecté : $OS $VER"
    else
        error "Impossible de détecter le système d'exploitation."
    fi
}

# ---- Prérequis systèmes -------------------------------------
install_prerequisites() {
    section "Installation des prérequis"
    info "Mise à jour des dépôts..."
    apt-get update -qq

    PACKAGES=(wget curl unzip fontconfig postgresql postgresql-client openjdk-${JAVA_VERSION}-jdk)
    for pkg in "${PACKAGES[@]}"; do
        if dpkg -l "$pkg" &>/dev/null; then
            warn "$pkg déjà installé, passage..."
        else
            info "Installation de $pkg..."
            apt-get install -y -qq "$pkg"
            log "$pkg installé."
        fi
    done
}

# ---- Configuration Java -------------------------------------
configure_java() {
    section "Configuration Java $JAVA_VERSION"
    JAVA_HOME_PATH=$(update-java-alternatives -l | grep "java-${JAVA_VERSION}" | awk '{print $3}')
    if [[ -z "$JAVA_HOME_PATH" ]]; then
        warn "Java $JAVA_VERSION non trouvé via alternatives, détection manuelle..."
        JAVA_HOME_PATH="/usr/lib/jvm/java-${JAVA_VERSION}-openjdk-amd64"
    fi
    export JAVA_HOME="$JAVA_HOME_PATH"
    echo "JAVA_HOME=$JAVA_HOME" >> /etc/environment
    log "JAVA_HOME configuré : $JAVA_HOME"
    java -version 2>&1 | tee -a "$LOG_FILE"
}

# ---- Création utilisateur Jira ------------------------------
create_jira_user() {
    section "Création de l'utilisateur système Jira"
    if id "$JIRA_USER" &>/dev/null; then
        warn "L'utilisateur '$JIRA_USER' existe déjà."
    else
        groupadd --system "$JIRA_GROUP"
        useradd --system --gid "$JIRA_GROUP" --home "$JIRA_HOME" \
                --shell /bin/bash --comment "Jira Service Account" "$JIRA_USER"
        log "Utilisateur '$JIRA_USER' créé."
    fi
}

# ---- Configuration PostgreSQL -------------------------------
configure_postgres() {
    section "Configuration de la base de données PostgreSQL"
    
    systemctl start postgresql
    systemctl enable postgresql

    # Génération d'un mot de passe sécurisé
    DB_PASSWORD=$(openssl rand -base64 16)
    
    # Création BDD et utilisateur via psql
    sudo -u postgres psql <<EOF
-- Création utilisateur Jira
DO \$\$ BEGIN
    IF NOT EXISTS (SELECT FROM pg_catalog.pg_roles WHERE rolname = 'jirauser') THEN
        CREATE ROLE jirauser WITH LOGIN PASSWORD '${DB_PASSWORD}';
    END IF;
END \$\$;

-- Création base de données
SELECT 'CREATE DATABASE jiradb OWNER jirauser ENCODING ''UTF8'''
    WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'jiradb')\gexec

-- Privilèges
GRANT ALL PRIVILEGES ON DATABASE jiradb TO jirauser;
EOF

    # Sauvegarde sécurisée du mot de passe
    echo "JIRA_DB_PASSWORD=${DB_PASSWORD}" > /etc/jira/db.env
    chmod 600 /etc/jira/db.env
    chown "$JIRA_USER":"$JIRA_GROUP" /etc/jira/db.env

    log "Base de données PostgreSQL configurée."
    info "Mot de passe DB sauvegardé dans /etc/jira/db.env (accès root uniquement)"
}

# ---- Téléchargement et installation Jira --------------------
install_jira() {
    section "Téléchargement de Jira Software $JIRA_VERSION"
    
    JIRA_INSTALLER="atlassian-jira-software-${JIRA_VERSION}-x64.bin"
    DOWNLOAD_URL="https://www.atlassian.com/software/jira/downloads/binary/${JIRA_INSTALLER}"
    
    if [[ ! -f "/tmp/$JIRA_INSTALLER" ]]; then
        info "Téléchargement en cours..."
        wget -q --show-progress -O "/tmp/$JIRA_INSTALLER" "$DOWNLOAD_URL"
        log "Téléchargement terminé."
    else
        warn "Installateur déjà présent, utilisation du cache."
    fi

    # Création du fichier de réponses automatiques (installation silencieuse)
    mkdir -p /etc/jira
    cat > /tmp/jira-response.varfile <<VARFILE
rmiPort$Long=1099
app.jiraHome=${JIRA_HOME}
app.install.service$Boolean=true
existingInstallationDir=${JIRA_INSTALL_DIR}
sys.confirmedUpdateInstallationString=false
launch.application$Boolean=false
portChoice=custom
httpPort$Long=${JIRA_PORT}
VARFILE

    section "Installation de Jira (mode silencieux)"
    chmod +x "/tmp/$JIRA_INSTALLER"
    "/tmp/$JIRA_INSTALLER" -q -varfile /tmp/jira-response.varfile
    log "Jira installé dans $JIRA_INSTALL_DIR"
}

# ---- Configuration du service systemd -----------------------
configure_service() {
    section "Configuration du service systemd"
    
    cat > /etc/systemd/system/jira.service <<SERVICE
[Unit]
Description=Atlassian Jira Software
After=network.target postgresql.service
Requires=postgresql.service

[Service]
Type=forking
User=${JIRA_USER}
Group=${JIRA_GROUP}
ExecStart=${JIRA_INSTALL_DIR}/bin/start-jira.sh
ExecStop=${JIRA_INSTALL_DIR}/bin/stop-jira.sh
Restart=on-failure
RestartSec=10
StandardOutput=journal
StandardError=journal
SyslogIdentifier=jira

[Install]
WantedBy=multi-user.target
SERVICE

    systemctl daemon-reload
    systemctl enable jira
    systemctl start jira
    log "Service Jira démarré et activé au démarrage."
}

# ---- Configuration Firewall ---------------------------------
configure_firewall() {
    section "Configuration du pare-feu"
    if command -v ufw &>/dev/null; then
        ufw allow "${JIRA_PORT}/tcp" comment "Jira Software"
        log "Règle UFW ajoutée pour le port $JIRA_PORT."
    else
        warn "UFW non disponible, configuration manuelle requise."
    fi
}

# ---- Résumé de l'installation -------------------------------
print_summary() {
    section "Installation terminée ✔"
    echo -e "${GREEN}"
    echo "  ┌─────────────────────────────────────────────┐"
    echo "  │         JIRA SOFTWARE — RÉSUMÉ              │"
    echo "  ├─────────────────────────────────────────────┤"
    echo "  │  URL :       http://$(hostname -I | awk '{print $1}'):${JIRA_PORT}  │"
    echo "  │  Version :   ${JIRA_VERSION}                        │"
    echo "  │  Install :   ${JIRA_INSTALL_DIR}          │"
    echo "  │  Home :      ${JIRA_HOME}  │"
    echo "  │  Log :       ${LOG_FILE}       │"
    echo "  └─────────────────────────────────────────────┘"
    echo -e "${NC}"
    info "Accédez à Jira via votre navigateur pour finaliser la configuration."
    info "Connectez Jira à PostgreSQL avec les credentials dans /etc/jira/db.env"
}

# ---- MAIN ---------------------------------------------------
main() {
    touch "$LOG_FILE"
    check_root
    detect_os
    install_prerequisites
    configure_java
    create_jira_user
    configure_postgres
    install_jira
    configure_service
    configure_firewall
    print_summary
}

main "$@"
