# Installation du serveur MCP Odoo (mcp-server-odoo) pour Gemini CLI
# Base sur le script Claude Desktop d'AMA : https://github.com/AMA-Nalios/mcp-odoo-install
#
# Usage : irm https://raw.githubusercontent.com/nalios-ch/mcp-odoo-install-gemini/main/install-mcp-odoo-gemini-windows.ps1 | iex
# Usage (test de la generation JSON, sans toucher a la vraie config) : .\install-mcp-odoo-gemini-windows.ps1 -Test
# Usage (URL/DB/version pre-remplies pour un client donne, seuls user + cle API sont demandes) :
#   $env:ODOO_URL="https://client.odoo.com"
#   $env:ODOO_DB="client-db"
#   $env:ODOO_VERSION="18"
#   irm https://raw.githubusercontent.com/nalios-ch/mcp-odoo-install-gemini/main/install-mcp-odoo-gemini-windows.ps1 | iex
#
# Ce que fait le script :
#  - installe Gemini CLI si absent (Node.js LTS via winget si besoin, puis npm) - non bloquant ;
#  - installe uv + Python 3.12 et pre-installe mcp-server-odoo (meme logique que le script Claude) ;
#  - ajoute le serveur dans %USERPROFILE%\.gemini\settings.json sans toucher au reste du fichier
#    (sauvegarde .bak avant ecriture, abandon si le fichier existant n'est pas un JSON lisible).
#
# Notes fiabilite Windows (reprises du script Claude) :
#  - UV_LINK_MODE=copy : evite le verrou de fichier (os error 32) lors de l'install de pywin32.
#  - Pre-install de mcp-server-odoo : Gemini CLI n'a rien a installer au lancement.
#  - Les args du serveur incluent "--python 3.12" pour taper exactement le meme cache que le pre-install.
#  - Odoo 18 : "ODOO_RPC_TRANSPORT": "xmlrpc" est ajoute automatiquement si la version est 18.

param([switch]$Test)

$McpServerPackage = "mcp-server-odoo@0.9.0"

# Force TLS 1.2 (necessaire sur Windows PowerShell 5.1)
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

function Get-GeminiSettingsPath {
    return Join-Path $env:USERPROFILE ".gemini\settings.json"
}

function Update-SessionPath {
    $machinePath = [Environment]::GetEnvironmentVariable("Path", "Machine")
    $userPath    = [Environment]::GetEnvironmentVariable("Path", "User")
    $env:Path    = "$machinePath;$userPath;$env:USERPROFILE\.local\bin;$env:LOCALAPPDATA\uv\bin;$env:ProgramFiles\nodejs;$env:APPDATA\npm"
}

# ---------- Gemini CLI (non bloquant : la config est ecrite meme si l'install echoue) ----------

function Find-Npm {
    $cmd = Get-Command npm.cmd -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    $p = Join-Path $env:ProgramFiles "nodejs\npm.cmd"
    if (Test-Path $p) { return $p }
    return $null
}

function Install-GeminiCli {
    Update-SessionPath
    if (Get-Command gemini -ErrorAction SilentlyContinue) {
        Write-Host "Gemini CLI deja installe." -ForegroundColor Green
        return $true
    }

    Write-Host "Gemini CLI non trouve, installation..."
    $npm = Find-Npm
    if (-not $npm) {
        $winget = Get-Command winget -ErrorAction SilentlyContinue
        if (-not $winget) {
            Write-Host "Node.js absent et winget indisponible." -ForegroundColor Yellow
            Write-Host "Installe Node.js LTS depuis https://nodejs.org puis lance : npm install -g @google/gemini-cli"
            return $false
        }
        Write-Host "Installation de Node.js LTS via winget (peut prendre une minute)..."
        & winget install OpenJS.NodeJS.LTS -e --silent --accept-package-agreements --accept-source-agreements | Out-Null
        Update-SessionPath
        $npm = Find-Npm
        if (-not $npm) {
            Write-Host "Node.js installe mais npm introuvable dans cette session." -ForegroundColor Yellow
            Write-Host "Ouvre un nouveau PowerShell et lance : npm install -g @google/gemini-cli"
            return $false
        }
    }

    Write-Host "Installation de Gemini CLI via npm..."
    & $npm install -g @google/gemini-cli 2>&1 | Out-Null
    Update-SessionPath
    if (Get-Command gemini -ErrorAction SilentlyContinue) {
        Write-Host "Gemini CLI installe." -ForegroundColor Green
        return $true
    }
    Write-Host "Installation de Gemini CLI non confirmee. Lance manuellement : npm install -g @google/gemini-cli" -ForegroundColor Yellow
    return $false
}

