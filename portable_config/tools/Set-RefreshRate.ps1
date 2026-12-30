# Set-RefreshRate.ps1 - set resolution/refresh via Win32 ChangeDisplaySettingsEx. No external tools.
# Usage: Set-RefreshRate.ps1 -Width 1920 -Height 1080 -Rate 24 -DeviceName '\\.\DISPLAY1'

param(
    [Parameter(Mandatory=$true)][int]$Width,
    [Parameter(Mandatory=$true)][int]$Height,
    [Parameter(Mandatory=$true)][int]$Rate,
    [Parameter(Mandatory=$true)][string]$DeviceName,
    [int]$BitDepth = 32,
    [switch]$TestOnly
)

$signature = @'
using System;
using System.Runtime.InteropServices;

public class DisplayHelper {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Ansi)]
    public struct DEVMODE {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)]
        public string dmDeviceName;
        public short dmSpecVersion;
        public short dmDriverVersion;
        public short dmSize;
        public short dmDriverExtra;
        public int dmFields;
        public int dmPositionX;
        public int dmPositionY;
        public int dmDisplayOrientation;
        public int dmDisplayFixedOutput;
        public short dmColor;
        public short dmDuplex;
        public short dmYResolution;
        public short dmTTOption;
        public short dmCollate;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)]
        public string dmFormName;
        public short dmLogPixels;
        // No padding here: offset 104 is already 4-aligned, so dmBitsPerPel starts immediately.
        public int dmBitsPerPel;
        public int dmPelsWidth;
        public int dmPelsHeight;
        public int dmDisplayFlags;
        public int dmDisplayFrequency;
        public int dmICMMethod;
        public int dmICMIntent;
        public int dmMediaType;
        public int dmDitherType;
        public int dmReserved1;
        public int dmReserved2;
        public int dmPanningWidth;
        public int dmPanningHeight;
    }

    [DllImport("user32.dll", CharSet = CharSet.Ansi, SetLastError = true)]
    public static extern int EnumDisplaySettings(string deviceName, int modeNum, ref DEVMODE devMode);

    [DllImport("user32.dll", CharSet = CharSet.Ansi, SetLastError = true)]
    public static extern int ChangeDisplaySettingsEx(string deviceName, ref DEVMODE devMode, IntPtr hwnd, int flags, IntPtr param);
}
'@

Add-Type -TypeDefinition $signature -ErrorAction Stop

$ENUM_CURRENT_SETTINGS = -1
$CDS_TEST = 0x02
$CDS_DYNAMIC = 0x00  # Dynamic switch, not saved to the registry. CDS_FULLSCREEN reverts when this helper exits.
$DM_BITSPERPEL = 0x00040000
$DM_PELSWIDTH = 0x00080000
$DM_PELSHEIGHT = 0x00100000
$DM_DISPLAYFREQUENCY = 0x00400000

# DEVMODE must be exactly 156 bytes - else the mode request corrupts to BADMODE.
$structSize = [System.Runtime.InteropServices.Marshal]::SizeOf([type]"DisplayHelper+DEVMODE")
if ($structSize -ne 156) {
    Write-Error "DEVMODE struct is $structSize bytes, expected exactly 156."
    exit 1
}

$dm = New-Object DisplayHelper+DEVMODE
$dm.dmSize = $structSize

try {
    $readOk = [DisplayHelper]::EnumDisplaySettings($DeviceName, $ENUM_CURRENT_SETTINGS, [ref]$dm)
} catch {
    Write-Error "EnumDisplaySettings threw an exception: $($_.Exception.Message)"
    exit 1
}

if ($readOk -eq 0) {
    $err = [System.Runtime.InteropServices.Marshal]::GetLastWin32Error()
    Write-Error "Could not read current settings for '$DeviceName' (Win32 error: $err)."
    exit 1
}

Write-Output "Current mode before change: $($dm.dmPelsWidth)x$($dm.dmPelsHeight) @ $($dm.dmDisplayFrequency)Hz, $($dm.dmBitsPerPel)bpp"

$before = $dm
if ($dm.dmPelsWidth -eq $Width -and $dm.dmPelsHeight -eq $Height -and
    $dm.dmDisplayFrequency -eq $Rate -and $dm.dmBitsPerPel -eq $BitDepth) {
    Write-Output 'Mode already active'
    exit 0
}
$dm.dmPelsWidth = $Width
$dm.dmPelsHeight = $Height
$dm.dmDisplayFrequency = $Rate
$dm.dmBitsPerPel = $BitDepth
$dm.dmFields = $DM_PELSWIDTH -bor $DM_PELSHEIGHT -bor $DM_DISPLAYFREQUENCY -bor $DM_BITSPERPEL

$test = [DisplayHelper]::ChangeDisplaySettingsEx($DeviceName, [ref]$dm, [IntPtr]::Zero, $CDS_TEST, [IntPtr]::Zero)
if ($test -ne 0) { Write-Error "Mode test failed ($test) for $DeviceName"; exit 1 }
if ($TestOnly) { Write-Output 'Test passed, no switch requested'; exit 0 }
for ($attempt = 1; $attempt -le 4; $attempt++) {
    $result = [DisplayHelper]::ChangeDisplaySettingsEx($DeviceName, [ref]$dm, [IntPtr]::Zero, $CDS_DYNAMIC, [IntPtr]::Zero)
    if ($result -ne -1 -or $attempt -eq 4) { break }
    Start-Sleep -Milliseconds (500 * $attempt)
}
if ($result -ne 0) { Write-Error "Mode request failed ($result)"; exit 1 }

# Verify against a new structure. A driver can accept a request yet select a
# different mode. Windows reports fractional refresh rates as their integer
# floor (24 -> 23, 60 -> 59), so accept that one-step difference too.
$actual = New-Object DisplayHelper+DEVMODE
$actual.dmSize = $structSize
for ($i=0; $i -lt 5; $i++) {
    if ([DisplayHelper]::EnumDisplaySettings($DeviceName,-1,[ref]$actual) -and
        $actual.dmPelsWidth -eq $Width -and $actual.dmPelsHeight -eq $Height -and
        $actual.dmBitsPerPel -eq $BitDepth -and
        ($actual.dmDisplayFrequency -eq $Rate -or $actual.dmDisplayFrequency -eq ($Rate - 1))) {
        $reported = if ($actual.dmDisplayFrequency -eq $Rate) { '' } else { " (Windows reports $($actual.dmDisplayFrequency) Hz)" }
        Write-Output "Verified $DeviceName at $($Width)x$Height $Rate Hz$reported"
        exit 0
    }
    Start-Sleep -Milliseconds 100
}
$before.dmFields = $dm.dmFields
$undo = [DisplayHelper]::ChangeDisplaySettingsEx($DeviceName,[ref]$before,[IntPtr]::Zero,$CDS_DYNAMIC,[IntPtr]::Zero)
Write-Error "Mode readback mismatch. Restore returned $undo. Check Windows Advanced display settings."
exit 1
