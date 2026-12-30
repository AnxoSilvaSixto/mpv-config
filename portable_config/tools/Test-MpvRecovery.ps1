# Offline transaction tests. This script never invokes the downloader or a display switch.
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Update-Transaction.ps1')
function Write-Log([string]$Message) { Write-Host $Message }
$sourceRoot=Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$base=Join-Path ([IO.Path]::GetTempPath()) ('mpv-recovery-'+[guid]::NewGuid().ToString('N'))
$live=Join-Path $base 'live copy'
$stage=Join-Path $base 'candidate'
function Assert-Unchanged {
    if (@(Get-MpvChanges $before (Get-MpvPayloadMap $live)).Count) { throw 'Fixture did not recover its original version' }
}
function Expect-Failure([string]$Pattern,[scriptblock]$Operation) {
    $caught=$null
    try { & $Operation } catch { $caught=$_.Exception.Message }
    if (!$caught -or $caught -notmatch $Pattern) { throw "Expected $Pattern, got $caught" }
    Assert-Unchanged
    Write-Host "PASS $Pattern"
}
try {
    Copy-MpvStage $sourceRoot $live
    [IO.File]::WriteAllText((Join-Path $live $MpvStatePath),'{"mpv":"before"}')
    Copy-MpvStage $live $stage
    $before=Get-MpvPayloadMap $live
    Assert-MpvPayload $stage
    # Stub the expensive process launches only. Run the real file checks and promotion logic.
    function Test-MpvTree([string]$Root,[switch]$Playback) {
        Assert-MpvPayload $Root
        if (!$Playback -and $script:inject) { throw 'Injected startup failure' }
    }
    $shader='portable_config\shaders\hdr-toys\tone-mapping\astra.glsl'
    [IO.File]::Delete((Join-Path $stage $shader))
    Expect-Failure 'Missing shader' { Publish-MpvStage $live $stage $before }
    Copy-MpvFile (Join-Path $live $shader) (Join-Path $stage $shader)
    $track='portable_config\scripts\track-selector.lua'
    [IO.File]::WriteAllText((Join-Path $stage $track),'-- missing patch')
    Expect-Failure 'Required transform missing' { Publish-MpvStage $live $stage $before }
    Copy-MpvFile (Join-Path $live $track) (Join-Path $stage $track)
    $exe=Join-Path $stage 'mpv.exe'
    [IO.File]::WriteAllText($exe,'fake player for a file lock test')
    $lock=[IO.File]::Open((Join-Path $live 'mpv.exe'),'Open','Read','Read')
    try { Expect-Failure 'restored' { Publish-MpvStage $live $stage $before } }
    finally { $lock.Dispose() }
    Copy-MpvFile (Join-Path $live 'mpv.exe') $exe
    [IO.File]::AppendAllText((Join-Path $stage $track),[Environment]::NewLine+'-- new version')
    [IO.File]::WriteAllText((Join-Path $stage $MpvStatePath),'{"mpv":"after"}')
    $script:inject=$true
    Expect-Failure 'Injected startup failure.*restored' { Publish-MpvStage $live $stage $before }
    $script:inject=$false
    Publish-MpvStage $live $stage $before
    $after=Get-MpvPayloadMap $live
    if (@(Get-MpvChanges $after (Get-MpvPayloadMap $stage)).Count) { throw 'Incomplete promotion' }
    $stamp=(Get-Item -LiteralPath (Join-Path $live $track)).LastWriteTimeUtc
    Publish-MpvStage $live $stage $after
    if ((Get-Item -LiteralPath (Join-Path $live $track)).LastWriteTimeUtc -ne $stamp) { throw 'Unnecessary rewrite' }
    [IO.File]::AppendAllText((Join-Path $live $track),' local edit')
    $before=Get-MpvPayloadMap $live
    Expect-Failure 'Preserving local change' { Publish-MpvStage $live $stage $before }
    Write-Host 'PASS snapshot, promotion, matching state, unchanged timestamps and local edit protection'
} finally {
    $full=[IO.Path]::GetFullPath($base)
    if ($full.StartsWith([IO.Path]::GetTempPath(),[StringComparison]::OrdinalIgnoreCase) -and
        (Split-Path -Leaf $full) -match '^mpv-recovery-[a-f0-9]{32}$' -and (Test-Path -LiteralPath $full)) {
        Remove-Item -LiteralPath $full -Recurse -Force
    }
}