# ---------- uv / uvx (repris du script Claude) ----------

# Isolee dans sa propre fonction (parametre explicite) pour pouvoir la tester
# independamment du PATH reel de la machine (cf. Test-ConfigGeneration).
function Find-UvxInWinGetPackages {
    param([string]$LocalAppData)

    $wingetPkg = Get-ChildItem "$LocalAppData\Microsoft\WinGet\Packages" -Filter "astral-sh.uv_*" -Directory -ErrorAction SilentlyContinue |
                 Select-Object -First 1
    if ($wingetPkg) {
        $p = Join-Path $wingetPkg.FullName "uvx.exe"
        if (Test-Path $p) { return $p }
    }
    return $null
}

function Find-Uvx {
    Update-SessionPath

    $cmd = Get-Command uvx -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }

    foreach ($p in @(
        "$env:USERPROFILE\.local\bin\uvx.exe",
        "$env:LOCALAPPDATA\uv\bin\uvx.exe",
        "$env:LOCALAPPDATA\Microsoft\WinGet\Links\uvx.exe"
    )) { if (Test-Path $p) { return $p } }

    # Installe via winget : chemin non ajoute au PATH avant relance de session, on cherche dans le dossier Packages
    $p = Find-UvxInWinGetPackages -LocalAppData $env:LOCALAPPDATA
    if ($p) { return $p }

    return $null
}

function Install-Uv {
    Write-Host "uvx non trouve, installation de uv..."

    $winget = Get-Command winget -ErrorAction SilentlyContinue
    if ($winget) {
        Write-Host "winget detecte, tentative via winget..."
        & winget install astral-sh.uv -e --silent --accept-package-agreements --accept-source-agreements
        if ($LASTEXITCODE -eq 0) { Write-Host "uv installe via winget."; return $true }
    }

    Write-Host "Tentative via l'installeur officiel astral.sh..."
    # Lance dans un sous-processus pour eviter que le exit de l'installeur ferme notre session
    & powershell.exe -NoProfile -Command "(New-Object System.Net.WebClient).DownloadString('https://astral.sh/uv/install.ps1') | Invoke-Expression"
    return ($LASTEXITCODE -eq 0)
}

# Pre-installe mcp-server-odoo dans le cache uv (copy mode + retry + purge builds-v0)
function Install-McpServerOdooCache {
    param([string]$UvxPath)

    Write-Host "Pre-installation de mcp-server-odoo (30-60s, evite l'erreur pywin32 au 1er lancement)..."
    $env:UV_LINK_MODE = "copy"
    for ($i = 1; $i -le 4; $i++) {
        # --help declenche la resolution + l'install puis rend la main (pas de serveur lance)
        & $UvxPath --python 3.12 $McpServerPackage --help 2>&1 | Out-Null
        if ($LASTEXITCODE -eq 0) {
            Write-Host "mcp-server-odoo pre-installe (cache chaud)." -ForegroundColor Green
            return $true
        }
        Write-Host "  tentative $i echouee -> purge du cache builds-v0 et nouvel essai..."
        Remove-Item "$env:LOCALAPPDATA\uv\cache\builds-v0" -Recurse -Force -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 2
    }
    Write-Host "Pre-install non confirmee ; Gemini CLI reessaiera au lancement." -ForegroundColor Yellow
    return $false
}

