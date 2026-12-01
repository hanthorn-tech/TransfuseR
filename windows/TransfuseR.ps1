<#
  TransfuseR for Windows (stand-alone). Runs everything on this computer, for this Windows user, with no Docker and no
  administrator rights: PostgreSQL, the sign-in service (Keycloak, on a bundled Java), the web application (a bundled
  Node.js), and the dashboard, reports and import service on the R already installed on this computer.

    TransfuseR.ps1 -Action setup    install (or update) into %LOCALAPPDATA%\TransfuseR and load the data file
    TransfuseR.ps1 -Action start    start everything and open the browser
    TransfuseR.ps1 -Action stop     stop everything
    TransfuseR.ps1 -Action status   show what is running

  Every service listens on 127.0.0.1 only: nothing is reachable from the network. Settings that are secrets (database
  passwords, the sign-in client secret) are kept encrypted for this Windows user (DPAPI).
  Written for Windows PowerShell 5.1 (built into Windows 10 and 11). Keep this file ASCII only.
#>
[CmdletBinding()]
param(
  [ValidateSet('setup', 'start', 'stop', 'status')][string]$Action = 'start',
  [string]$DataFile,
  [switch]$ReplaceData,
  [switch]$NoBrowser
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
Set-StrictMode -Version 2

$Here = Split-Path -Parent $MyInvocation.MyCommand.Path
$Dest = Join-Path $env:LOCALAPPDATA 'TransfuseR'
$AppDir = Join-Path $Dest 'app'
$Tools = Join-Path $Dest 'tools'
$Data = Join-Path $Dest 'data'
$PgData = Join-Path $Data 'pgdata'
$Logs = Join-Path $Data 'logs'
$RLib = Join-Path $Data 'Rlib'
$SettingsFile = Join-Path $Data 'settings.json'
$Ports = [ordered]@{ db = 5433; signin = 8180; web = 3101; dashboard = 3939; import = 3840 }
$WebUrl = "http://127.0.0.1:$($Ports.web)"
$RPackages = @('shiny', 'bslib', 'ggplot2', 'plotly', 'DT', 'DBI', 'RPostgres', 'jsonlite', 'openssl', 'httpuv', 'htmltools',
               'knitr', 'rmarkdown', 'png', 'curl', 'tinytex')

function Say([string]$Text) { Write-Host $Text }
function Step([string]$Text) { Write-Host ''; Write-Host "== $Text" -ForegroundColor Cyan }
function Fail([string]$Text) { Write-Host ''; Write-Host $Text -ForegroundColor Red; exit 1 }

# ------------------------------------------------------------------ secrets (DPAPI, this Windows user only)
Add-Type -AssemblyName System.Security
function Protect([string]$Plain) {
  $b = [Text.Encoding]::UTF8.GetBytes($Plain)
  [Convert]::ToBase64String([Security.Cryptography.ProtectedData]::Protect($b, $null, 'CurrentUser'))
}
function Unprotect([string]$Cipher) {
  $b = [Security.Cryptography.ProtectedData]::Unprotect([Convert]::FromBase64String($Cipher), $null, 'CurrentUser')
  [Text.Encoding]::UTF8.GetString($b)
}
function New-Secret([int]$Bytes = 24) {
  $b = New-Object byte[] $Bytes
  $rng = [Security.Cryptography.RandomNumberGenerator]::Create(); $rng.GetBytes($b); $rng.Dispose()
  -join ($b | ForEach-Object { $_.ToString('x2') })
}
function Read-Settings {
  if (-not (Test-Path $SettingsFile)) { Fail 'TransfuseR is not set up yet. Run "Setup TransfuseR.cmd" first.' }
  $raw = Get-Content -Raw -Path $SettingsFile | ConvertFrom-Json
  $s = @{}
  foreach ($p in $raw.PSObject.Properties) { $s[$p.Name] = $p.Value }
  foreach ($k in @($s.Keys)) { if ($k -like 'secret_*') { $s[$k.Substring(7)] = Unprotect $s[$k]; $s.Remove($k) } }
  $s
}
function Save-Settings([hashtable]$Plain, [string[]]$SecretKeys) {
  $out = [ordered]@{}
  foreach ($k in ($Plain.Keys | Sort-Object)) {
    if ($SecretKeys -contains $k) { $out["secret_$k"] = Protect ([string]$Plain[$k]) } else { $out[$k] = $Plain[$k] }
  }
  ($out | ConvertTo-Json) | Set-Content -Path $SettingsFile -Encoding UTF8
}

# ------------------------------------------------------------------ the encrypted data file
# Format (scripts/windows-data.sh): "TFRDATA1" | salt (16) | iv (16) | iterations (4, big endian) | AES-256-CBC ciphertext |
# HMAC-SHA256 (32) over everything before it. Keys: PBKDF2-HMAC-SHA256(passphrase, salt, iterations) -> 64 bytes,
# the first 32 encrypt, the last 32 authenticate. A wrong passphrase fails the HMAC before anything is decrypted.
function Open-DataFile([string]$Path, [string]$Passphrase, [string]$OutZip) {
  $all = [IO.File]::ReadAllBytes($Path)
  if ($all.Length -lt 100 -or [Text.Encoding]::ASCII.GetString($all, 0, 8) -ne 'TFRDATA1') { Fail "$Path is not a TransfuseR data file." }
  $salt = $all[8..23]; $iv = $all[24..39]
  $iter = ([int]$all[40] -shl 24) -bor ([int]$all[41] -shl 16) -bor ([int]$all[42] -shl 8) -bor [int]$all[43]
  $bodyLen = $all.Length - 44 - 32
  $kdf = New-Object Security.Cryptography.Rfc2898DeriveBytes($Passphrase, [byte[]]$salt, $iter, [Security.Cryptography.HashAlgorithmName]::SHA256)
  $keys = $kdf.GetBytes(64); $kdf.Dispose()
  $hmac = New-Object Security.Cryptography.HMACSHA256 (, [byte[]]$keys[32..63])
  $mac = $hmac.ComputeHash($all, 0, $all.Length - 32); $hmac.Dispose()
  $diff = 0; for ($i = 0; $i -lt 32; $i++) { $diff = $diff -bor ($mac[$i] -bxor $all[$all.Length - 32 + $i]) }
  if ($diff -ne 0) { Fail 'The passphrase is not right, or the data file is damaged.' }
  $aes = [Security.Cryptography.Aes]::Create()
  $aes.Mode = 'CBC'; $aes.Padding = 'PKCS7'; $aes.Key = [byte[]]$keys[0..31]; $aes.IV = [byte[]]$iv
  $dec = $aes.CreateDecryptor()
  $plain = $dec.TransformFinalBlock($all, 44, $bodyLen)
  $dec.Dispose(); $aes.Dispose()
  [IO.File]::WriteAllBytes($OutZip, $plain)
}

# ------------------------------------------------------------------ helpers
function Find-Rscript {
  $candidates = @()
  foreach ($hive in @('HKCU:\Software\R-core\R', 'HKLM:\Software\R-core\R')) {
    try { $p = (Get-ItemProperty -Path $hive -ErrorAction Stop).InstallPath; if ($p) { $candidates += (Join-Path $p 'bin\Rscript.exe') } } catch { }
  }
  foreach ($root in @("$env:ProgramFiles\R", "$env:LOCALAPPDATA\Programs\R")) {
    if (Test-Path $root) { $candidates += (Get-ChildItem -Path $root -Directory | Sort-Object Name -Descending | ForEach-Object { Join-Path $_.FullName 'bin\Rscript.exe' }) }
  }
  $cmd = Get-Command Rscript.exe -ErrorAction SilentlyContinue
  if ($cmd) { $candidates += $cmd.Source }
  foreach ($c in $candidates) { if (Test-Path $c) { return $c } }
  return $null
}
function Port-Open([int]$Port) {
  $c = New-Object Net.Sockets.TcpClient
  try { $iar = $c.BeginConnect('127.0.0.1', $Port, $null, $null); $ok = $iar.AsyncWaitHandle.WaitOne(400); if ($ok) { $c.EndConnect($iar) }; return $ok -and $c.Connected } catch { return $false } finally { $c.Close() }
}
function Wait-Url([string]$Url, [int]$Seconds, [string]$What) {
  $deadline = (Get-Date).AddSeconds($Seconds)
  while ((Get-Date) -lt $deadline) {
    try { $r = Invoke-WebRequest -Uri $Url -UseBasicParsing -TimeoutSec 5 -MaximumRedirection 0 -ErrorAction Stop; if ($r.StatusCode -lt 500) { return } }
    catch { if ($_.Exception.Response -and [int]$_.Exception.Response.StatusCode -lt 500) { return } }
    Start-Sleep -Seconds 2
  }
  Fail "$What did not start within $Seconds seconds. See the logs in $Logs."
}
function Quote([string]$s) { '"' + $s + '"' }
function RPath([string]$p) { $p.Replace('\', '/') }
function Pg([string]$exe) { Join-Path $Tools "pgsql\bin\$exe" }

# Start a program hidden, with its own environment variables, its output in the logs, and remember its process ID.
function Start-Hidden([string]$Name, [string]$Exe, [string[]]$Arguments, [hashtable]$Env, [string]$WorkDir) {
  $saved = @{}
  foreach ($k in $Env.Keys) { $saved[$k] = [Environment]::GetEnvironmentVariable($k, 'Process'); [Environment]::SetEnvironmentVariable($k, [string]$Env[$k], 'Process') }
  try {
    $p = Start-Process -FilePath $Exe -ArgumentList $Arguments -WorkingDirectory $WorkDir -WindowStyle Hidden -PassThru `
      -RedirectStandardOutput (Join-Path $Logs "$Name.log") -RedirectStandardError (Join-Path $Logs "$Name.err.log")
  } finally {
    foreach ($k in $saved.Keys) { [Environment]::SetEnvironmentVariable($k, $saved[$k], 'Process') }
  }
  Set-Content -Path (Join-Path $Data "$Name.pid") -Value $p.Id
}
function Stop-Named([string]$Name) {
  $f = Join-Path $Data "$Name.pid"
  if (-not (Test-Path $f)) { return }
  $id = (Get-Content $f | Select-Object -First 1).Trim()
  if ($id) { & taskkill.exe /PID $id /T /F 2>$null | Out-Null }
  Remove-Item $f -Force -ErrorAction SilentlyContinue
}

function Common-Env([hashtable]$s) {
  @{
    PGHOST = '127.0.0.1'; PGPORT = [string]$Ports.db; PGDATABASE = 'transfuser'
    R_LIBS_USER = $RLib; R_LIBS = $RLib
    TRANSFUSER_BUILD = $s.build; TRANSFUSER_TIME_ZONE = $s.time_zone
    TRANSFUSER_R_DIR = (RPath (Join-Path $AppDir 'r\R')); TRANSFUSER_IMPORT_DIR = (RPath (Join-Path $AppDir 'r\import'))
    TRANSFUSER_TILE_CACHE = (RPath (Join-Path $Data 'tiles'))
    RSTUDIO_PANDOC = (Join-Path $Tools 'pandoc')
    PATH = ((Join-Path $Tools 'pandoc') + ';' + (Join-Path $Tools 'TinyTeX\bin\windows') + ';' + $env:PATH)
  }
}

# ------------------------------------------------------------------ start / stop / status
function Start-Db {
  if (Port-Open $Ports.db) { return }
  & (Pg 'pg_ctl.exe') start -D $PgData -l (Join-Path $Logs 'postgres.log') -w -t 60 | Out-Null
  if ($LASTEXITCODE -ne 0) { Fail "The database did not start. See $Logs\postgres.log." }
}

function Start-All {
  $s = Read-Settings
  $rscript = $s.rscript
  if (-not (Test-Path $rscript)) { $rscript = Find-Rscript; if (-not $rscript) { Fail 'R was not found. Install R (https://cran.r-project.org) and run setup again.' } }
  New-Item -ItemType Directory -Force -Path $Logs | Out-Null
  $env:PGPASSWORD = $null
  Step 'Starting the database'
  Start-Db

  if (-not (Port-Open $Ports.signin)) {
    Step 'Starting the sign-in service (the first start takes a minute or two)'
    $kcEnv = @{
      JAVA_HOME = (Join-Path $Tools 'jre'); KC_DB = 'postgres'
      KC_DB_URL = "jdbc:postgresql://127.0.0.1:$($Ports.db)/keycloak"; KC_DB_USERNAME = $s.db_owner; KC_DB_PASSWORD = $s.db_owner_password
      KC_HOSTNAME = "http://127.0.0.1:$($Ports.signin)"; KC_HTTP_HOST = '127.0.0.1'; KC_HTTP_PORT = [string]$Ports.signin
      KC_HTTP_ENABLED = 'true'; KC_HOSTNAME_BACKCHANNEL_DYNAMIC = 'true'
    }
    $kc = Join-Path $Tools 'keycloak\bin\kc.bat'
    Start-Hidden 'signin' (Join-Path $env:SystemRoot 'System32\cmd.exe') @('/d', '/c', ('"' + (Quote $kc) + ' start-dev"')) $kcEnv (Join-Path $Tools 'keycloak')
  }
  Wait-Url "http://127.0.0.1:$($Ports.signin)/realms/transfuser/.well-known/openid-configuration" 300 'The sign-in service'

  $common = Common-Env $s
  if (-not (Port-Open $Ports.import)) {
    Step 'Starting the import service'
    $e = $common.Clone()
    $e.PGUSER = $s.db_owner; $e.PGPASSWORD = $s.db_owner_password
    $e.IMPORT_TOKEN = $s.import_token; $e.IMPORT_HOST = '127.0.0.1'; $e.IMPORT_PORT = [string]$Ports.import
    $e.TRANSFUSER_UPLOAD_DIR = (RPath (Join-Path $Data 'uploads'))
    Start-Hidden 'import' $rscript @((Quote (Join-Path $AppDir 'r\import\service.R'))) $e (Join-Path $AppDir 'r\import')
  }
  if (-not (Port-Open $Ports.dashboard)) {
    Step 'Starting the dashboard'
    $e = $common.Clone()
    $e.PGUSER = 'transfuser_report'; $e.PGPASSWORD = $s.db_report_password; $e.TRANSFUSER_WEB_URL = $WebUrl
    $expr = "shiny::runApp('" + (RPath (Join-Path $AppDir 'shiny')) + "', host = '127.0.0.1', port = $($Ports.dashboard), launch.browser = FALSE)"
    Start-Hidden 'dashboard' $rscript @('-e', (Quote $expr)) $e (Join-Path $AppDir 'shiny')
  }
  if (-not (Port-Open $Ports.web)) {
    Step 'Starting the web application'
    $e = @{
      NODE_ENV = 'production'; NEXT_TELEMETRY_DISABLED = '1'; PORT = [string]$Ports.web; HOSTNAME = '127.0.0.1'
      DATABASE_URL = "postgres://transfuser_app:$($s.db_app_password)@127.0.0.1:$($Ports.db)/transfuser"
      OIDC_ISSUER = "http://127.0.0.1:$($Ports.signin)/realms/transfuser"; OIDC_CLIENT_ID = $s.oidc_client_id; OIDC_CLIENT_SECRET = $s.oidc_client_secret
      NEXTAUTH_URL = $WebUrl; NEXTAUTH_SECRET = $s.nextauth_secret; DASHBOARD_URL = "http://127.0.0.1:$($Ports.dashboard)"
      IDP_MANAGEMENT = 'keycloak'; IDP_ADMIN_URL = ''; BOOTSTRAP_ADMIN_USERNAME = ''; TRANSFUSER_BUILD = $s.build
      IMPORT_URL = "http://127.0.0.1:$($Ports.import)"; IMPORT_TOKEN = $s.import_token
    }
    Start-Hidden 'web' (Join-Path $Tools 'node\node.exe') @('server.js') $e (Join-Path $AppDir 'web')
  }
  Wait-Url "http://127.0.0.1:$($Ports.import)/" 120 'The import service'
  Wait-Url "http://127.0.0.1:$($Ports.dashboard)/" 180 'The dashboard'
  Wait-Url "$WebUrl/login" 120 'The web application'
  Step "TransfuseR is running: $WebUrl"
  if (-not $NoBrowser) { Start-Process $WebUrl }
}

function Stop-All {
  Step 'Stopping TransfuseR'
  foreach ($n in @('web', 'dashboard', 'import', 'signin')) { Stop-Named $n }
  if (Test-Path (Join-Path $PgData 'postmaster.pid')) { & (Pg 'pg_ctl.exe') stop -D $PgData -m fast -w | Out-Null }
  Say 'TransfuseR is stopped. Your data is kept.'
}

function Show-Status {
  Say "TransfuseR in $Dest"
  foreach ($k in $Ports.Keys) {
    $state = if (Port-Open $Ports[$k]) { 'running' } else { 'stopped' }
    Say ('  {0,-10} 127.0.0.1:{1,-5} {2}' -f $k, $Ports[$k], $state)
  }
  if (Test-Path $SettingsFile) { $s = Read-Settings; Say "  version    $($s.build)" }
  Say "  logs       $Logs"
}

# ------------------------------------------------------------------ setup
function Setup {
  Step 'Checking this computer'
  if (-not [Environment]::Is64BitOperatingSystem) { Fail 'TransfuseR needs 64-bit Windows.' }
  $payload = Join-Path $Here 'payload'
  if (-not (Test-Path (Join-Path $payload 'app.zip'))) { Fail "Run setup from the unzipped TransfuseR package folder (payload\app.zip was not found next to this script)." }
  $rscript = Find-Rscript
  if (-not $rscript) { Fail 'R was not found. Install R for Windows from https://cran.r-project.org, then run setup again.' }
  $rver = (& $rscript --vanilla -e "cat(as.character(getRversion()))" 2>$null)
  Say "  R $rver ($rscript)"
  if ([version]$rver -lt [version]'4.3.0') { Fail "TransfuseR needs R 4.3 or later; this computer has R $rver." }
  $drive = (Get-Item $env:LOCALAPPDATA).PSDrive
  if ($drive.Free -lt 4GB) { Fail "TransfuseR needs about 4 GB of free disk space on $($drive.Name):." }
  $running = (Test-Path $SettingsFile) -and (Port-Open $Ports.web)
  if ($running) { Stop-All }
  foreach ($k in $Ports.Keys) { if (Port-Open $Ports[$k]) { Fail "Port $($Ports[$k]) on this computer is already in use by another program; TransfuseR needs it for its $k." } }

  $haveData = Test-Path (Join-Path $PgData 'PG_VERSION')
  if ($haveData -and -not $ReplaceData) { Say '  TransfuseR is already set up here: the programs are updated and your data is kept.' }

  Step "Installing into $Dest"
  Get-ChildItem -Path $Here -Recurse -File | Unblock-File -ErrorAction SilentlyContinue
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  New-Item -ItemType Directory -Force -Path $Dest, $Data, $Logs, $RLib | Out-Null
  foreach ($part in @('app', 'tools')) {
    $target = Join-Path $Dest $part
    if (Test-Path $target) { Remove-Item -Recurse -Force $target }
    Say "  unpacking $part.zip"
    [IO.Compression.ZipFile]::ExtractToDirectory((Join-Path $payload "$part.zip"), $Dest)
  }
  foreach ($f in @('TransfuseR.ps1', 'Start TransfuseR.cmd', 'Stop TransfuseR.cmd', 'TransfuseR status.cmd', 'README.txt')) {
    if (Test-Path (Join-Path $Here $f)) { Copy-Item -Force (Join-Path $Here $f) (Join-Path $Dest $f) }
  }
  $build = (Get-Content (Join-Path $AppDir 'VERSION') | Select-Object -First 1).Trim()

  Step 'Installing the R packages for the dashboard and reports (from CRAN, once)'
  $pk = "'" + ($RPackages -join "','") + "'"
  $rcode = "lib <- '" + (RPath $RLib) + "'; .libPaths(c(lib, .libPaths())); need <- c($pk); " +
           "miss <- need[!vapply(need, requireNamespace, logical(1), quietly = TRUE)]; " +
           "if (length(miss)) install.packages(miss, lib = lib, repos = 'https://cloud.r-project.org', quiet = TRUE); " +
           "bad <- need[!vapply(need, requireNamespace, logical(1), quietly = TRUE)]; if (length(bad)) { cat('MISSING:', bad, '\n'); quit(status = 1) }; cat('R packages ready\n')"
  & $rscript --vanilla -e $rcode
  if ($LASTEXITCODE -ne 0) { Fail 'Some R packages could not be installed. Check the internet connection to cloud.r-project.org and run setup again.' }

  if ($haveData -and -not $ReplaceData) {
    $s = Read-Settings; $s.build = $build; $s.rscript = $rscript
    Save-Settings $s @('db_owner_password', 'db_app_password', 'db_report_password', 'oidc_client_secret', 'nextauth_secret', 'import_token', 'keycloak_admin_password')
  } else {
    Load-Data $rscript $build
  }
  New-Shortcuts
  Step 'Setup is finished'
  Start-All
}

function Load-Data([string]$rscript, [string]$build) {
  if (-not $DataFile) { $DataFile = Get-ChildItem -Path (Join-Path $Here 'data') -Filter '*.tfr' -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty FullName }
  if (-not $DataFile -or -not (Test-Path $DataFile)) { Fail 'The data file (data\*.tfr) was not found in the package.' }
  Step "Opening the data file $(Split-Path -Leaf $DataFile)"
  $sec = Read-Host -AsSecureString 'Passphrase of the data file'
  $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
  try { $pass = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
  $work = Join-Path $Data 'setup-tmp'
  if (Test-Path $work) { Remove-Item -Recurse -Force $work }
  New-Item -ItemType Directory -Force -Path $work | Out-Null
  try {
    $zip = Join-Path $work 'data.zip'
    Open-DataFile $DataFile $pass $zip
    $pass = $null
    [IO.Compression.ZipFile]::ExtractToDirectory($zip, $work)
    Remove-Item $zip -Force
    $manifest = Get-Content -Raw (Join-Path $work 'manifest.json') | ConvertFrom-Json
    foreach ($f in $manifest.files.PSObject.Properties) {
      $h = (Get-FileHash -Algorithm SHA256 -Path (Join-Path $work $f.Name)).Hash.ToLower()
      if ($h -ne $f.Value) { Fail "The data file is damaged ($($f.Name) does not match its checksum)." }
    }
    Say "  data from $($manifest.source_build), prepared $($manifest.prepared) UTC: $($manifest.counts)"
    $src = Get-Content -Raw (Join-Path $work 'settings.json') | ConvertFrom-Json

    if (Test-Path $PgData) {
      if (Test-Path (Join-Path $PgData 'postmaster.pid')) { & (Pg 'pg_ctl.exe') stop -D $PgData -m fast -w | Out-Null }
      Rename-Item $PgData ("pgdata-replaced-" + (Get-Date -Format 'yyyyMMdd-HHmmss'))
    }
    $s = @{
      build = $build; rscript = $rscript; time_zone = $src.time_zone; source_build = $manifest.source_build
      db_owner = $src.db_owner; db_owner_password = (New-Secret); db_app_password = (New-Secret); db_report_password = (New-Secret)
      oidc_client_id = $src.oidc_client_id; oidc_client_secret = $src.oidc_client_secret
      keycloak_admin = $src.keycloak_admin; keycloak_admin_password = $src.keycloak_admin_password
      nextauth_secret = (New-Secret 32); import_token = (New-Secret 24)
    }
    Step 'Creating the database'
    $pw = Join-Path $work 'pw.txt'
    [IO.File]::WriteAllText($pw, $s.db_owner_password)
    & (Pg 'initdb.exe') -D $PgData -U $s.db_owner --pwfile=$pw -E UTF8 --no-locale --auth=scram-sha-256 | Out-File (Join-Path $Logs 'initdb.log')
    if ($LASTEXITCODE -ne 0) { Fail "The database could not be created. See $Logs\initdb.log." }
    Remove-Item $pw -Force
    Add-Content -Path (Join-Path $PgData 'postgresql.conf') -Value "`nlisten_addresses = '127.0.0.1'`nport = $($Ports.db)`n"
    Start-Db
    $env:PGPASSWORD = $s.db_owner_password
    $psql = @('-h', '127.0.0.1', '-p', [string]$Ports.db, '-U', $s.db_owner, '-v', 'ON_ERROR_STOP=1', '-q')
    & (Pg 'psql.exe') @psql -d postgres -c "create database transfuser" -c "create database keycloak" -c "create role transfuser_app login password '$($s.db_app_password)'" -c "create role transfuser_report login password '$($s.db_report_password)'"
    if ($LASTEXITCODE -ne 0) { Fail 'The databases could not be created.' }
    Step 'Loading your data'
    foreach ($db in @('transfuser', 'keycloak')) {
      & (Pg 'pg_restore.exe') -h 127.0.0.1 -p $Ports.db -U $s.db_owner -d $db --exit-on-error (Join-Path $work "$db.dump")
      if ($LASTEXITCODE -ne 0) { Fail "The $db data could not be loaded." }
    }
    $check = & (Pg 'psql.exe') @psql -d transfuser -At -c "select count(*) from transfuser.ems_response" -c "select count(*) from transfuser.app_user where active"
    Say "  PCRs: $($check[0]); active users: $($check[1])"
    $env:PGPASSWORD = $null
    Save-Settings $s @('db_owner_password', 'db_app_password', 'db_report_password', 'oidc_client_secret', 'nextauth_secret', 'import_token', 'keycloak_admin_password')
  } finally {
    # The unencrypted copy of the data exists only during setup.
    if (Test-Path $work) { Remove-Item -Recurse -Force $work }
  }
}

function New-Shortcuts {
  $shell = New-Object -ComObject WScript.Shell
  $desktop = [Environment]::GetFolderPath('Desktop')
  $menu = Join-Path ([Environment]::GetFolderPath('Programs')) 'TransfuseR'
  New-Item -ItemType Directory -Force -Path $menu | Out-Null
  foreach ($item in @(@('TransfuseR', 'Start TransfuseR.cmd', $desktop), @('TransfuseR', 'Start TransfuseR.cmd', $menu),
                      @('Stop TransfuseR', 'Stop TransfuseR.cmd', $menu), @('TransfuseR status', 'TransfuseR status.cmd', $menu))) {
    $lnk = $shell.CreateShortcut((Join-Path $item[2] ($item[0] + '.lnk')))
    $lnk.TargetPath = Join-Path $Dest $item[1]
    $lnk.WorkingDirectory = $Dest
    $lnk.Save()
  }
}

switch ($Action) {
  'setup' { Setup }
  'start' { Start-All }
  'stop' { Stop-All }
  'status' { Show-Status }
}
