[CmdletBinding()]
param([string] $LanAddress)

$ErrorActionPreference = 'Stop'
$projectDirectory = (Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
$gatewayHost = 'auth-pruebas.sonimbus.app'
$sshOptions = @(
    '-N', '-T', '-o', 'ExitOnForwardFailure=yes', '-o', 'ServerAliveInterval=30',
    '-o', 'ServerAliveCountMax=3',
    '-L', '127.0.0.1:8443:127.0.0.1:8443',
    '-L', '127.0.0.1:18080:127.0.0.1:8080',
    '-L', '127.0.0.1:18025:127.0.0.1:8025'
)

Push-Location $projectDirectory
try {
    if ($LanAddress) {
        $address = $null
        if (-not [System.Net.IPAddress]::TryParse($LanAddress, [ref]$address) -or
            $address.AddressFamily -ne [System.Net.Sockets.AddressFamily]::InterNetwork -or
            $address.ToString() -ne $LanAddress) {
            throw 'Use the IPv4 address of this PC on the test network.'
        }
        $octets = $address.GetAddressBytes()
        $privateAddress = $octets[0] -eq 10 -or
            ($octets[0] -eq 172 -and $octets[1] -ge 16 -and $octets[1] -le 31) -or
            ($octets[0] -eq 192 -and $octets[1] -eq 168)
        if (-not $privateAddress) {
            throw 'The shared tunnel requires a private LAN IPv4 address.'
        }

        $probe = "curl --fail --silent --show-error --max-time 5 --noproxy $gatewayHost " +
            "--resolve ${gatewayHost}:8443:127.0.0.1 --output /dev/null https://${gatewayHost}:8443/health"
        & vagrant ssh -c $probe
        if ($LASTEXITCODE -ne 0) {
            throw "The Vagrant gateway must pass HTTPS verification for $gatewayHost before opening the LAN tunnel."
        }
        $sshOptions += @('-L', "${LanAddress}:443:127.0.0.1:8443")
        Write-Host "Auth gateway for the test network: https://$gatewayHost"
    } else {
        Write-Host 'Auth gateway: https://localhost:8443'
    }
    Write-Host 'Keep this terminal open. Ctrl+C closes the tunnels.'
    & vagrant ssh -- @sshOptions
    if ($LASTEXITCODE -ne 0) {
        throw 'Development tunnel stopped with an error. Check Vagrant and local port availability.'
    }
}
finally {
    Pop-Location
}
