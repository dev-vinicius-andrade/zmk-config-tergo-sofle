<#
.SYNOPSIS
  Downloads a firmware .uf2 from a GitHub release and copies it to a nice!nano in bootloader mode.

.DESCRIPTION
  1. Downloads the chosen artifact from the release (latest by default) using the gh CLI.
  2. Waits for the UF2 bootloader drive (volume label NICENANO) to appear.
     Enter bootloader mode with the keymap's &bootloader (dongle combo / settings layer key)
     or by double-tapping the reset button.
  3. Copies the .uf2 to the drive. The board reboots by itself when the copy finishes.

.PARAMETER Target
  Which artifact to flash. Pick the dongle variant you use; halves and reset are the same for every layout.

.PARAMETER Tag
  Release tag. Defaults to the latest release.

.PARAMETER Repo
  GitHub repository that owns the releases.

.PARAMETER Drive
  Drive letter of the bootloader volume (e.g. E). Autodetected by label when omitted.

.PARAMETER File
  Flash a local .uf2 instead of downloading one (skips gh).

.PARAMETER Port
  Serial port of the dongle (e.g. COM5) used for the 1200 baud bootloader touch. Autodetected when omitted.

.PARAMETER NoBackup
  Skip the keymap backup (scripts/backup-keymap.ps1) that runs before flashing a dongle.

.PARAMETER ConfirmReset
  Required to flash the reset firmware. It wipes the settings partition: bonds AND any keymap
  edits made with ZMK Studio. A normal firmware flash keeps both.

.PARAMETER NoTouch
  Do not try the 1200 baud touch; wait for the bootloader drive only.

.PARAMETER Loop
  After each flash, wait for the board to leave and offer to flash the next one (useful for 3 dongles).

.PARAMETER TimeoutSeconds
  How long to wait for the bootloader drive.

.EXAMPLE
  .\scripts\flash.ps1 -Target dongle-display-abnt2
  .\scripts\flash.ps1 -Target left
  .\scripts\flash.ps1 -Target dongle-display-abnt2 -Loop
  .\scripts\flash.ps1 -Target reset -Tag v2026-05-20-12
#>
[CmdletBinding(DefaultParameterSetName = 'Release')]
param(
    [Parameter(ParameterSetName = 'Release', Mandatory)]
    [ValidateSet(
        'dongle-display-abnt2', 'dongle-display-international',
        'dongle-nodisplay-abnt2', 'dongle-nodisplay-international',
        'left', 'right', 'reset')]
    [string]$Target,

    [Parameter(ParameterSetName = 'Release')]
    [string]$Tag,

    [Parameter(ParameterSetName = 'Release')]
    [string]$Repo = 'dev-vinicius-andrade/zmk-config-tergo-sofle-test',

    [Parameter(ParameterSetName = 'Local', Mandatory)]
    [string]$File,

    [string]$Drive,
    [string]$Port,
    [switch]$NoTouch,
    [switch]$ConfirmReset,
    [switch]$NoBackup,
    [switch]$Loop,
    [int]$TimeoutSeconds = 60
)

$ErrorActionPreference = 'Stop'

$assetByTarget = @{
    'dongle-display-abnt2'          = 'sofle_dongle_display_abnt2.uf2'
    'dongle-display-international'  = 'sofle_dongle_display_international.uf2'
    'dongle-nodisplay-abnt2'        = 'sofle_dongle_no_display_abnt2.uf2'
    'dongle-nodisplay-international' = 'sofle_dongle_no_display_international.uf2'
    'left'                          = 'sofle_left.uf2'
    'right'                         = 'sofle_right.uf2'
    'reset'                         = 'reset-firmware.uf2'
}

function Get-FirmwareFile {
    if ($PSCmdlet.ParameterSetName -eq 'Local') {
        if (-not (Test-Path -LiteralPath $File)) { throw "File not found: $File" }
        return (Resolve-Path -LiteralPath $File).Path
    }

    if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
        throw 'gh CLI not found. Install it and run "gh auth login", or pass -File with a local .uf2.'
    }

    $resolvedTag = $Tag
    if (-not $resolvedTag) {
        $resolvedTag = (& gh release view -R $Repo --json tagName -q .tagName).Trim()
        if (-not $resolvedTag) { throw "No release found in $Repo." }
    }

    $asset = $assetByTarget[$Target]
    $dir = Join-Path ([IO.Path]::GetTempPath()) "sofle-firmware\$resolvedTag"
    $path = Join-Path $dir $asset

    if (Test-Path -LiteralPath $path) {
        Write-Host "Using cached $asset ($resolvedTag)"
    }
    else {
        Write-Host "Downloading $asset ($resolvedTag) from $Repo..."
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
        & gh release download $resolvedTag -R $Repo -p $asset -D $dir --clobber
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $path)) {
            throw "Download failed for $asset ($resolvedTag)."
        }
    }
    return $path
}

