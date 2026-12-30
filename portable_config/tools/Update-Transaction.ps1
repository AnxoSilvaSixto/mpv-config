# Helpers for Update-MpvEnvironment.ps1. All downloads and transforms run in a
# private staging tree. Only the paths below can be promoted to the installation.
$MpvPayload = @(
    'mpv.exe','mpv.com','mpv\fonts.conf','fonts.conf',
    'updater.bat','mpv-register.bat','mpv-unregister.bat',
    'portable_config\hdr-toys.conf','portable_config\scripts\thumbfast.lua',
    'portable_config\scripts\track-selector.lua','portable_config\scripts\media\skip_intro.lua',
    'portable_config\scripts\utilities\mpvSockets.lua',
    'portable_config\shaders\SSimSuperRes.glsl','portable_config\shaders\SSimDownscaler.glsl',
    'portable_config\tools\update-state.json'
)
$MpvStatePath='portable_config\tools\update-state.json'
function Get-MpvPayloadMap([string]$Root) {
    $map=@{}
    $names=@($MpvPayload)
    $dir=Join-Path $Root 'portable_config\shaders\hdr-toys'
    if (Test-Path -LiteralPath $dir) {
        foreach ($file in Get-ChildItem -LiteralPath $dir -File -Recurse -Force) {
            $names+=$file.FullName.Substring($Root.Length+1)
        }
    }
    foreach ($rel in $names) {
        $path=Join-Path $Root $rel
        if (Test-Path -LiteralPath $path -PathType Leaf) {
            $map[$rel]=(Get-FileHash -LiteralPath $path -Algorithm SHA256 -ErrorAction Stop).Hash
        }
    }
    return $map
}
function Get-MpvChanges($Before,$After) {
    @(@($Before.Keys)+@($After.Keys)) | Sort-Object -Unique | Where-Object { $Before[$_] -ne $After[$_] }
}
function Copy-MpvFile([string]$Source,[string]$Target) {
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $Target))
    [IO.File]::Copy($Source,$Target,$true)
}
function Copy-MpvStage([string]$Root,[string]$Stage) {
    # Never stage the live cache, history, overrides, sockets, logs or credentials.
    foreach ($dir in @('fonts','profiles','script-opts','scripts','shaders')) {
        $rel='portable_config\'+$dir
        $from=Join-Path $Root $rel
        [void][IO.Directory]::CreateDirectory((Join-Path $Stage 'portable_config'))
        Copy-Item -LiteralPath $from -Destination (Join-Path $Stage $rel) -Recurse -Force -ErrorAction Stop
    }
    $include=@('.gitattributes','.github\workflows\audit.yml','portable_config\mpv.conf',
        'portable_config\input.conf','portable_config\tools\update-hold.txt')+$MpvPayload
    foreach ($tool in Get-ChildItem -LiteralPath (Join-Path $Root 'portable_config\tools') -File) {
        if ($tool.Extension -in '.ps1','.lua') { $include+='portable_config\tools\'+$tool.Name }
    }
    foreach ($rel in $include) {
        $from=Join-Path $Root $rel
        if (Test-Path -LiteralPath $from -PathType Leaf) { Copy-MpvFile $from (Join-Path $Stage $rel) }
    }
}
function Assert-MpvPayload([string]$Root) {
    $cfg=Join-Path $Root 'portable_config'
    foreach ($name in @('mpv.exe','mpv.com')) {
        if (!(Test-Path -LiteralPath (Join-Path $Root $name) -PathType Leaf)) { throw "Missing $name" }
    }
    foreach ($conf in 'hdr-toys.conf','profiles\res.conf') {
        $text=[IO.File]::ReadAllText((Join-Path $cfg $conf))
        foreach ($m in [regex]::Matches($text,'(?m)^glsl-(?:shader|shaders-append)="?~~/([^"\s]+)')) {
            $file=Join-Path $cfg $m.Groups[1].Value
            if (!(Test-Path -LiteralPath $file -PathType Leaf) -or (Get-Item -LiteralPath $file).Length -eq 0) {
                throw "Missing shader $file"
            }
        }
    }
    $required=@{
        'scripts\track-selector.lua'=@('function match_tier','_es_lang_priority_patched','_es_patched','_teardown_mute_patched','_eof_guard_patched','local tier = match_tier')
        'scripts\media\skip_intro.lua'=@('local function skip_y1','plate.card','user-data/nier-reserve','redraw_skip')
        'scripts\utilities\mpvSockets.lua'=@('MAIN-instance endpoint')
        'scripts\thumbfast.lua'=@('thumbfast-info')
    }
    foreach ($file in $required.Keys) {
        $text=[IO.File]::ReadAllText((Join-Path $cfg $file))
        foreach ($mark in $required[$file]) {
            if (!$text.Contains($mark)) { throw "Required transform missing in $file ($mark)" }
        }
    }
}
function Test-MpvTree([string]$Root,[switch]$Playback) {
    Assert-MpvPayload $Root
    $tools=Join-Path $Root 'portable_config\tools'
    # Run in a child shell so the audit's exit cannot terminate the transaction.
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $tools 'Audit-MpvEnvironment.ps1') -FailOnLfsPointer -RequireRuntime -StartupTimeoutSeconds 5
    if ($LASTEXITCODE -ne 0) { throw 'Startup audit failed' }
    if ($Playback) {
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $tools 'Test-MpvPlayback.ps1')
        if ($LASTEXITCODE -ne 0) { throw 'Playlist checks failed' }
    }
}
function Assert-MpvLocalChanges([string]$Root,$Before,$Changes,[string]$Manifest) {
    $known=@{}
    if (Test-Path -LiteralPath $Manifest) {
        $saved=Get-Content -Raw -LiteralPath $Manifest | ConvertFrom-Json
        foreach ($p in $saved.PSObject.Properties) { $known[$p.Name]=$p.Value }
    }
    $repo=Test-Path -LiteralPath (Join-Path $Root '.git')
    foreach ($rel in $Changes) {
        if ($rel -eq $MpvStatePath) { continue }
        if ($known.ContainsKey($rel)) {
            if ($known[$rel] -ne $Before[$rel]) { throw "Preserving local change in $rel. Review it before updating." }
        } elseif ($repo) {
            if (!(Get-Command git.exe -ErrorAction SilentlyContinue)) { throw 'Git required to protect local changes in this checkout' }
            $dirty= & git.exe --no-optional-locks -C $Root status --porcelain --untracked-files=all -- $rel
            if ($LASTEXITCODE -ne 0 -or $dirty) { throw "Review local changes in $rel before updating" }
        }
    }
    return $known
}
function Set-MpvPayloadFile([string]$Root,[string]$Source,[string]$Rel,$Hash) {
    $to=Join-Path $Root $Rel
    if (!$Hash) {
        if (Test-Path -LiteralPath $to) { [IO.File]::Delete($to) }
        return
    }
    $tmp=$to+'.'+[guid]::NewGuid().ToString('N')+'.new'
    try {
        Copy-MpvFile (Join-Path $Source $Rel) $tmp
        if ((Get-FileHash -LiteralPath $tmp -Algorithm SHA256).Hash -ne $Hash) { throw "Staged file changed $Rel" }
        if ([IO.File]::Exists($to)) { [IO.File]::Replace($tmp,$to,[NullString]::Value) }
        else { [IO.File]::Move($tmp,$to) }
    } finally { if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) } }
}
function Publish-MpvStage([string]$Root,[string]$Stage,$Before) {
    $after=Get-MpvPayloadMap $Stage
    $changes=@(Get-MpvChanges $Before $after)
    if (!$changes.Count) { Write-Log 'No managed content changed'; return }
    $store=Join-Path $Root 'portable_config\cache\update-rollback'
    $manifest=Join-Path $store 'current.json'
    $known=Assert-MpvLocalChanges $Root $Before $changes $manifest
    Test-MpvTree $Stage -Playback
    $liveExe=Join-Path $Root 'mpv.exe'
    if (Get-Process -Name mpv -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $liveExe }) {
        throw 'Player is running. Close it before updating.'
    }
    $now=Get-MpvPayloadMap $Root
    if (@(Get-MpvChanges $Before $now).Count) { throw 'Managed files changed while the update was being prepared' }
    $id=[guid]::NewGuid().ToString('N')
    $backup=Join-Path $store $id
    [void][IO.Directory]::CreateDirectory($backup)
    foreach ($rel in $Before.Keys) { Copy-MpvFile (Join-Path $Root $rel) (Join-Path $backup $rel) }
    if (@(Get-MpvChanges $Before (Get-MpvPayloadMap $backup)).Count) { throw 'Snapshot verification failed' }
    $record=@{before=$Before; after=$after; changed=$changes}
    [IO.File]::WriteAllText((Join-Path $backup 'manifest.json'),($record | ConvertTo-Json -Depth 5))
    Write-Log "Recovery snapshot $backup"
    $done=New-Object 'System.Collections.Generic.List[string]'
    $pending=Join-Path $store ($id+'.tmp')
    try {
        foreach ($rel in $changes) {
            if ($rel -eq $MpvStatePath) { continue }
            Set-MpvPayloadFile $Root $Stage $rel $after[$rel]
            $done.Add($rel)
        }
        Test-MpvTree $Root
        # Commit metadata only after the actual player has passed startup.
        if ($changes -contains $MpvStatePath) {
            Set-MpvPayloadFile $Root $Stage $MpvStatePath $after[$MpvStatePath]
            $done.Add($MpvStatePath)
        }
        if (@(Get-MpvChanges $after (Get-MpvPayloadMap $Root)).Count) { throw 'Post-install hashes differ' }
        # Do not silently adopt unrelated edits when an unchanged component was held.
        foreach ($rel in $changes) {
            if ($rel -ne $MpvStatePath) { $known[$rel]=$after[$rel] }
        }
        [IO.File]::WriteAllText($pending,($known | ConvertTo-Json))
        if (Test-Path -LiteralPath $manifest) { [IO.File]::Replace($pending,$manifest,[NullString]::Value) }
        else { [IO.File]::Move($pending,$manifest) }
    } catch {
        $reason=$_.Exception.Message
        $failed=@()
        for ($i=$done.Count-1; $i -ge 0; $i--) {
            $rel=$done[$i]
            try { Set-MpvPayloadFile $Root $backup $rel $Before[$rel] }
            catch { $failed+=$rel }
        }
        if ($failed.Count -or @(Get-MpvChanges $Before (Get-MpvPayloadMap $Root)).Count) {
            throw "$reason. Incomplete recovery. See $backup and inspect $($failed -join ', ')"
        }
        throw "$reason. Previous payload and state restored."
    } finally {
        if ([IO.File]::Exists($pending)) { [IO.File]::Delete($pending) }
    }
    Write-Log "Committed $($changes.Count) managed files"
}
