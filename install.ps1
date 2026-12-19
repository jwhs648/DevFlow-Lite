#requires -Version 7.2
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$DshHome = $(if ($env:DSH_HOME) { $env:DSH_HOME } else { Join-Path $HOME '.dsh' }),
    [switch]$Update,
    [switch]$Check
)
$ErrorActionPreference = 'Stop'
$source = Join-Path $PSScriptRoot 'skills/devflow'
$legacy = @('SKILL.md','references/adopt.md','references/check.md','references/memory.md','templates/minimal.md')
$files = $legacy + @('references/review.md','feedback.ps1')
if (![IO.Path]::IsPathFullyQualified($DshHome)) { throw '请指定绝对路径。' }
$root = [IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath($DshHome))
$skills = Join-Path $root 'skills'
$target = Join-Path $skills 'devflow'
function Assert-RegularPath([string]$Path) {
    $entry = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if ($entry -and ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw "拒绝链接路径 $Path" }
}
function Get-BundleSignature([string]$Directory, [switch]$AllowMissing) {
    Assert-RegularPath $Directory
    foreach ($folder in 'references','templates') { Assert-RegularPath (Join-Path $Directory $folder) }
    foreach ($file in $files) {
        $path = Join-Path $Directory $file
        Assert-RegularPath $path
        if ($AllowMissing -and $file -notin $legacy -and !(Test-Path -LiteralPath $path)) { 'absent'; continue }
        (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash
    }
}
foreach ($item in @($root,$skills,$target)) { Assert-RegularPath $item }
if (Test-Path -LiteralPath (Join-Path $skills 'devflow.md')) { throw '已存在同名的单文件技能，请先核对。' }
$expected = (Get-BundleSignature $source) -join ','
$existing = Test-Path -LiteralPath $target
if ($existing) {
    $installed = (Get-BundleSignature $target -AllowMissing) -join ','
    if ($installed -ceq $expected) { Write-Output "OK $($files.Count)/$($files.Count) 与源码一致，未写入 $target"; return }
    if ($Check -or !$Update) { throw '本地副本与源码不同。核对差异后可用 -Update 备份并替换。' }
    $entryFile = Join-Path $target 'SKILL.md'
    $entryText = [IO.File]::ReadAllText($entryFile)
    if ($entryText -notmatch '(?m)^name: devflow\r?$' -or $entryText -notmatch '(?m)^# DevFlow Lite ') { throw '同名目录不是可识别的 DevFlow Lite 安装。' }
} elseif ($Check) { throw "未找到已安装副本 $target" }
if (!$PSCmdlet.ShouldProcess($target, '安装 DevFlow Lite，若替换则保留旧版完整备份')) { return }
$key = [guid]::NewGuid().ToString('N')
$stage = Join-Path $root "devflow-stage-$key"
$backup = Join-Path $root "devflow-backup-$key"
[IO.Directory]::CreateDirectory($skills) | Out-Null
if ((Test-Path -LiteralPath $stage) -or (Test-Path -LiteralPath $backup)) { throw '准备目录冲突。' }
foreach ($file in $files) {
    $out = Join-Path $stage $file
    [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($out)) | Out-Null
    [IO.File]::Copy((Join-Path $source $file),$out,$false)
}
if (((Get-BundleSignature $stage) -join ',') -cne $expected) { throw "准备目录校验失败 $stage" }
if ((Resolve-Path -LiteralPath $stage).Path -ne $stage -or [IO.Path]::GetDirectoryName($stage) -ne $root) { throw '准备目录路径有误。' }
if ($existing) {
    if ((Resolve-Path -LiteralPath $target).Path -ne $target -or [IO.Path]::GetDirectoryName($backup) -ne $root -or ((Get-BundleSignature $target -AllowMissing) -join ',') -cne $installed) { throw '安装目录已变化。' }
    [IO.Directory]::Move($target,$backup)
    Write-Output "已备份 $backup"
}
try { [IO.Directory]::Move($stage,$target) }
catch {
    if ($existing -and !(Test-Path -LiteralPath $target) -and (Resolve-Path -LiteralPath $backup).Path -eq $backup) { [IO.Directory]::Move($backup,$target) }
    throw
}
if (((Get-BundleSignature $target) -join ',') -cne $expected) { throw '安装后校验失败。' }
Write-Output "OK $($files.Count)/$($files.Count) 已安装 $target"
