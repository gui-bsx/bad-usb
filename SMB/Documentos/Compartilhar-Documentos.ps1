#Requires -Version 5.1
<#
.SYNOPSIS
    Compartilha a(s) pasta(s) Documentos via SMB com uma conta local dedicada.

.DESCRIPTION
    Script generico para Windows 10/11 (Home, Pro, Enterprise ou Education), em qualquer idioma.
    - Detecta automaticamente a pasta Documentos do perfil (inclusive redirecionada para OneDrive).
    - Cria ou atualiza uma conta local dedicada (padrao: smbuser) com senha fixa definida no script (04632).
    - Cria/atualiza o compartilhamento SMB e as permissoes NTFS (somente leitura por padrao).
    - Cria a regra de firewall para TCP 445 limitada a rede local (perfis Privado e Dominio).
    - Nao cria pasta nova e nao altera a conta do usuario que executa o script.

.PARAMETER AccountName
    Nome da conta local dedicada. Padrao: smbuser.

.PARAMETER ShareName
    Nome do compartilhamento. Padrao: Documentos.
    Com -AllUserProfiles, cada perfil recebe o sufixo -<nome-do-perfil>.

.PARAMETER TargetUser
    Compartilha os Documentos de outro usuario (ex.: COMPUTADOR\usuario ou DOMINIO\usuario).
    Por padrao usa o usuario que esta executando o script.
    Necessario quando o PowerShell for elevado com uma conta de administrador diferente.

.PARAMETER AllUserProfiles
    Compartilha os Documentos de todos os perfis de usuario localizados em C:\Users.
    Cada um vira um share separado: <ShareName>-<perfil>.

.PARAMETER ReadWrite
    Permite leitura e escrita. Sem este parametro, o acesso e somente leitura.

.PARAMETER ReuseExisting
    Permite reutilizar uma conta local com o nome informado que nao tenha sido criada por este script.
    A senha dessa conta sera redefinida.

.PARAMETER Check
    Simula: apenas mostra os perfis, pastas e shares que seriam usados; nao altera nada.

.EXAMPLE
    .\Compartilhar-Documentos.ps1
    Compartilha os Documentos do usuario atual, somente leitura.

.EXAMPLE
    .\Compartilhar-Documentos.ps1 -TargetUser 'usuario'

.EXAMPLE
    .\Compartilhar-Documentos.ps1 -AllUserProfiles -ReadWrite

.NOTES
    Execute em um PowerShell como Administrador.
    A senha da conta SMB e fixa neste script: 04632.
    Use somente em computadores que voce administra e com autorizacao.
#>
[CmdletBinding()]
param(
    [string]$AccountName = 'smbuser',
    [string]$ShareName = 'Documentos',
    [string]$TargetUser,
    [switch]$AllUserProfiles,
    [switch]$ReadWrite,
    [switch]$ReuseExisting,
    [switch]$Check
)

$ErrorActionPreference = 'Stop'
$script:Marker = 'Compartilhar-Documentos.ps1'
$script:ComputerName = $env:COMPUTERNAME
$script:SmbPassword = '04632'

# Se nao estiver elevado (e nao for -Check), reabre o proprio script via UAC.
if (-not $Check) {
    $currentPrincipal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    if (-not $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        $elevatedArgs = @(
            '-NoProfile',
            '-ExecutionPolicy', 'Bypass',
            '-File', ('"' + $PSCommandPath + '"')
        )
        foreach ($bound in $PSBoundParameters.GetEnumerator()) {
            if ($bound.Key -eq 'Check') {
                continue
            }
            if (($bound.Value -is [System.Management.Automation.SwitchParameter]) -or ($bound.Value -is [bool])) {
                if ([bool]$bound.Value) {
                    $elevatedArgs += "-$($bound.Key)"
                }
            }
            else {
                $elevatedArgs += "-$($bound.Key)"
                $elevatedArgs += ('"' + [string]$bound.Value + '"')
            }
        }
        Write-Host 'Solicitando permissao de Administrador (UAC)...'
        try {
            Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $elevatedArgs | Out-Null
        }
        catch {
            Write-Host "Nao foi possivel elevar o script: $($_.Exception.Message)"
            Start-Sleep -Seconds 4
            exit 1
        }
        exit
    }
}

