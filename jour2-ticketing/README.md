# 🎫 Jour 2 — Stack Ticketing : Jira Software + GLPI

> **Étude de cas** : Infrastructure DSI inspirée de l'environnement CGI / La Banque Postale  
> **Portfolio** : Bachelor Systèmes & Réseaux, Cloud et Cybersécurité — Sup de Vinci  
> **Contexte métier** : Automatisation du déploiement des outils ITSM dans un contexte DevSecOps bancaire

---

## 🎯 Objectifs pédagogiques

| Compétence | Technologie | Niveau |
|-----------|------------|--------|
| Containerisation | Docker / Docker Compose | ⭐⭐⭐ |
| Scripting d'automatisation | Bash | ⭐⭐⭐ |
| Configuration as Code | Ansible | ⭐⭐⭐ |
| Gestion des secrets | Ansible Vault | ⭐⭐ |
| Ticketing ITSM | Jira Software + GLPI | ⭐⭐ |
| Sécurisation Linux | UFW, permissions, séparation des données | ⭐⭐ |

---

## 🏗️ Architecture déployée

```
┌─────────────────────────────────────────────────────────┐
│                    RÉSEAU: ticketing-net                 │
│                    (172.20.0.0/24)                       │
│                                                         │
│  ┌─────────────────────┐   ┌─────────────────────────┐  │
│  │   JIRA SOFTWARE     │   │        GLPI             │  │
│  │   Port: 8080        │   │     Port: 8081          │  │
│  │  (Atlassian 9.12)   │   │   (GLPI 10.0.14)        │  │
│  └──────────┬──────────┘   └──────────┬──────────────┘  │
│             │                         │                  │
│  ┌──────────▼──────────┐   ┌──────────▼──────────────┐  │
│  │  PostgreSQL 15      │   │    MariaDB 10.11         │  │
│  │  (jiradb)           │   │    (glpidb)              │  │
│  └─────────────────────┘   └────────────────────────── ┘  │
└─────────────────────────────────────────────────────────┘
```

---

## 📁 Structure du projet

```
jour2-ticketing/
├── 📄 docker-compose.yml         # Déploiement containerisé (Jira + GLPI)
├── 🔧 install_jira.sh            # Script bash installation Jira bare-metal
├── 🔧 install_glpi.sh            # Script bash installation GLPI bare-metal
├── 📁 ansible/
│   ├── 📋 playbook_ticketing.yml # Playbook Ansible complet
│   ├── 🗂️ inventory.ini          # Inventaire des serveurs cibles
│   └── 🔒 secrets.yml            # Variables chiffrées (Ansible Vault)
└── 📖 README.md                  # Cette documentation
```

---

## 🚀 Démarrage rapide

### Option 1 — Docker Compose (recommandé pour le dev/test)

```bash
# Cloner le dépôt
git clone https://github.com/[votre-username]/cgi-lbp-lab.git
cd cgi-lbp-lab/jour2-ticketing

# Créer le fichier de variables d'environnement
cat > .env <<EOF
JIRA_DB_PASSWORD=VotreMotDePasseJira!
GLPI_DB_PASSWORD=VotreMotDePasseGlpi!
GLPI_ROOT_PASSWORD=VotreMotDePasseRoot!
EOF

# Démarrer la stack
docker compose up -d

# Vérifier que les containers sont up
docker compose ps

# Voir les logs en temps réel
docker compose logs -f jira
```

**Accès après démarrage (~2-3 min pour Jira) :**
- 🔵 **Jira** → http://localhost:8080/jira
- 🟢 **GLPI** → http://localhost:8081 (login: `glpi` / `glpi`)

---

### Option 2 — Scripts Bash (installation bare-metal)

```bash
# Jira sur Ubuntu 22.04 / Debian 12
sudo bash install_jira.sh

# GLPI sur Ubuntu 22.04 / Debian 12
sudo bash install_glpi.sh
```

