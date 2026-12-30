# Compare the installed profiles with known results for a synthetic playlist.
[CmdletBinding()]
param([int]$TimeoutSeconds=75)
$ErrorActionPreference='Stop'
$config = Split-Path -Parent $PSScriptRoot
$exe=Join-Path (Split-Path -Parent $config) 'mpv.exe'
if (!(Test-Path -LiteralPath $exe -PathType Leaf)) { throw 'Missing runtime. Playback checks did not run.' }
$dir=Join-Path ([IO.Path]::GetTempPath()) ('mpv-playback-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($dir)
$log=Join-Path $dir 'check.log'
$argv=@("--config-dir=$config","--log-file=$log","--script=$PSScriptRoot\check-playback.lua",
    "--script=$PSScriptRoot\check-refresh.lua","--script=$PSScriptRoot\check-tracks.lua",
    '--no-terminal','--idle=yes','--vo=null','--hwdec=no','--no-audio','--no-fs','--force-window=no',
    '--autocreate-playlist=no','--no-keep-open','--no-save-position-on-quit','--no-resume-playback',
    '--script-opts-append=changerefresh-auto=no','--script-opts-append=nier-private_mode=yes',
    '--script-opts-append=thumbfast-spawn_first=no',"--watch-later-dir=$dir\resume","--gpu-shader-cache-dir=$dir\shaders")
$quoted = ($argv | ForEach-Object { '"' + $_ + '"' }) -join ' '
$process=Start-Process -FilePath $exe -WorkingDirectory $dir -ArgumentList $quoted -PassThru -WindowStyle Hidden
if (!$process.WaitForExit($TimeoutSeconds*1000)) {
    if (!$process.HasExited) { $process.Kill(); $process.WaitForExit() }
    throw "Playback timeout. See $log"
}
$lines=Get-Content -LiteralPath $log
$failures=@($lines | Where-Object { $_ -match '^\s*\[[^]]+\]\[(e|fatal)\]' })
$checked=@($lines | Where-Object {$_ -match '\[i\]\[check_playback\] CHECKED '})
if ($process.ExitCode -ne 0 -or $failures.Count -or $checked.Count -ne 27 -or
    !($lines -match '\[i\]\[check_tracks\] TRACK_TEST_PASS') -or
    !($lines -match '\[i\]\[check_refresh\] REFRESH_TEST_PASS') -or
    !($lines -match '\[i\]\[check_playback\] PLAYBACK_TEST_PASS')) {
    $failures | Select-Object -First 10 | ForEach-Object { Write-Warning $_ }
    throw "Playback failed after $($checked.Count) checks. See $log"
}
Write-Host 'PASS 22 playlist entries, three MaxQuality states and two reversible comparisons'
Write-Host 'PASS HDR preservation, debanding, grain, legacy preset and denoise restoration'
Write-Host 'PASS five Spanish audio and subtitle selection cases with synthetic tracks'
Write-Host 'PASS simulated display selection, duplicate suppression, pause ownership and restoration'
if ((Split-Path -Leaf $dir) -match '^mpv-playback-[a-f0-9]{32}$' -and
    [IO.Path]::GetFullPath($dir).StartsWith([IO.Path]::GetTempPath(),[StringComparison]::OrdinalIgnoreCase)) {
    Remove-Item -LiteralPath $dir -Recurse -Force
}
