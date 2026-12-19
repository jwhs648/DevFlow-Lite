#requires -Version 7.2
param([switch]$Check, [string]$OutputDirectory = (Join-Path $PSScriptRoot 'dist'))
$ErrorActionPreference = 'Stop'
$files = @(
    'LICENSE','README.md','CHANGELOG.md','MAINTAINING.md','tests/SCENARIOS.md','install.ps1','pack.ps1',
    'skills/devflow/SKILL.md','skills/devflow/references/adopt.md','skills/devflow/references/check.md',
    'skills/devflow/references/memory.md','skills/devflow/templates/minimal.md',
    'skills/devflow/references/review.md','skills/devflow/feedback.ps1','AGENTS.md','.gitignore','tests/smoke.ps1'
)
$images = @('docs/images/cover.webp','docs/images/decision.png','docs/images/handoff.png','docs/images/trail.webp')
$files += $images
$utf8 = [Text.UTF8Encoding]::new($false,$true)
$docs = @{}
foreach ($file in $files) {
    $path = Join-Path $PSScriptRoot $file
    $part = $PSScriptRoot
    foreach ($segment in $file.Split('/')) {
        $part = Join-Path $part $segment
        if ((Get-Item -LiteralPath $part -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "链接文件 $file" }
    }
    if ($file -cin $images) {
        if (!(Test-Path -LiteralPath $path -PathType Leaf) -or !(Get-Item -LiteralPath $path).Length) { throw "检查首页配图 $file" }
        continue
    }
    $text = $utf8.GetString([IO.File]::ReadAllBytes($path))
    if (!$text.Trim() -or $text[0] -eq [char]65279 -or !$text.EndsWith("`n")) { throw "检查编码及末尾换行 $file" }
    $docs[$file] = $text.Replace("`r`n","`n")
    if ($file.EndsWith('.ps1')) {
        $tokens = $errors = $null
        $null = [Management.Automation.Language.Parser]::ParseFile($path,[ref]$tokens,[ref]$errors)
        if ($errors.Count) { throw "脚本语法错误 $file" }
    } else {
        $html = (ConvertFrom-Markdown -InputObject $text).Html
        foreach ($link in [regex]::Matches($html,'href="([^"]+)"')) {
            $href = [uri]::UnescapeDataString($link.Groups[1].Value.Split('#')[0])
            if (!$href -or $href -match '^https?://') { continue }
            $full = [IO.Path]::GetFullPath($href,[IO.Path]::GetDirectoryName($path))
            $ref = [IO.Path]::GetRelativePath($PSScriptRoot,$full).Replace('\','/')
            if ($ref -cnotin $files) { throw "包内链接无效 $file -> $href" }
        }
    }
}
$entry = $docs['skills/devflow/SKILL.md']
if ($entry -cnotmatch '^---\nname: devflow\ndescription: "[^"\n]+"\nmetadata:\n  version: "(\d+\.\d+\.\d+)"\n---\n') { throw '技能头部无效' }
$version = $Matches[1]
if (!$docs['skills/devflow/feedback.ps1'].Contains("`$version = '$version'")) { throw '反馈版本不一致' }
if (!$entry.Contains("# DevFlow Lite $version`n") -or !$docs['CHANGELOG.md'].Contains("## $version ")) { throw '版本不一致' }
foreach ($doc in 'skills/devflow/references/adopt.md','skills/devflow/templates/minimal.md') {
    if (!$docs[$doc].Contains("devflow:begin v$version ")) { throw "标记版本不一致 $doc" }
}
Write-Output "OK v$version - $($files.Count) files, local links, script syntax, version markers"
if ($Check) { return }
if (!$PSBoundParameters.ContainsKey('OutputDirectory')) { [IO.Directory]::CreateDirectory($OutputDirectory) | Out-Null }
if ((Get-Item -LiteralPath $OutputDirectory -Force).LinkType) { throw '拒绝输出到链接目录' }
$dir = (Resolve-Path -LiteralPath $OutputDirectory).Path
$name = "DevFlow-Lite-v$version"
$zip = Join-Path $dir "$name.zip"
if ((Test-Path -LiteralPath $zip) -or (Test-Path -LiteralPath "$zip.sha256")) { throw '输出已存在，换一个空目录或升级版本。' }
$archive = [IO.Compression.ZipFile]::Open($zip,'Create')
try {
    foreach ($file in $files) {
        $null = [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive,(Join-Path $PSScriptRoot $file),"$name/$file")
    }
} finally { $archive.Dispose() }
$archive = [IO.Compression.ZipFile]::OpenRead($zip)
try {
    if ($archive.Entries.Count -ne $files.Count) { throw 'ZIP 文件数量不一致。' }
    foreach ($file in $files) {
        $stream = $archive.GetEntry("$name/$file").Open()
        try { $actual = (Get-FileHash -InputStream $stream).Hash } finally { $stream.Dispose() }
        if ($actual -ne (Get-FileHash -LiteralPath (Join-Path $PSScriptRoot $file)).Hash) { throw "ZIP 文件校验失败 $file" }
    }
} finally { $archive.Dispose() }
$digest = (Get-FileHash -LiteralPath $zip).Hash.ToLowerInvariant()
[IO.File]::WriteAllText("$zip.sha256","$digest  $name.zip`n",$utf8)
Write-Output "$digest  $name.zip"
