# Installation MCP Server Odoo pour Gemini CLI

Scripts d'installation du serveur MCP [`mcp-server-odoo`](https://pypi.org/project/mcp-server-odoo/) pour **Gemini CLI** (l'outil en ligne de commande de Google).

Adaptation Nalios du script Claude Desktop d'AMA : [AMA-Nalios/mcp-odoo-install](https://github.com/AMA-Nalios/mcp-odoo-install). Pour Claude Desktop, utiliser ce dépôt-là.

> **Gemini CLI uniquement.** L'application Gemini (web / mobile) ne peut pas lancer un serveur MCP installé sur le poste.

## Prérequis

- Un compte Google pour se connecter à Gemini CLI (connexion demandée au premier lancement).
- Un utilisateur Odoo et sa **clé API** (Odoo > profil > Sécurité du compte > Nouvelle clé API).
- L'URL, le **nom technique** de la base et la **version** d'Odoo du client.
- Pas besoin de droits administrateur. Gemini CLI (Node.js) est installé par le script s'il manque.

## Windows

1. Appuie sur `Win` + `R`, tape `powershell`, puis `Entrée`.
2. Colle cette commande dans la fenêtre PowerShell (pas dans cmd) :

```powershell
irm https://raw.githubusercontent.com/nalios-ch/mcp-odoo-install-gemini/main/install-mcp-odoo-gemini-windows.ps1 | iex
```

### Variante : URL, base et version pré-remplies pour un client

Seuls l'utilisateur et la clé API sont alors demandés. Adapter les valeurs puis coller les quatre lignes d'un coup :

```powershell
$env:ODOO_URL="https://client.odoo.com"
$env:ODOO_DB="client-db"
$env:ODOO_VERSION="18"
irm https://raw.githubusercontent.com/nalios-ch/mcp-odoo-install-gemini/main/install-mcp-odoo-gemini-windows.ps1 | iex
```

## Mac

Ouvre un Terminal et colle :

```bash
curl -LsSf https://raw.githubusercontent.com/nalios-ch/mcp-odoo-install-gemini/main/install-mcp-odoo-gemini-mac.sh | bash
```

## Vérifier

1. Ouvre un **nouveau** PowerShell / Terminal et lance `gemini`.
2. Au premier lancement, choisis la connexion avec ton compte Google.
3. Tape `/mcp` : le serveur (ex. `odoo`) doit apparaître avec ses outils (`search_records`, `get_record`…).
4. Test : *« Avec le MCP odoo, dis-moi avec quel utilisateur tu es connecté et sur quelle société. »*

Gemini CLI demande une confirmation avant chaque appel d'outil. Le script ne met pas `"trust": true`, pour garder cette confirmation sur les écritures.

## Ce que fait le script

- Installe **Gemini CLI** s'il est absent (Windows : Node.js LTS via winget puis npm ; Mac : Homebrew ou npm). Si ça échoue, la config est quand même écrite et le script indique la commande à lancer.
- Installe `uv` / `uvx` et Python 3.12, puis pré-installe `mcp-server-odoo@0.9.0`, pour que rien ne soit téléchargé au lancement de Gemini.
- Demande le nom du serveur, l'URL, la base, la version, l'utilisateur et la clé API.
- Ajoute le serveur dans `~/.gemini/settings.json` (Windows : `%USERPROFILE%\.gemini\settings.json`) :
  - les autres réglages et serveurs MCP du fichier sont conservés ;
  - l'ancien fichier est sauvegardé en `settings.json.bak-<date>` avant écriture ;
  - si le fichier existant n'est pas un JSON lisible (par exemple avec des commentaires), **rien n'est modifié** et le script l'indique.
- **Odoo 18** : ajoute automatiquement `"ODOO_RPC_TRANSPORT": "xmlrpc"`, indispensable en V18.

Relancer le script avec le **même nom** de serveur remplace l'entrée (changement de clé API). Avec un **autre nom**, il ajoute une seconde base.

## Installation manuelle

Ajouter le bloc de [`example.json`](example.json) dans la section `mcpServers` de `~/.gemini/settings.json`, en adaptant les valeurs :

- `command` : chemin complet de `uvx` (`where uvx` sous Windows, `which uvx` sur Mac). Les backslashes doivent être doublés (`\\`) dans le JSON.
- `ODOO_RPC_TRANSPORT` : **uniquement en Odoo 18**, à retirer pour les autres versions.

## Test du script Windows

```powershell
.\install-mcp-odoo-gemini-windows.ps1 -Test
```

Génère une config dans un dossier temporaire avec de fausses valeurs et vérifie : pas de BOM, JSON valide, réglages existants conservés, cas V18, fichier illisible laissé intact. La vraie config n'est pas touchée.

## Sécurité

- La clé API est stockée **en clair** dans `settings.json` : ne pas partager ce fichier. Une clé = un utilisateur = un poste.
- Gemini agit avec les **droits de l'utilisateur Odoo**. Les données lues passent par les serveurs de Google : à valider avec le client.
- Pour un usage en lecture seule, remplacer `"ODOO_YOLO": "true"` par `"ODOO_YOLO": "read"`.