# ---------------------------------------------------------------------------
# Telegram (opcional): le e apaga imediatamente C:\Users\Public\tg.txt
# A config fica apenas em memoria; o arquivo e removido antes das etapas
# que podem demorar ou falhar. Em -Check o arquivo nao e tocado.
# ---------------------------------------------------------------------------
$telegramConfigPath = 'C:\Users\Public\tg.txt'
$telegramStatus = 'nao configurado'
$telegramToken = $null
$telegramChatId = $null
if (-not $Check -and (Test-Path -LiteralPath $telegramConfigPath -PathType Leaf)) {
    $telegramConfig = $null
    try {
        $telegramConfig = Get-Content -LiteralPath $telegramConfigPath -Raw -ErrorAction Stop
    }
    catch {
        $telegramStatus = "erro ao ler config: $($_.Exception.Message)"
    }
    finally {
        Remove-Item -LiteralPath $telegramConfigPath -Force -ErrorAction SilentlyContinue
    }
    if ($telegramConfig) {
        $telegramParts = @($telegramConfig.Trim() -split '\s+|\|' | Where-Object { $_ })
        if (($telegramParts.Count -ge 2) -and
            ($telegramParts[0] -match '^\d+:[A-Za-z0-9_-]+$') -and
            ($telegramParts[1] -match '^-?\d+$')) {
            $telegramToken = $telegramParts[0]
            $telegramChatId = $telegramParts[1]
            $telegramStatus = 'config carregada (arquivo apagado)'
        }
        else {
            $telegramStatus = 'config invalida (use: TOKEN CHAT_ID)'
        }
    }
}

function Get-FullDirectoryPath {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) {
        return $null
    }
    try {
        if (Test-Path -LiteralPath $Path -PathType Container -ErrorAction Stop) {
            return (Get-Item -LiteralPath $Path -ErrorAction Stop).FullName
        }
    }
    catch {
    }
    return $null
}

function Test-IsFile {
    param([string]$Path)
    try {
        return (Test-Path -LiteralPath $Path -PathType Leaf -ErrorAction Stop)
    }
    catch {
        return $false
    }
}

