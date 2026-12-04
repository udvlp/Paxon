# Signs files with the Certum code-signing certificate (Authenticode, SHA-256, with a timestamp
# from Certum) and checks each signature afterwards. Setup\Paxon.nsi calls it with /DSign.
#
# The certificate lives in Certum's cloud: SimplySign Desktop must be running and logged in, so
# that the certificate is in CurrentUser\My. SIGN_THUMBPRINT overrides the pinned certificate
# (after a renewal), SIGNTOOL the path of signtool.exe (default: the newest x64 one of the
# Windows SDK).
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File Tools\Sign.ps1 Bin\Paxon.exe ...

param(
    [Parameter(Mandatory, ValueFromRemainingArguments)]
    [string[]] $Path
)

$ErrorActionPreference = 'Stop'

$thumbprint = $env:SIGN_THUMBPRINT
if (-not $thumbprint) { $thumbprint = 'CA8F77B42BE8C94ABEE92643CB62217397E52ADF' }

$signtool = $env:SIGNTOOL
if (-not $signtool) {
    $signtool = Get-ChildItem "${env:ProgramFiles(x86)}\Windows Kits\10\bin\*\x64\signtool.exe" `
        -ErrorAction SilentlyContinue |
        Sort-Object { [version]$_.Directory.Parent.Name } |
        Select-Object -Last 1 -ExpandProperty FullName
    if (-not $signtool) { throw 'signtool.exe not found: install the Windows SDK or set SIGNTOOL.' }
}

# Without the Cert: drive and Get-AuthenticodeSignature: started from PowerShell 7 (as makensis
# is from there), Windows PowerShell inherits its PSModulePath and cannot load them.
$store = New-Object System.Security.Cryptography.X509Certificates.X509Store 'My', 'CurrentUser'
$store.Open('ReadOnly')
try { $found = $store.Certificates.Find('FindByThumbprint', $thumbprint, $false).Count }
finally { $store.Close() }
if (-not $found) {
    throw "Certificate $thumbprint is not in CurrentUser\My: is SimplySign Desktop logged in?"
}

foreach ($file in $Path) {
    $file = (Resolve-Path -LiteralPath $file).Path
    & $signtool sign /q /fd SHA256 /tr http://time.certum.pl /td SHA256 /sha1 $thumbprint `
        /d Paxon /du https://github.com/udvlp/Paxon $file
    if ($LASTEXITCODE) { throw "signtool could not sign $file (exit code $LASTEXITCODE)." }

    # Valid, by this certificate, with a timestamp (/tw makes a missing one a warning, exit 2)
    & $signtool verify /q /pa /tw /sha1 $thumbprint $file > $null
    if ($LASTEXITCODE) { throw "$file is not validly signed with a timestamp (exit code $LASTEXITCODE)." }
    Write-Host "Signed: $file"
}
