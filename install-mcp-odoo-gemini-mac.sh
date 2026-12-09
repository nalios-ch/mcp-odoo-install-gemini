#!/bin/bash
# Installation du serveur MCP Odoo (mcp-server-odoo) pour Gemini CLI - Mac
# Base sur le script Claude Desktop d'AMA : https://github.com/AMA-Nalios/mcp-odoo-install
#
# Usage : curl -LsSf https://raw.githubusercontent.com/nalios-ch/mcp-odoo-install-gemini/main/install-mcp-odoo-gemini-mac.sh | bash
# URL / DB / version pre-remplies pour un client (seuls user + cle API sont demandes) :
#   export ODOO_URL="https://client.odoo.com" ODOO_DB="client-db" ODOO_VERSION="18"
#   curl -LsSf https://raw.githubusercontent.com/nalios-ch/mcp-odoo-install-gemini/main/install-mcp-odoo-gemini-mac.sh | bash
#
# Ajoute le serveur dans ~/.gemini/settings.json sans toucher au reste du fichier
# (sauvegarde .bak avant ecriture, abandon si le fichier existant n'est pas un JSON lisible).
set -euo pipefail

MCP_PACKAGE="mcp-server-odoo@0.9.0"
GEMINI_CONFIG="$HOME/.gemini/settings.json"

echo "=== Installation MCP Server Odoo pour Gemini CLI ==="
echo ""

# 1. Xcode Command Line Tools (fournissent python3, git, etc.)
if ! xcode-select -p &>/dev/null; then
    echo "Outils de developpement Mac (Xcode Command Line Tools) non trouves, installation..."
    xcode-select --install || true
    echo "Une fenetre va s'ouvrir : cliquez sur 'Installer', puis patientez (peut prendre plusieurs minutes)."
    until xcode-select -p &>/dev/null; do
        sleep 5
    done
    echo "Outils de developpement installes."
fi
echo ""

if ! command -v python3 &>/dev/null; then
    echo "Erreur : python3 introuvable meme apres l'installation des outils de developpement."
    exit 1
fi

# 2. Gemini CLI (non bloquant : la config est ecrite meme si l'install echoue)
GEMINI_OK=1
if command -v gemini &>/dev/null; then
    echo "Gemini CLI deja installe."
elif command -v brew &>/dev/null; then
    echo "Installation de Gemini CLI via Homebrew..."
    brew install gemini-cli || GEMINI_OK=0
elif command -v npm &>/dev/null; then
    echo "Installation de Gemini CLI via npm..."
    npm install -g @google/gemini-cli || GEMINI_OK=0
else
    GEMINI_OK=0
fi
if [ "$GEMINI_OK" -eq 0 ]; then
    echo "Gemini CLI n'a pas pu etre installe automatiquement."
    echo "Installe Node.js LTS depuis https://nodejs.org puis lance : npm install -g @google/gemini-cli"
    echo "(la configuration Odoo est quand meme ecrite ci-dessous)"
fi
echo ""

# 3. uv (fournit uvx)
if ! command -v uvx &>/dev/null; then
    echo "uvx non trouve, installation de uv..."
    curl -LsSf https://astral.sh/uv/install.sh | sh
    export PATH="$HOME/.local/bin:$PATH"
fi
UVX_PATH=$(command -v uvx)
echo "uvx trouve : $UVX_PATH"

# Pre-installe Python 3.12 + mcp-server-odoo : Gemini CLI n'a rien a installer au premier lancement
echo "Pre-installation de mcp-server-odoo (30-60s)..."
if "$UVX_PATH" --python 3.12 "$MCP_PACKAGE" --help &>/dev/null; then
    echo "mcp-server-odoo pre-installe."
else
    echo "Pre-install non confirmee ; Gemini CLI reessaiera au lancement."
fi
echo ""

# 4. Identifiants Odoo
echo "Pour info :"
echo "  - URL Odoo : l'adresse de votre instance, sans /odoo ni /web (ex: https://client.odoo.com)"
echo "  - Base de donnees : nom technique, visible dans le selecteur de base au login ou en mode debug"
echo "  - Email / utilisateur : votre identifiant de connexion Odoo"
echo "  - Cle API : Odoo > votre profil > Securite du compte > Nouvelle cle API"
echo ""
read -rp "Nom du serveur MCP [odoo] : " MCP_NAME </dev/tty
MCP_NAME="${MCP_NAME:-odoo}"

