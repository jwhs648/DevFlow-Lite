#requires -Version 7.2
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$install = Join-Path $root 'install.ps1'
$before = $env:DSH_HOME
$tmp = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$trial = Join-Path $tmp ('devflow-test-' + [guid]::NewGuid().ToString('N'))
if (Test-Path -LiteralPath $trial) { throw '测试目录冲突' }
$null = New-Item -ItemType Directory -Path $trial
function Expect($Value,$Expected) {
    if (($Value -join '|') -cne $Expected) { throw "预期 $Expected，得到 $Value" }
}
try {
    $env:DSH_HOME = $trial
    $tool = Join-Path $trial 'skills/devflow/feedback.ps1'
    $box = Join-Path $trial 'devflow/feedback.md'
    & $install
    & $install -Check
    Expect (& $tool -Summary) 'disabled'
    Expect (& $tool -Record reread -TaskKey 'sample') 'disabled'
    Expect (Test-Path $box) 'False'
    Expect (& $tool -Enable) 'enabled'
    Expect (& $tool -Summary) 'empty'
    Expect (& $tool -Record paperwork -TaskKey 'sample-private-key') 'recorded'
    $stamp = (Get-Item $box).LastWriteTimeUtc.Ticks
    Expect (& $tool -Record paperwork -TaskKey ' SAMPLE-private-key ') 'duplicate'
    Expect (& $tool -Enable) 'enabled'
    Expect (Get-Item $box).LastWriteTimeUtc.Ticks $stamp
    Expect (& $tool -Record boundary -TaskKey 'sample-private-key') 'recorded'
    Expect (& $tool -Record paperwork -TaskKey 'sample-2') 'recorded'
    $version = [regex]::Match([IO.File]::ReadAllText((Join-Path $root 'skills/devflow/SKILL.md')),'version: "([\d.]+)"').Groups[1].Value
    $digest = (Get-FileHash $box).Hash
    Expect (& $tool -Summary) "$version boundary 1|$version paperwork 2"
    Expect ([IO.File]::ReadAllText($box).Contains('sample')) 'False'
    $rejected = $false
    try { & $tool -Record 'unlisted' -TaskKey 'sample' } catch { $rejected = $true }
    Expect $rejected 'True'
    & $install -Update
    Expect (Get-FileHash $box).Hash $digest
    [IO.File]::AppendAllText($box,"invalid`n")
    $damaged = (Get-FileHash $box).Hash
    $blocked = $false
    try { & $tool -Record stale -TaskKey 'sample' } catch { $blocked = $true }
    Expect $blocked 'True'
    Expect (Get-FileHash $box).Hash $damaged
    'PASS: disabled, opt-in, grouping, duplicate suppression, privacy, integrity, read-only summary'
} finally {
    $env:DSH_HOME = $before
    $actual = (Resolve-Path -LiteralPath $trial).Path
    if ($actual -ne $trial -or [IO.Path]::GetDirectoryName($actual) -ne [IO.Path]::TrimEndingDirectorySeparator($tmp) -or
        [IO.Path]::GetFileName($actual) -notmatch '^devflow-test-[a-f0-9]{32}$' -or (Get-Item $actual).LinkType -or
        (Get-ChildItem -LiteralPath $actual -Recurse -Force | Where-Object LinkType)) { throw '测试目录异常，未清理' }
    Remove-Item -LiteralPath $actual -Recurse -Force
}