# ---------- Ecriture de la config Gemini ----------

# Windows PowerShell 5.1 ecrit un BOM UTF-8 avec Set-Content -Encoding UTF8 : on force un UTF-8 sans BOM via .NET.
function Write-Utf8NoBom {
    param([string]$Path, [string]$Content)
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $Content, $utf8NoBom)
}

function New-ServerEntry {
    param([string]$UvxPath, [string]$Url, [string]$Db, [string]$User, [string]$ApiKey, [bool]$IsV18)

    $envBlock = [ordered]@{
        ODOO_URL               = $Url
        ODOO_DB                = $Db
        ODOO_USER              = $User
        ODOO_API_KEY           = $ApiKey
        ODOO_YOLO              = "true"
    }
    # Odoo 18 : le transport par defaut ne fonctionne pas, il faut forcer XML-RPC.
    if ($IsV18) { $envBlock["ODOO_RPC_TRANSPORT"] = "xmlrpc" }
    $envBlock["ODOO_MCP_DEFAULT_LIMIT"] = "100"
    $envBlock["ODOO_MCP_MAX_LIMIT"]     = "1000"
    # copy au lieu de hard-link : evite le verrou de fichier pywin32 (os error 32) au cas ou.
    $envBlock["UV_LINK_MODE"]           = "copy"

    return [PSCustomObject]@{
        command = $UvxPath
        # --python 3.12 : meme interpreteur que le pre-install -> cache partage, aucune reinstall au lancement.
        args    = @("--python", "3.12", $McpServerPackage)
        env     = [PSCustomObject]$envBlock
    }
}

# Renvoie $true si la config a ete ecrite.
function Update-GeminiConfig {
    param([string]$ConfigPath, [string]$McpName, [PSCustomObject]$Entry)

    $dir = Split-Path $ConfigPath
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }

    $config = [PSCustomObject]@{}
    if (Test-Path $ConfigPath) {
        $raw = (Get-Content $ConfigPath -Raw -Encoding UTF8 -ErrorAction SilentlyContinue) -as [string]
        if (-not [string]::IsNullOrWhiteSpace($raw)) {
            try { $config = $raw | ConvertFrom-Json -ErrorAction Stop }
            catch {
                # Gemini CLI tolere les commentaires dans settings.json, pas ConvertFrom-Json :
                # on n'ecrase JAMAIS un fichier qu'on ne sait pas relire.
                Write-Host "Erreur : $ConfigPath n'est pas un JSON lisible (commentaires ?). Rien n'a ete modifie." -ForegroundColor Red
                Write-Host "Ajoute le bloc a la main (voir example.json du depot) ou retire les commentaires puis relance."
                return $false
            }
            if ($config -isnot [PSCustomObject]) {
                Write-Host "Erreur : $ConfigPath ne contient pas un objet JSON. Rien n'a ete modifie." -ForegroundColor Red
                return $false
            }
        }
    }

    if ($null -eq $config.PSObject.Properties["mcpServers"] -or $config.mcpServers -isnot [PSCustomObject]) {
        if ($null -ne $config.PSObject.Properties["mcpServers"]) { $config.PSObject.Properties.Remove("mcpServers") }
        Add-Member -InputObject $config -MemberType NoteProperty -Name "mcpServers" -Value ([PSCustomObject]@{})
    }

    if ($null -ne $config.mcpServers.PSObject.Properties[$McpName]) {
        $config.mcpServers.$McpName = $Entry
    } else {
        Add-Member -InputObject $config.mcpServers -MemberType NoteProperty -Name $McpName -Value $Entry
    }

    $json = $config | ConvertTo-Json -Depth 100

    # Validation : round-trip du JSON genere avant d'ecraser la config existante
    try {
        $reparsed = $json | ConvertFrom-Json -ErrorAction Stop
        if ($reparsed.mcpServers.$McpName.command -ne $Entry.command) {
            throw "le chemin de commande ne correspond pas apres relecture du JSON"
        }
    } catch {
        Write-Host "Erreur : le JSON genere est invalide, ecriture annulee ($($_.Exception.Message))" -ForegroundColor Red
        return $false
    }

    if (Test-Path $ConfigPath) {
        $backup = "$ConfigPath.bak-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
        Copy-Item -LiteralPath $ConfigPath -Destination $backup -Force
        Write-Host "Sauvegarde de l'ancienne config : $backup"
    }

    Write-Utf8NoBom -Path $ConfigPath -Content $json
    Write-Host "Gemini CLI mis a jour : $ConfigPath"
    return $true
}