if [ -n "${ODOO_URL:-}" ]; then echo "URL Odoo (pre-remplie) : $ODOO_URL"
else read -rp "URL Odoo : " ODOO_URL </dev/tty; fi
ODOO_URL="${ODOO_URL%/}"

if [ -n "${ODOO_DB:-}" ]; then echo "Base de donnees (pre-remplie) : $ODOO_DB"
else read -rp "Nom de la base de donnees : " ODOO_DB </dev/tty; fi

if [ -n "${ODOO_VERSION:-}" ]; then echo "Version Odoo (pre-remplie) : $ODOO_VERSION"
else read -rp "Version Odoo (ex: 17, 18, 19) : " ODOO_VERSION </dev/tty; fi

read -rp "Email / utilisateur Odoo : " ODOO_USER </dev/tty
read -rsp "Cle API Odoo (n'apparait pas a l'ecran, c'est normal) : " ODOO_API_KEY </dev/tty
echo ""
echo ""

# 5. Ecriture de ~/.gemini/settings.json
mkdir -p "$(dirname "$GEMINI_CONFIG")"

python3 - "$GEMINI_CONFIG" "$UVX_PATH" "$ODOO_URL" "$ODOO_DB" "$ODOO_USER" "$ODOO_API_KEY" "$MCP_NAME" "$ODOO_VERSION" "$MCP_PACKAGE" <<'EOF'
import json, os, re, shutil, sys, time

config_path, uvx_path, url, db, user, api_key, mcp_name, version, package = sys.argv[1:10]

config = {}
if os.path.exists(config_path) and os.path.getsize(config_path) > 0:
    try:
        with open(config_path, encoding="utf-8") as f:
            config = json.load(f)
    except ValueError:
        # Gemini CLI tolere les commentaires dans settings.json, pas json.load :
        # on n'ecrase JAMAIS un fichier qu'on ne sait pas relire.
        print(f"Erreur : {config_path} n'est pas un JSON lisible (commentaires ?). Rien n'a ete modifie.")
        print("Ajoute le bloc a la main (voir example.json du depot) ou retire les commentaires puis relance.")
        sys.exit(1)
    if not isinstance(config, dict):
        print(f"Erreur : {config_path} ne contient pas un objet JSON. Rien n'a ete modifie.")
        sys.exit(1)

if not isinstance(config.get("mcpServers"), dict):
    config["mcpServers"] = {}

env = {
    "ODOO_URL": url,
    "ODOO_DB": db,
    "ODOO_USER": user,
    "ODOO_API_KEY": api_key.strip(),
    "ODOO_YOLO": "true",
}
# Odoo 18 : le transport par defaut ne fonctionne pas, il faut forcer XML-RPC.
if re.match(r"^\s*[vV]?18(\.|\s*$)", version):
    env["ODOO_RPC_TRANSPORT"] = "xmlrpc"
    print("Odoo 18 : le transport XML-RPC est force (ODOO_RPC_TRANSPORT=xmlrpc).")
env["ODOO_MCP_DEFAULT_LIMIT"] = "100"
env["ODOO_MCP_MAX_LIMIT"] = "1000"

config["mcpServers"][mcp_name] = {
    "command": uvx_path,
    "args": ["--python", "3.12", package],
    "env": env,
}

if os.path.exists(config_path):
    backup = f"{config_path}.bak-{time.strftime('%Y%m%d-%H%M%S')}"
    shutil.copy2(config_path, backup)
    print(f"Sauvegarde de l'ancienne config : {backup}")

with open(config_path, "w", encoding="utf-8") as f:
    json.dump(config, f, indent=2, ensure_ascii=False)
    f.write("\n")

print(f"Gemini CLI mis a jour : {config_path}")
EOF

echo ""
echo "=== Termine ==="
if [ "$GEMINI_OK" -eq 0 ]; then echo "Pense a installer Gemini CLI : npm install -g @google/gemini-cli"; fi
echo "Ouvre un NOUVEAU Terminal, lance 'gemini' (connexion Google au premier lancement),"
echo "puis tape /mcp : le serveur '$MCP_NAME' doit apparaitre avec ses outils."