> ⚠️ Ces scripts ont été testés sur Ubuntu 22.04 LTS et Debian 12.

---

### Option 3 — Ansible (déploiement multi-serveurs)

```bash
cd ansible/

# 1. Chiffrer les secrets (à faire une seule fois)
ansible-vault encrypt secrets.yml
# → Saisir un mot de passe vault

# 2. Tester la connectivité
ansible -i inventory.ini ticketing_servers -m ping

# 3. Vérification à blanc (dry-run)
ansible-playbook -i inventory.ini playbook_ticketing.yml \
  --ask-vault-pass --check --diff

# 4. Déploiement réel
ansible-playbook -i inventory.ini playbook_ticketing.yml \
  --ask-vault-pass
```

---

## 🔐 Sécurité — Bonnes pratiques appliquées

### Gestion des secrets
- ✅ **Ansible Vault** pour chiffrer `secrets.yml` (AES-256)
- ✅ `.env` dans `.gitignore` — jamais commité
- ✅ Fichiers de credentials avec permissions `600` (root uniquement)
- ✅ Génération de mots de passe aléatoires via `openssl rand`

### Sécurisation système
- ✅ Utilisateur système dédié sans shell interactif pour Jira
- ✅ Séparation des données GLPI hors du webroot Apache
- ✅ Headers HTTP de sécurité (X-Frame-Options, X-XSS-Protection, etc.)
- ✅ Désactivation du listing des répertoires (`Options -Indexes`)
- ✅ UFW configuré avec règles minimales

### Configuration base de données
- ✅ PostgreSQL : utilisateur dédié avec accès limité à `jiradb`
- ✅ MariaDB : suppression des utilisateurs anonymes et base `test`
- ✅ Encodage UTF8mb4 pour GLPI (support emoji/caractères spéciaux)

---

## 📚 Jira vs GLPI — Comparatif ITSM

| Critère | Jira Software | GLPI |
|---------|--------------|------|
| **Type** | Ticketing Agile/Scrum | ITSM + Inventaire parc |
| **Licence** | Commerciale (Atlassian) | Open-source (GPL) |
| **Cible** | Dev / Équipes Agile | DSI / Support IT |
| **Intégrations** | GitHub, Jenkins, Confluence | Active Directory/LDAP |
| **Utilisation LBP** | Suivi de tests, sprints | Helpdesk interne |

---

## 🔗 Connexion avec le reste de l'étude de cas

```
Jour 1 : 3CX VoIP (REST API + Python)
   ↓
Jour 2 : Jira + GLPI (Ticketing ITSM) ← vous êtes ici
   ↓
Jour 3 : Active Directory (LDAP / authentification centralisée)
```

L'intégration finale permettra :
- Authentification SSO AD → Jira et GLPI
- Création automatique de tickets GLPI depuis alertes systèmes
- Lien tickets Jira ↔ commits GitHub

---

## 🛠️ Commandes utiles

```bash
# Status des containers
docker compose ps

# Arrêter la stack
docker compose down

# Arrêter ET supprimer les volumes (reset complet)
docker compose down -v

# Redémarrer un seul service
docker compose restart jira

# Accéder au shell d'un container
docker compose exec jira bash
docker compose exec glpi bash

# Voir les logs d'un service
docker compose logs --tail=100 glpi
```

---

## 📋 Prérequis

- Docker Engine 24+
- Docker Compose v2+
- RAM minimum : 4 Go (Jira est gourmand !)
- Stockage : 10 Go libres

---

## 🤝 Contexte professionnel

Ce projet s'inscrit dans une démarche d'apprentissage orientée **DevSecOps bancaire**, en lien avec les besoins des DSI de grandes entreprises comme **CGI** et **La Banque Postale** qui utilisent Jira pour le suivi de leurs projets de développement (Spring, Java, Angular) et des outils ITSM pour la gestion du parc informatique.

---

*Portfolio DevSecOps — Sup de Vinci | Bachelor Systèmes & Réseaux, Cloud et Cybersécurité*
