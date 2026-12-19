#requires -Version 7.2
[CmdletBinding(DefaultParameterSetName='Summary')]
param(
    [Parameter(ParameterSetName='Enable', Mandatory)][switch]$Enable,
    [Parameter(ParameterSetName='Summary')][switch]$Summary,
    [Parameter(ParameterSetName='Record', Mandatory)]
    [ValidateSet('reread','paperwork','confirmation','stale','handoff','evidence','boundary')][string]$Record,
    [Parameter(ParameterSetName='Record', Mandatory)][ValidateLength(1,512)][string]$TaskKey
)
$ErrorActionPreference = 'Stop'
$version = '1.1.0'
$root = if ($env:DSH_HOME) { $env:DSH_HOME } else { Join-Path $HOME '.dsh' }
if (![IO.Path]::IsPathFullyQualified($root) -or $root -match '^[\\/]{2}') { throw '需要本机 DSH 用户目录' }
$root = [IO.Path]::GetFullPath($root)
$dir = Join-Path $root 'devflow'
$path = Join-Path $dir 'feedback.md'
$installed = Join-Path $root 'skills/devflow'
if ($PSScriptRoot -ne $installed) { throw '仅从用户级安装目录调用' }
foreach ($item in @($root,(Join-Path $root 'skills'),$installed,$PSCommandPath,$dir,$path)) {
    $node = Get-Item -LiteralPath $item -Force -ErrorAction SilentlyContinue
    if ($node -and ($node.LinkType -or ($node.Attributes -band [IO.FileAttributes]::ReparsePoint))) { throw '拒绝链接路径' }
}
$encoding = [Text.UTF8Encoding]::new($false,$true)
$header = "# DevFlow Lite · 本机反馈`n`n| 技能版本 | 类别 | 任务指纹 |`n|---|---|---|`n"
if (!(Test-Path -LiteralPath $path)) {
    if (!$Enable) { 'disabled'; return }
    [IO.Directory]::CreateDirectory($dir) | Out-Null
    $stream = [IO.File]::Open($path,'CreateNew','Write','None')
    try { $stream.Write($encoding.GetBytes($header)) } finally { $stream.Dispose() }
    'enabled'; return
}
$write = $PSCmdlet.ParameterSetName -eq 'Record'
$access = if ($write) { 'ReadWrite' } else { 'Read' }
$stream = [IO.File]::Open($path,'Open',$access,'None')
try {
    if ($stream.Length -gt 4194304) { throw '需要人工检查反馈大小' }
    $reader = [IO.StreamReader]::new($stream,$encoding,$false,4096,$true)
    try { $text = $reader.ReadToEnd() } finally { $reader.Dispose() }
    if (!$text.StartsWith($header,[StringComparison]::Ordinal) -or !$text.EndsWith("`n")) { throw '未识别的反馈格式' }
    $seen = @{}
    $counts = @{}
    foreach ($line in $text.Substring($header.Length).Split("`n")) {
        if (!$line) { continue }
        if ($line -cnotmatch '^\| (\d+\.\d+\.\d+) \| (reread|paperwork|confirmation|stale|handoff|evidence|boundary) \| ([0-9a-f]{32}) \|$') { throw '反馈记录异常，请人工核对' }
        $key = "$($Matches[2])/$($Matches[3])"
        if (!$seen[$key]) { $counts["$($Matches[1]) $($Matches[2])"]++; $seen[$key] = $true }
    }
    if ($Enable) { 'enabled'; return }
    if (!$write) {
        if (!$counts.Count) { 'empty'; return }
        foreach ($group in ($counts.Keys | Sort-Object)) { "$group $($counts[$group])" }
        return
    }
    if (!$TaskKey.Trim()) { throw '缺少任务标识' }
    $code = $Record.ToLowerInvariant()
    $hash = [Security.Cryptography.SHA256]::HashData($encoding.GetBytes($TaskKey.Trim().ToLowerInvariant()))
    $id = [Convert]::ToHexString($hash).Substring(0,32).ToLowerInvariant()
    if ($seen["$code/$id"]) { 'duplicate'; return }
    $row = $encoding.GetBytes("| $version | $code | $id |`n")
    $stream.Position = $stream.Length
    $stream.Write($row)
    $stream.Flush($true)
    'recorded'
} finally { $stream.Dispose() }