function Find-BootloaderDrive {
    if ($Drive) {
        $letter = $Drive.TrimEnd(':', '\').ToUpper()
        $root = "${letter}:\"
        if (Test-Path -LiteralPath $root) { return $root }
        return $null
    }
    $vol = Get-Volume -ErrorAction SilentlyContinue |
        Where-Object { $_.FileSystemLabel -eq 'NICENANO' -and $_.DriveLetter } |
        Select-Object -First 1
    if ($vol) { return "$($vol.DriveLetter):\" }
    return $null
}

# Reboots a running dongle into the UF2 bootloader by opening its USB serial port at 1200 baud.
# Needs a firmware built with CONFIG_ZMK_USB_BOOTLOADER_TOUCH=y; otherwise nothing happens.
function Find-DonglePort {
    if ($Port) { return $Port }
    # ZMK's default USB IDs (1d50:615e). Adjust if your firmware overrides them.
    $dev = Get-CimInstance Win32_PnPEntity -ErrorAction SilentlyContinue |
        Where-Object { $_.PNPDeviceID -like 'USB\VID_1D50&PID_615E*' -and $_.Name -match '\((COM\d+)\)' } |
        Select-Object -First 1
    if ($dev -and $dev.Name -match '\((COM\d+)\)') { return $Matches[1] }
    return $null
}

function Invoke-BootloaderTouch {
    $com = Find-DonglePort
    if (-not $com) {
        Write-Host 'No dongle serial port found for the 1200 baud touch.'
        return $false
    }
    Write-Host "Touching $com at 1200 baud to enter the bootloader..."
    try {
        $sp = New-Object System.IO.Ports.SerialPort $com, 1200
        $sp.Open()
        Start-Sleep -Milliseconds 800   # firmware polls the line coding every ~200 ms
        $sp.Close()
        return $true
    }
    catch {
        Write-Warning "Touch failed on ${com}: $($_.Exception.Message)"
        return $false
    }
}

function Wait-ForDrive([bool]$Present) {
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    while ((Get-Date) -lt $deadline) {
        $found = Find-BootloaderDrive
        if ([bool]$found -eq $Present) { return $found }
        Start-Sleep -Milliseconds 500
    }
    return $null
}

if ($PSCmdlet.ParameterSetName -eq 'Release' -and $Target -eq 'reset' -and -not $ConfirmReset) {
    throw 'reset-firmware erases bonds and any keymap edits saved with ZMK Studio. Re-run with -ConfirmReset if you really want that.'
}
if ($PSCmdlet.ParameterSetName -eq 'Local' -and (Split-Path $File -Leaf) -like 'reset-firmware*' -and -not $ConfirmReset) {
    throw 'reset-firmware erases bonds and any keymap edits saved with ZMK Studio. Re-run with -ConfirmReset if you really want that.'
}

$isDongleTarget = if ($PSCmdlet.ParameterSetName -eq 'Release') { $Target -like 'dongle-*' }
                  else { (Split-Path $File -Leaf) -like 'sofle_dongle*' }

if (-not $NoBackup -and $isDongleTarget) {
    & (Join-Path $PSScriptRoot 'backup-keymap.ps1')
}

$uf2 = Get-FirmwareFile
Write-Host "Firmware: $uf2"

do {
    # Make sure the previous board is gone, otherwise we would re-flash the same one.
    if ((Find-BootloaderDrive) -and $Loop) {
        Write-Host 'Waiting for the previous board to reboot...'
        [void](Wait-ForDrive $false)
    }

    if ($isDongleTarget -and -not $NoTouch -and -not (Find-BootloaderDrive)) {
        [void](Invoke-BootloaderTouch)
    }

    Write-Host 'Put the board in bootloader mode (dongle: bottom-row combo; half: &bootloader key on the settings layer; or double-tap reset). Waiting for NICENANO...'
    $root = Wait-ForDrive $true
    if (-not $root) { throw "Bootloader drive not found after $TimeoutSeconds s." }

    Write-Host "Flashing to $root"
    try {
        Copy-Item -LiteralPath $uf2 -Destination $root -Force
    }
    catch {
        # The board unmounts as soon as the copy completes; if the file is gone the flash worked.
        if (Test-Path -LiteralPath $root) { throw }
    }
    Write-Host 'Done. The board reboots by itself.' -ForegroundColor Green

    if ($Loop) {
        $answer = Read-Host 'Flash another board with the same firmware? [y/N]'
        $again = $answer -match '^(y|s)'
    }
    else { $again = $false }
} while ($again)
