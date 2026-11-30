# Core input responsiveness and network latency tuning (non-personal, adapter-agnostic).

param(
    [ValidateSet('None', 'Cloudflare', 'Quad9', 'Google')]
    [string]$DnsProvider = 'None'
)

Write-Section "Input & Network Latency Tuning"

# 1. Mouse acceleration OFF (1:1 raw curve) & snappier keyboard repeat
Set-RegValue -Path "HKCU:\Control Panel\Mouse" -Name "MouseSpeed" -Value "0" -Type String
Set-RegValue -Path "HKCU:\Control Panel\Mouse" -Name "MouseThreshold1" -Value "0" -Type String
Set-RegValue -Path "HKCU:\Control Panel\Mouse" -Name "MouseThreshold2" -Value "0" -Type String

Set-RegValue -Path "HKCU:\Control Panel\Keyboard" -Name "KeyboardDelay" -Value "0" -Type String
Set-RegValue -Path "HKCU:\Control Panel\Keyboard" -Name "KeyboardSpeed" -Value "31" -Type String

# Disable StickyKeys / FilterKeys / ToggleKeys hotkeys so holding Shift never interrupts games
Set-RegValue -Path "HKCU:\Control Panel\Accessibility\StickyKeys" -Name "Flags" -Value "506" -Type String
Set-RegValue -Path "HKCU:\Control Panel\Accessibility\Keyboard Response" -Name "Flags" -Value "122" -Type String
Set-RegValue -Path "HKCU:\Control Panel\Accessibility\ToggleKeys" -Name "Flags" -Value "58" -Type String
Write-Ok "Disabled mouse acceleration, Sticky/Filter/ToggleKeys hotkeys; set snappy keyboard repeat"

# 2. Disable Windows Network Throttling Index
Set-RegValue -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile" -Name "NetworkThrottlingIndex" -Value ([uint32]::MaxValue) -Type DWord
Write-Ok "Disabled NetworkThrottlingIndex (0xffffffff)"

# 3. Disable Windows Update Delivery Optimization P2P
Set-RegValue -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization" -Name "DODownloadMode" -Value 0 -Type DWord
Write-Ok "Disabled Delivery Optimization P2P"

# 4. Disable Nagle's Algorithm on active physical NIC interfaces
$activeNics = Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' }
$tcpIfBase = "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces"

foreach ($nic in $activeNics) {
    $guid = $nic.InterfaceGuid
    if ($guid) {
        $ifPath = Join-Path $tcpIfBase $guid
        if (Test-Path $ifPath) {
            Set-RegValue -Path $ifPath -Name "TcpAckFrequency" -Value 1 -Type DWord
            Set-RegValue -Path $ifPath -Name "TCPNoDelay" -Value 1 -Type DWord
            Write-Ok "Disabled Nagle's Algorithm (TcpAckFrequency=1, TCPNoDelay=1) on '$($nic.Name)'"
        }
    }

    # Disable RSC (Receive Segment Coalescing) to avoid packet-coalescing latency spikes
    try {
        Disable-NetAdapterRsc -Name $nic.Name -ErrorAction Stop
        Write-Ok "Disabled RSC on '$($nic.Name)'"
    } catch {
        Write-Skip "RSC change not supported/applicable on '$($nic.Name)'"
    }

    # Disable NIC power saving / Wake-on-LAN / EEE features if present
    try {
        Disable-NetAdapterPowerManagement -Name $nic.Name -ErrorAction SilentlyContinue
    } catch {}
    foreach ($advName in @('Wake on Magic Packet', 'Wake on Pattern Match', 'Energy-Efficient Ethernet', 'Energy Efficient Ethernet', 'EEE', 'Green Ethernet')) {
        $prop = Get-NetAdapterAdvancedProperty -Name $nic.Name -DisplayName $advName -ErrorAction SilentlyContinue
        if ($prop) {
            Set-NetAdapterAdvancedProperty -Name $nic.Name -DisplayName $advName -DisplayValue "Disabled" -ErrorAction SilentlyContinue
            Write-Ok "Disabled '$advName' on '$($nic.Name)'"
        }
    }
}

if (-not $activeNics) {
    Write-Skip "No active physical network adapters found for NIC-specific tweaks"
}

# 5. Optional Clean DNS
if ($DnsProvider -ne 'None' -and $activeNics) {
    $dnsMap = @{
        'Cloudflare' = @('1.1.1.1', '1.0.0.1')
        'Quad9'      = @('9.9.9.9', '149.112.112.112')
        'Google'     = @('8.8.8.8', '8.8.4.4')
    }
    $servers = $dnsMap[$DnsProvider]
    foreach ($nic in $activeNics) {
        Set-DnsClientServerAddress -InterfaceIndex $nic.ifIndex -ServerAddresses $servers -ErrorAction SilentlyContinue
        Write-Ok "Set DNS (${DnsProvider}: $($servers -join ', ')) on '$($nic.Name)'"
    }
}