function Test-IsV18 {
    param([string]$Version)
    return ($Version -match '^\s*(v|V)?18(\.|\s*$)')
}

# ---------- Mode test ----------

function Test-ConfigGeneration {
    Write-Host "=== Test de generation (fausses infos, aucune vraie config touchee) ===" -ForegroundColor Cyan
    Write-Host ""
    $ok = $true

    $tmpRoot   = Join-Path ([System.IO.Path]::GetTempPath()) "mcp-odoo-gemini-test"
    $tmpConfig = Join-Path $tmpRoot ".gemini\settings.json"
    if (Test-Path $tmpRoot) { Remove-Item $tmpRoot -Recurse -Force }
    New-Item -ItemType Directory -Path (Split-Path $tmpConfig) -Force | Out-Null

    # Detection uvx installe via WinGet avec un utilisateur accentue (cas reel rencontre sur le script Claude)
    $fakeLocalAppData = Join-Path $tmpRoot "ClémencedeWouters\AppData\Local"
    $fakePkgDir = Join-Path $fakeLocalAppData "Microsoft\WinGet\Packages\astral-sh.uv_Microsoft.Winget.Source_8wekyb3d8bbwe"
    New-Item -ItemType Directory -Path $fakePkgDir -Force | Out-Null
    New-Item -ItemType File -Path (Join-Path $fakePkgDir "uvx.exe") -Force | Out-Null
    $uvx = Find-UvxInWinGetPackages -LocalAppData $fakeLocalAppData
    if ($uvx -ne (Join-Path $fakePkgDir "uvx.exe")) { Write-Host "Echec : detection uvx WinGet." -ForegroundColor Red; $ok = $false }
    else { Write-Host "OK : uvx detecte dans WinGet Packages (chemin accentue)." -ForegroundColor Green }

    # 1. Config existante avec d'autres reglages et un autre serveur MCP : ils doivent etre conserves
    $existing = '{"ui":{"theme":"GitHub"},"security":{"auth":{"selectedType":"oauth-personal"}},"mcpServers":{"autre":{"command":"node","args":["server.js"]}}}'
    Write-Utf8NoBom -Path $tmpConfig -Content $existing

    $entry = New-ServerEntry -UvxPath $uvx -Url "https://exemple.odoo.com" -Db "exemple-db" -User "test@exemple.com" -ApiKey "fake-api-key-1234567890" -IsV18 $true
    if (-not (Update-GeminiConfig -ConfigPath $tmpConfig -McpName "odoo" -Entry $entry)) { Write-Host "Echec : ecriture refusee." -ForegroundColor Red; $ok = $false }

    $bytes = [System.IO.File]::ReadAllBytes($tmpConfig)
    if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) { Write-Host "Echec : BOM UTF-8 present." -ForegroundColor Red; $ok = $false }
    else { Write-Host "OK : pas de BOM UTF-8." -ForegroundColor Green }

    $r = Get-Content $tmpConfig -Raw -Encoding UTF8 | ConvertFrom-Json
    $checks = @(
        @{ n = "chemin uvx relu a l'identique";        v = ($r.mcpServers.odoo.command -eq $uvx) },
        @{ n = "args --python 3.12 + version figee";   v = (($r.mcpServers.odoo.args -join " ") -eq "--python 3.12 $McpServerPackage") },
        @{ n = "UV_LINK_MODE=copy";                     v = ($r.mcpServers.odoo.env.UV_LINK_MODE -eq "copy") },
        @{ n = "V18 -> ODOO_RPC_TRANSPORT=xmlrpc";      v = ($r.mcpServers.odoo.env.ODOO_RPC_TRANSPORT -eq "xmlrpc") },
        @{ n = "autre serveur MCP conserve";            v = ($r.mcpServers.autre.command -eq "node" -and @($r.mcpServers.autre.args).Count -eq 1) },
        @{ n = "reglages ui / auth conserves";          v = ($r.ui.theme -eq "GitHub" -and $r.security.auth.selectedType -eq "oauth-personal") },
        @{ n = "sauvegarde .bak creee";                 v = [bool](Get-ChildItem (Split-Path $tmpConfig) -Filter "settings.json.bak-*") }
    )
    foreach ($c in $checks) {
        if ($c.v) { Write-Host "OK : $($c.n)." -ForegroundColor Green } else { Write-Host "Echec : $($c.n)." -ForegroundColor Red; $ok = $false }
    }

    # 2. Version 19 : pas de ODOO_RPC_TRANSPORT ; meme nom -> l'entree est remplacee
    $entry19 = New-ServerEntry -UvxPath $uvx -Url "https://exemple.odoo.com" -Db "exemple-db" -User "test@exemple.com" -ApiKey "autre-cle" -IsV18 $false
    Update-GeminiConfig -ConfigPath $tmpConfig -McpName "odoo" -Entry $entry19 | Out-Null
    $r = Get-Content $tmpConfig -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($null -eq $r.mcpServers.odoo.env.PSObject.Properties["ODOO_RPC_TRANSPORT"] -and $r.mcpServers.odoo.env.ODOO_API_KEY -eq "autre-cle") {
        Write-Host "OK : V19 sans ODOO_RPC_TRANSPORT, entree remplacee." -ForegroundColor Green
    } else { Write-Host "Echec : remplacement / V19." -ForegroundColor Red; $ok = $false }

    # 3. Fichier avec commentaires : ne doit PAS etre ecrase
    $withComments = "{`n  // commentaire`n  `"ui`": {`"theme`": `"GitHub`"}`n}"
    Write-Utf8NoBom -Path $tmpConfig -Content $withComments
    $written = Update-GeminiConfig -ConfigPath $tmpConfig -McpName "odoo" -Entry $entry19
    if (-not $written -and (Get-Content $tmpConfig -Raw) -eq $withComments) { Write-Host "OK : fichier illisible laisse intact." -ForegroundColor Green }
    else { Write-Host "Echec : un fichier illisible a ete modifie." -ForegroundColor Red; $ok = $false }

    # 4. Detection de version
    $vOk = (Test-IsV18 "18") -and (Test-IsV18 "18.0") -and (Test-IsV18 "v18") -and -not (Test-IsV18 "19") -and -not (Test-IsV18 "17.0") -and -not (Test-IsV18 "")
    if ($vOk) { Write-Host "OK : detection de la version 18." -ForegroundColor Green } else { Write-Host "Echec : detection de version." -ForegroundColor Red; $ok = $false }

    Remove-Item $tmpRoot -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host ""
    if ($ok) { Write-Host "=== Tous les tests passent ===" -ForegroundColor Green } else { Write-Host "=== Des tests ont echoue ===" -ForegroundColor Red }
}