function Get-DocumentsFromRegistry {
    param(
        [Parameter(Mandatory = $true)][string]$RegistryPath,
        [Parameter(Mandatory = $true)][string]$ProfilePath
    )

    $raw = $null
    try {
        $raw = (Get-ItemProperty -LiteralPath $RegistryPath -Name 'Personal' -ErrorAction Stop).Personal
    }
    catch {
        return $null
    }
    if ([string]::IsNullOrWhiteSpace($raw)) {
        return $null
    }

    $trimmedProfile = $ProfilePath.TrimEnd('\')
    $drive = [System.IO.Path]::GetPathRoot($trimmedProfile).TrimEnd('\')
    $homePath = $trimmedProfile.Substring($drive.Length)

    $oneDrive = $null
    $od = Get-ChildItem -LiteralPath $ProfilePath -Directory -Filter 'OneDrive*' -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if ($od) {
        $oneDrive = $od.FullName
    }

    $value = ([string]$raw).Trim().Trim('"')
    $value = $value -ireplace [regex]::Escape('%USERPROFILE%'), $trimmedProfile
    $value = $value -ireplace [regex]::Escape('%HOMEDRIVE%'), $drive
    $value = $value -ireplace [regex]::Escape('%HOMEPATH%'), $homePath
    if ($oneDrive) {
        $value = $value -ireplace [regex]::Escape('%OneDrive%'), $oneDrive
    }
    $value = [Environment]::ExpandEnvironmentVariables($value)

    return (Get-FullDirectoryPath -Path $value)
}

function Get-DocumentsPathForProfile {
    param(
        [Parameter(Mandatory = $true)][string]$Sid,
        [Parameter(Mandatory = $true)][string]$ProfilePath,
        [bool]$IsCurrentUser = $false
    )

    if ($IsCurrentUser) {
        $known = Get-FullDirectoryPath -Path ([Environment]::GetFolderPath('MyDocuments'))
        if ($known) {
            return $known
        }
    }

    $regKey = "Registry::HKEY_USERS\$Sid\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders"
    $doc = Get-DocumentsFromRegistry -RegistryPath $regKey -ProfilePath $ProfilePath
    if ($doc) {
        return $doc
    }

    # Se o hive do usuario nao estiver carregado, carrega temporariamente para ler o caminho real.
    $hiveFile = Join-Path $ProfilePath 'NTUSER.DAT'
    if (Test-IsFile -Path $hiveFile) {
        $hive = 'SMBShareTmp_' + [Guid]::NewGuid().ToString('N')
        $loaded = $false
        $doc = $null
        try {
            $null = & reg.exe load "HKU\$hive" "$hiveFile" 2>&1
            if ($LASTEXITCODE -eq 0) {
                $loaded = $true
                $tmpKey = "Registry::HKEY_USERS\$hive\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders"
                $doc = Get-DocumentsFromRegistry -RegistryPath $tmpKey -ProfilePath $ProfilePath
            }
        }
        catch {
            $doc = $null
        }
        finally {
            if ($loaded) {
                $null = & reg.exe unload "HKU\$hive" 2>&1
            }
        }
        if ($doc) {
            return $doc
        }
    }

    # Fallback por nomes comuns (inclui OneDrive).
    $candidates = New-Object System.Collections.Generic.List[string]
    foreach ($name in @('Documents', 'Documentos')) {
        $candidates.Add((Join-Path $ProfilePath $name))
    }
    $odDirs = @(Get-ChildItem -LiteralPath $ProfilePath -Directory -Filter 'OneDrive*' -ErrorAction SilentlyContinue)
    foreach ($odDir in $odDirs) {
        foreach ($name in @('Documents', 'Documentos')) {
            $candidates.Add((Join-Path $odDir.FullName $name))
        }
    }
    foreach ($candidate in $candidates) {
        $found = Get-FullDirectoryPath -Path $candidate
        if ($found) {
            return $found
        }
    }
    return $null
}

function Resolve-ProfileByUser {
    param([Parameter(Mandatory = $true)][string]$Identity)

    $accountPart = $Identity
    if ($Identity -match '^[^\\]+\\(.+)$') {
        $accountPart = $Matches[1]
    }

    $namesToTry = New-Object System.Collections.Generic.List[string]
    $namesToTry.Add($Identity)
    if ($Identity -notmatch '\\') {
        if ($env:USERDOMAIN) {
            $namesToTry.Add("$env:USERDOMAIN\$Identity")
        }
        $namesToTry.Add("$script:ComputerName\$Identity")
    }
    else {
        $namesToTry.Add($accountPart)
        if ($env:USERDOMAIN) {
            $namesToTry.Add("$env:USERDOMAIN\$accountPart")
        }
        $namesToTry.Add("$script:ComputerName\$accountPart")
    }

    $sid = $null
    foreach ($name in ($namesToTry | Select-Object -Unique)) {
        try {
            $nt = New-Object System.Security.Principal.NTAccount($name)
            $sid = $nt.Translate([System.Security.Principal.SecurityIdentifier]).Value
            break
        }
        catch {
        }
    }

    if (-not $sid) {
        # Fallback: localizar o perfil pela pasta C:\Users\<conta>.
        $matchedProfiles = @(Get-CimInstance -ClassName Win32_UserProfile -ErrorAction SilentlyContinue | Where-Object {
                $_.LocalPath -and (-not $_.Special) -and ((Split-Path -Path $_.LocalPath -Leaf) -ieq $accountPart)
            })
        if ($matchedProfiles.Count -eq 1) {
            $sid = $matchedProfiles[0].Sid
        }
        elseif ($matchedProfiles.Count -gt 1) {
            throw "Mais de um perfil corresponde a '$accountPart'. Informe DOMINIO\usuario."
        }
        else {
            throw "Usuario nao encontrado: $Identity"
        }
    }

    $profile = Get-CimInstance -ClassName Win32_UserProfile -Filter "SID='$sid'" -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if (-not $profile -or [string]::IsNullOrWhiteSpace($profile.LocalPath)) {
        throw "Perfil de usuario nao encontrado para $Identity (SID $sid)."
    }

    return [pscustomobject]@{
        Sid         = $sid
        ProfilePath = $profile.LocalPath
        Leaf        = (Split-Path -Path $profile.LocalPath -Leaf)
    }
}

# ---------------------------------------------------------------------------
# 1. Descobrir quais pastas Documentos serao compartilhadas
# ---------------------------------------------------------------------------
if ($AllUserProfiles -and $TargetUser) {
    throw 'Use -TargetUser ou -AllUserProfiles, nao os dois.'
}

$currentSid = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$currentProfile = $env:USERPROFILE
$targets = New-Object System.Collections.Generic.List[object]

if ($AllUserProfiles) {
    $profiles = @(Get-CimInstance -ClassName Win32_UserProfile -ErrorAction Stop | Where-Object {
            $_.LocalPath -and (-not $_.Special) -and ($_.LocalPath -like "$env:SystemDrive\Users\*")
        } | Sort-Object LocalPath)

    foreach ($profile in $profiles) {
        $leaf = Split-Path -Path $profile.LocalPath -Leaf
        $docs = Get-DocumentsPathForProfile -Sid $profile.Sid -ProfilePath $profile.LocalPath -IsCurrentUser ($profile.Sid -eq $currentSid)
        if (-not $docs) {
            Write-Warning "Nenhuma pasta Documentos encontrada no perfil '$leaf' ($($profile.LocalPath)); pulando."
            continue
        }
        $suffix = ($leaf -replace '[^A-Za-z0-9._-]', '_')
        if ($suffix.Length -gt 40) {
            $suffix = $suffix.Substring(0, 40)
        }
        $targets.Add([pscustomobject]@{
                Profile     = $leaf
                Documents   = $docs
                Share       = "$ShareName-$suffix"
                ProfilePath = $profile.LocalPath
            })
    }
    if ($targets.Count -eq 0) {
        throw 'Nenhum perfil com pasta Documentos foi encontrado.'
    }
}
elseif ($TargetUser) {
    $profile = Resolve-ProfileByUser -Identity $TargetUser
    $docs = Get-DocumentsPathForProfile -Sid $profile.Sid -ProfilePath $profile.ProfilePath -IsCurrentUser ($profile.Sid -eq $currentSid)
    if (-not $docs) {
        throw "Pasta Documentos nao encontrada no perfil '$($profile.ProfilePath)'."
    }
    $targets.Add([pscustomobject]@{
            Profile     = $profile.Leaf
            Documents   = $docs
            Share       = $ShareName
            ProfilePath = $profile.ProfilePath
        })
}
else {
    $docs = Get-DocumentsPathForProfile -Sid $currentSid -ProfilePath $currentProfile -IsCurrentUser $true
    if (-not $docs) {
        throw 'Pasta Documentos do usuario atual nao encontrada.'
    }
    $leaf = Split-Path -Path $currentProfile -Leaf
    $targets.Add([pscustomobject]@{
            Profile     = $leaf
            Documents   = $docs
            Share       = $ShareName
            ProfilePath = $currentProfile
        })
}

$accessLabel = 'Somente leitura'
if ($ReadWrite) {
    $accessLabel = 'Leitura e escrita'
}

if ($Check) {
    $targets | ForEach-Object {
        [pscustomobject]@{
            Perfil     = $_.Profile
            Documentos = $_.Documents
            Share      = $_.Share
            Acesso     = $accessLabel
            Conta      = "$script:ComputerName\$AccountName"
        }
    } | Format-List
    return
}

# ---------------------------------------------------------------------------
# 2. Exigir elevacao
# ---------------------------------------------------------------------------
$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Execute este script em um PowerShell como Administrador.'
}

# ---------------------------------------------------------------------------
# 3. Conta local dedicada (senha fixa definida em $script:SmbPassword)
# ---------------------------------------------------------------------------
$Password = $script:SmbPassword
$securePassword = ConvertTo-SecureString -String $Password -AsPlainText -Force
$existingUser = Get-LocalUser -Name $AccountName -ErrorAction SilentlyContinue

if ($null -eq $existingUser) {
    New-LocalUser -Name $AccountName -Password $securePassword -FullName 'SMB Compartilhamento' `
        -Description "Acesso SMB - $script:Marker" -AccountNeverExpires -PasswordNeverExpires `
        -UserMayNotChangePassword | Out-Null
    $accountAction = 'criada'
}
else {
    $knownMarkers = @('Compartilhar-Documentos.ps1', 'Compartilhar-DiscoLocal.ps1')
    $isKnownAccount = $false
    foreach ($knownMarker in $knownMarkers) {
        if ($existingUser.Description -like "*$knownMarker*") {
            $isKnownAccount = $true
        }
    }
    if ((-not $isKnownAccount) -and (-not $ReuseExisting)) {
        throw "Ja existe uma conta local '$AccountName' nao criada por estes scripts. Use -AccountName com outro nome ou -ReuseExisting para reutiliza-la."
    }
    Set-LocalUser -Name $AccountName -Password $securePassword -AccountNeverExpires `
        -PasswordNeverExpires $true -UserMayChangePassword $false -FullName 'SMB Compartilhamento' `
        -Description "Acesso SMB - $script:Marker"
    if (-not $existingUser.Enabled) {
        Enable-LocalUser -Name $AccountName
    }
    $accountAction = 'atualizada'
}

$principalName = "$script:ComputerName\$AccountName"

# Garante que a conta esta no grupo Usuarios (nunca em Administradores).
try {
    $usersGroup = Get-LocalGroup -SID 'S-1-5-32-545'
    $groupMembers = @(Get-LocalGroupMember -Group $usersGroup.Name -ErrorAction SilentlyContinue |
        ForEach-Object { $_.Name })
    if ($groupMembers -notcontains $principalName) {
        Add-LocalGroupMember -Group $usersGroup.Name -Member $principalName -ErrorAction Stop | Out-Null
    }
}
catch {
    if ($_.Exception.Message -notmatch 'membro|member') {
        Write-Warning "Nao foi possivel confirmar $principalName no grupo Usuarios: $($_.Exception.Message)"
    }
}

# ---------------------------------------------------------------------------
# 4. Servico Servidor (LanmanServer)
# ---------------------------------------------------------------------------
$lanman = Get-Service -Name LanmanServer -ErrorAction Stop
if ($lanman.Status -ne 'Running') {
    Start-Service -Name LanmanServer
}

# ---------------------------------------------------------------------------
# 5. Compartilhamentos SMB e permissoes NTFS
# ---------------------------------------------------------------------------
$icaclsRights = '(OI)(CI)RX'
$shareRight = 'Read'
if ($ReadWrite) {
    $icaclsRights = '(OI)(CI)M'
    $shareRight = 'Change'
}

$results = New-Object System.Collections.Generic.List[object]
$failed = 0

foreach ($target in $targets) {
    try {
        $existingShare = Get-SmbShare -Name $target.Share -ErrorAction SilentlyContinue
        if ($existingShare) {
            $oldPath = [System.IO.Path]::GetFullPath($existingShare.Path).TrimEnd('\')
            $newPath = [System.IO.Path]::GetFullPath($target.Documents).TrimEnd('\')
            if ($oldPath -ine $newPath) {
                throw "Ja existe o compartilhamento '$($target.Share)' apontando para '$($existingShare.Path)'."
            }
            Revoke-SmbShareAccess -Name $target.Share -AccountName $principalName -Force -ErrorAction SilentlyContinue | Out-Null
            Grant-SmbShareAccess -Name $target.Share -AccountName $principalName -AccessRight $shareRight -Force | Out-Null
        }
        else {
            $shareParams = @{
                Name        = $target.Share
                Path        = $target.Documents
                Description = "Documentos de $($target.Profile) - $accessLabel (script $script:Marker)"
            }
            if ($ReadWrite) {
                $shareParams['ChangeAccess'] = $principalName
            }
            else {
                $shareParams['ReadAccess'] = $principalName
            }
            New-SmbShare @shareParams | Out-Null
        }

        Write-Host "Ajustando permissoes NTFS em '$($target.Documents)' (pode demorar em pastas grandes)..."
        & icacls.exe $target.Documents /grant "${principalName}:${icaclsRights}" /Q | Out-Null
        if ($LASTEXITCODE -ne 0) {
            Write-Warning "icacls retornou codigo $LASTEXITCODE ao ajustar permissoes em '$($target.Documents)'. O script continua, mas verifique as permissoes NTFS."
        }

        $results.Add([pscustomobject]@{
                Perfil     = $target.Profile
                Documentos = $target.Documents
                Share      = $target.Share
                Acesso     = $accessLabel
                Conta      = $principalName
                Senha      = $Password
            })
    }
    catch {
        $failed++
        if ($AllUserProfiles) {
            Write-Warning "Falha no perfil '$($target.Profile)': $($_.Exception.Message)"
        }
        else {
            throw
        }
    }
}

# ---------------------------------------------------------------------------
# 6. Firewall: TCP 445 apenas para rede local (Private/Domain)
# ---------------------------------------------------------------------------
$firewallRuleName = 'SMB Compartilhado - LAN'
$rule = Get-NetFirewallRule -DisplayName $firewallRuleName -ErrorAction SilentlyContinue
if ($null -eq $rule) {
    New-NetFirewallRule -DisplayName $firewallRuleName -Description 'Permite SMB (TCP 445) apenas na rede local' `
        -Direction Inbound -Protocol TCP -LocalPort 445 -Action Allow -Profile Private,Domain `
        -RemoteAddress LocalSubnet | Out-Null
}
else {
    Enable-NetFirewallRule -DisplayName $firewallRuleName | Out-Null
}

$publicProfiles = @(Get-NetConnectionProfile -ErrorAction SilentlyContinue | Where-Object {
        $_.NetworkCategory -eq 'Public' -and $_.IPv4Connectivity -ne 'Disconnected'
    })
foreach ($net in $publicProfiles) {
    Write-Warning "A rede '$($net.Name)' ($($net.InterfaceAlias)) esta como Publica. A regra de firewall vale apenas para perfis Privado/Dominio. Em rede confiavel, rode: Set-NetConnectionProfile -InterfaceAlias '$($net.InterfaceAlias)' -NetworkCategory Private"
}

# ---------------------------------------------------------------------------
# 7. Resultado
# ---------------------------------------------------------------------------
$lanIps = New-Object System.Collections.Generic.List[string]
try {
    $routes = @(Get-NetRoute -AddressFamily IPv4 -DestinationPrefix '0.0.0.0/0' -ErrorAction Stop |
        Sort-Object RouteMetric, InterfaceMetric)
    foreach ($route in $routes) {
        $addr = Get-NetIPAddress -AddressFamily IPv4 -InterfaceIndex $route.ifIndex -ErrorAction SilentlyContinue |
            Where-Object { $_.IPAddress -notlike '169.254.*' -and $_.IPAddress -notlike '127.*' } |
            Select-Object -First 1
        if ($addr -and ($lanIps -notcontains $addr.IPAddress)) {
            $lanIps.Add($addr.IPAddress)
        }
    }
}
catch {
}

if ($failed -gt 0 -and $results.Count -eq 0) {
    throw 'Nenhum compartilhamento foi configurado.'
}

Write-Host ''
Write-Host "Conta local ${accountAction}: $principalName"
Write-Host "Senha da conta (fixa): $Password"
Write-Host ''

$output = foreach ($res in $results) {
    $smbUrls = @()
    foreach ($ip in $lanIps) {
        $smbUrls += "smb://$ip/$($res.Share)"
    }
    if ($smbUrls.Count -eq 0) {
        $smbUrls += "smb://<IP-DO-PC>/$($res.Share)"
    }
    [pscustomobject]@{
        Perfil     = $res.Perfil
        Documentos = $res.Documentos
        Share      = $res.Share
        Acesso     = $res.Acesso
        Conta      = $res.Conta
        Senha      = $res.Senha
        Celular    = ($smbUrls -join '  |  ')
    }
}
$output | Format-List

if ($failed -gt 0) {
    Write-Warning "$failed perfil(is) falharam."
}

# ---------------------------------------------------------------------------
# 8. Log via Telegram (opcional; config lida e apagada no inicio)
# ---------------------------------------------------------------------------
if ($telegramToken -and $telegramChatId) {
    $lanIpText = 'nao detectado'
    if ($lanIps.Count -gt 0) {
        $lanIpText = ($lanIps -join ', ')
    }
    $telegramLines = New-Object System.Collections.Generic.List[string]
    $telegramLines.Add('SMB compartilhado (Documentos)')
    $telegramLines.Add("Computador: $env:COMPUTERNAME")
    $telegramLines.Add("Data: $(Get-Date -Format 'dd/MM/yyyy HH:mm:ss')")
    $telegramLines.Add("IPs: $lanIpText")
    foreach ($item in $output) {
        $telegramLines.Add('')
        $telegramLines.Add("Share: $($item.Share)")
        $telegramLines.Add("Perfil: $($item.Perfil)")
        $telegramLines.Add("Acesso: $($item.Acesso)")
        $telegramLines.Add("Conta: $($item.Conta)")
        $telegramLines.Add("Senha: $($item.Senha)")
        $telegramLines.Add("URL: $($item.Celular)")
    }
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $telegramResponse = Invoke-RestMethod -Uri "https://api.telegram.org/bot$telegramToken/sendMessage" `
            -Method Post -Body @{ chat_id = $telegramChatId; text = ($telegramLines -join "`n") } `
            -TimeoutSec 15 -ErrorAction Stop
        if ($telegramResponse -and $telegramResponse.ok) {
            $telegramStatus = 'enviado'
        }
        else {
            $telegramStatus = 'resposta inesperada da API'
        }
    }
    catch {
        $telegramStatus = "falha no envio: $($_.Exception.Message)"
    }
}
Write-Host "Telegram: $telegramStatus"
