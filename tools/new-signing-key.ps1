# DentalOS Server Setup - creates the OFFICIAL release signing key (Ed25519). Windows PowerShell 5.1 or 7,
# OpenSSH client built into Windows (C:\Windows\System32\OpenSSH\ssh-keygen.exe).
# Run ONLY by the director, in HIS OWN terminal; the passphrase is typed into ssh-keygen itself (never an argument,
# never stored by this script). Nothing is sent anywhere. The private key must stay outside every Git repository.
#
#   powershell -ExecutionPolicy Bypass -File tools\new-signing-key.ps1 -KeyPath "$env:USERPROFILE\dentalos-signing\dentalos-server-setup-release"
#
# Prints the two PUBLIC items to hand over: the keys/allowed_signers line and the SHA256 fingerprint.
param([Parameter(Mandatory = $true)][string]$KeyPath)
$ErrorActionPreference = 'Stop'
$sshkeygen = Join-Path $env:SystemRoot 'System32\OpenSSH\ssh-keygen.exe'
if (-not (Test-Path $sshkeygen)) { $sshkeygen = (Get-Command ssh-keygen -ErrorAction Stop).Source }
$full = [System.IO.Path]::GetFullPath($KeyPath)
# Refuse a path inside a Git working tree (the private key must never be committed).
$d = Split-Path $full -Parent
while ($d) { if (Test-Path (Join-Path $d '.git')) { throw "Chemin DANS un depot Git ($d) : refuse. Choisir un dossier hors de tout depot." }; $p = Split-Path $d -Parent; if ($p -eq $d) { break }; $d = $p }
if ((Test-Path $full) -or (Test-Path "$full.pub")) { throw "$full existe deja : refuse (ne jamais ecraser une cle)." }
New-Item -ItemType Directory -Force -Path (Split-Path $full -Parent) | Out-Null
Write-Host "Generation de la cle Ed25519 dediee aux releases de DentalOS Server Setup."
Write-Host "ssh-keygen va demander une PHRASE SECRETE (deux fois) : longue, unique, notee hors ligne."
& $sshkeygen -t ed25519 -C 'DentalOS Server Setup releases' -f $full
if ($LASTEXITCODE -ne 0) { throw 'ssh-keygen a echoue : aucune cle creee.' }
# Private key readable by the current user only.
icacls $full /inheritance:r /grant:r "$($env:USERNAME):(R,W)" | Out-Null
$pub = (Get-Content "$full.pub" -Raw).Trim().Split(' ')
Write-Host ''
Write-Host 'Ligne pour keys/allowed_signers (cle PUBLIQUE, a transmettre) :'
Write-Host "releases@dentalos-server-setup namespaces=`"dentalos-server-setup`" $($pub[0]) $($pub[1])"
Write-Host ''
Write-Host 'Empreinte a publier sur les trois canaux (a transmettre) :'
& $sshkeygen -lf "$full.pub"
Write-Host ''
Write-Host "Cle PRIVEE : $full - ne jamais la copier ailleurs que sur les supports de sauvegarde chiffres (docs/publication.md)."