# ---------- Installation ----------

function Main {
    Write-Host "=== Installation MCP Server Odoo pour Gemini CLI ===" -ForegroundColor Cyan
    Write-Host ""

    $configPath = Get-GeminiSettingsPath
    Write-Host "Config Gemini CLI : $configPath"
    Write-Host ""

    # 1. Gemini CLI (non bloquant)
    $geminiOk = Install-GeminiCli
    Write-Host ""

    # 2. uvx
    $uvxPath = Find-Uvx
    if (-not $uvxPath) {
        if (-not (Install-Uv)) {
            Write-Host ""
            Write-Host "Impossible d'installer uv. Essaie manuellement : winget install astral-sh.uv -e"
            return
        }
        $uvxPath = Find-Uvx
        if (-not $uvxPath) {
            Write-Host "Erreur : uvx introuvable apres installation."
            return
        }
    }
    Write-Host "uvx trouve : $uvxPath"

    Write-Host "Pre-installation de Python 3.12 via uv (peut prendre quelques instants)..."
    $uvExe = Join-Path (Split-Path $uvxPath) "uv.exe"
    if (Test-Path $uvExe) {
        & $uvExe python install 3.12 2>&1 | Out-Null
        if ($LASTEXITCODE -eq 0) { Write-Host "Python 3.12 installe." }
        else { Write-Host "Python 3.12 deja present ou telechargement ignore." }
    }
    Write-Host ""

    Install-McpServerOdooCache -UvxPath $uvxPath | Out-Null
    Write-Host ""

    # 3. Identifiants Odoo (URL / DB / version peuvent etre pre-remplies via variables d'environnement)
    $mcpName = Read-Host "Nom du serveur MCP [odoo]"
    if (-not $mcpName) { $mcpName = "odoo" }

    if ($env:ODOO_URL) { $odooUrl = $env:ODOO_URL; Write-Host "URL Odoo (pre-remplie) : $odooUrl" }
    else {
        Write-Host "URL Odoo : l'adresse de votre instance, sans /odoo ni /web (ex: https://client.odoo.com)"
        $odooUrl = Read-Host "URL Odoo"
    }
    $odooUrl = $odooUrl.Trim().TrimEnd('/')

    if ($env:ODOO_DB) { $odooDB = $env:ODOO_DB; Write-Host "Base de donnees (pre-remplie) : $odooDB" }
    else {
        Write-Host "Base de donnees : nom technique, visible dans le selecteur de base au login ou en mode debug"
        $odooDB = Read-Host "Nom de la base de donnees"
    }

    if ($env:ODOO_VERSION) { $odooVersion = $env:ODOO_VERSION; Write-Host "Version Odoo (pre-remplie) : $odooVersion" }
    else { $odooVersion = Read-Host "Version Odoo (ex: 17, 18, 19)" }
    $isV18 = Test-IsV18 $odooVersion
    if ($isV18) { Write-Host "Odoo 18 : le transport XML-RPC sera force (ODOO_RPC_TRANSPORT=xmlrpc)." }

    Write-Host ""
    Write-Host "  - Email / user : votre identifiant de connexion Odoo"
    Write-Host "  - Cle API      : Odoo > profil > Securite du compte > Nouvelle cle API"
    Write-Host ""
    $odooUser = Read-Host "Email / utilisateur Odoo"
    # Pas de -AsSecureString : la console Windows gere mal le collage en mode masque.
    $odooApiKey = (Read-Host "Cle API Odoo").Trim()
    Write-Host ""

    # 4. Config Gemini CLI
    $entry = New-ServerEntry -UvxPath $uvxPath -Url $odooUrl -Db $odooDB -User $odooUser -ApiKey $odooApiKey -IsV18 $isV18
    $written = Update-GeminiConfig -ConfigPath $configPath -McpName $mcpName -Entry $entry

    Write-Host ""
    if (-not $written) { Write-Host "=== Configuration non ecrite ===" -ForegroundColor Red; return }
    Write-Host "=== Termine ===" -ForegroundColor Green
    if (-not $geminiOk) { Write-Host "Pense a installer Gemini CLI : npm install -g @google/gemini-cli" -ForegroundColor Yellow }
    Write-Host "Ouvre un NOUVEAU PowerShell, lance 'gemini' (connexion Google au premier lancement),"
    Write-Host "puis tape /mcp : le serveur '$mcpName' doit apparaitre avec ses outils."
}

try {
    if ($Test) { Test-ConfigGeneration } else { Main }
} catch {
    Write-Host ""
    Write-Host "Erreur : $($_.Exception.Message)" -ForegroundColor Red
}
Write-Host ""
Read-Host "Appuie sur Entree pour fermer" | Out-Null
