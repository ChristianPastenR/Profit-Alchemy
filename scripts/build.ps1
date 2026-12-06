<#
.SYNOPSIS
    Checks and packages Profit-Alchemy for CurseForge, and optionally installs it into WoW.

.DESCRIPTION
    1. Reads Profit-Alchemy.toc and checks that every listed file exists.
    2. Checks encoding (UTF-8, no BOM) and, if luac is on the PATH, Lua syntax.
    3. Checks the translations in Languages\*\Strings.lua against the keys the code uses.
    4. Builds dist\Profit-Alchemy\ with the version written into the .toc.
    5. Zips it as dist\Profit-Alchemy-<version>.zip (the file to upload to CurseForge).
    6. With -Install, copies the package into the game's AddOns folder.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File scripts\build.ps1
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File scripts\build.ps1 -Install
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File scripts\build.ps1 -Version 1.2.1 -NoZip -Install
#>
param(
    [string]$Version,
    [switch]$Install,
    [string]$WowPath = 'C:\World of Warcraft\_forever_',
    [switch]$NoZip
)

$ErrorActionPreference = 'Stop'
$name = 'Profit-Alchemy'
$root = Split-Path -Parent $PSScriptRoot
$toc = Join-Path $root "$name.toc"
$dist = Join-Path $root 'dist'
$stage = Join-Path $dist $name
$problems = New-Object System.Collections.Generic.List[string]
$strictUtf8 = New-Object System.Text.UTF8Encoding($false, $true)

function Step($text) { Write-Host "==> $text" -ForegroundColor Cyan }
function Problem($text) { $problems.Add($text); Write-Host "    ERROR: $text" -ForegroundColor Red }
function Note($text) { Write-Host "    $text" }

function Read-Text($path) {
    $bytes = [IO.File]::ReadAllBytes($path)
    if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
        Problem "$path has a UTF-8 BOM (save it as UTF-8 without BOM)."
        $bytes = $bytes[3..($bytes.Length - 1)]
    }
    try { return $strictUtf8.GetString($bytes) } catch { Problem "$path is not valid UTF-8."; return '' }
}

# --- Version ---------------------------------------------------------------------------------
if (-not $Version) {
    Push-Location $root
    try {
        $tag = (& git describe --tags --exact-match 2>$null)
        if ($LASTEXITCODE -eq 0 -and $tag) { $Version = $tag.Trim() -replace '^v', '' }
    } catch { }
    Pop-Location
}
if (-not $Version) {
    $changelog = Join-Path $root 'CHANGELOG.md'
    if (Test-Path $changelog) {
        $match = Select-String -Path $changelog -Pattern '^## \[(\d+\.\d+\.\d+[^\]]*)\]' | Select-Object -First 1
        if ($match) { $Version = $match.Matches[0].Groups[1].Value }
    }
}
if (-not $Version) { $Version = 'dev' }
Step "Profit-Alchemy $Version"

# --- TOC -------------------------------------------------------------------------------------
Step 'Checking the .toc'
$tocText = Read-Text $toc
$files = @()
foreach ($line in ($tocText -split "`r?`n")) {
    $entry = $line.Trim()
    if ($entry -eq '' -or $entry.StartsWith('#')) { continue }
    $entry = ($entry -split '\s+\[')[0].Trim()
    $files += $entry
    if (-not (Test-Path (Join-Path $root $entry))) { Problem "The .toc lists $entry but the file does not exist." }
}
if ($tocText -notmatch '(?m)^## Interface:\s*\d+') { Problem 'The .toc has no "## Interface:" line.' }
Note ("{0} files listed" -f $files.Count)

# --- Lua -------------------------------------------------------------------------------------
Step 'Checking Lua files'
$luaFiles = Get-ChildItem -Path $root -Recurse -Filter *.lua | Where-Object { $_.FullName -notlike "$dist*" }
$sources = @{}
foreach ($file in $luaFiles) { $sources[$file.FullName] = Read-Text $file.FullName }
$luac = $null
foreach ($candidate in 'luac5.1', 'luac51', 'luac', 'luac5.4') {
    $command = Get-Command $candidate -ErrorAction SilentlyContinue
    if ($command) { $luac = $command.Source; break }
}
if ($luac) {
    foreach ($file in $luaFiles) {
        $output = & $luac -p $file.FullName 2>&1
        if ($LASTEXITCODE -ne 0) { Problem "Lua syntax error: $output" }
    }
    Note ("Syntax checked with {0}" -f (Split-Path -Leaf $luac))
} else {
    Note 'luac was not found on the PATH: Lua syntax check skipped (install Lua 5.1 to enable it).'
}

# --- Translations ----------------------------------------------------------------------------
Step 'Checking translations'
$literal = '"((?:[^"\\\r\n]|\\.)*)"'
$codeKeys = New-Object System.Collections.Generic.HashSet[string]
$codeLiterals = New-Object System.Collections.Generic.HashSet[string]
foreach ($file in $luaFiles) {
    if ($file.FullName -like '*\Languages\*') { continue }
    # Comment lines are ignored so examples in comments are not taken as keys.
    $text = (($sources[$file.FullName] -split "`r?`n") | Where-Object { -not $_.TrimStart().StartsWith('--') }) -join "`n"
    foreach ($m in [regex]::Matches($text, 'L\[' + $literal + '\]')) { [void]$codeKeys.Add($m.Groups[1].Value) }
    foreach ($m in [regex]::Matches($text, '(?m)Localize\(.*,\s*' + $literal + '\)[^\r\n"]*$')) { [void]$codeKeys.Add($m.Groups[1].Value) }
    foreach ($m in [regex]::Matches($text, $literal)) { [void]$codeLiterals.Add($m.Groups[1].Value) }
}
$placeholder = '%[-0-9.]*[sdf%]'
foreach ($folder in (Get-ChildItem (Join-Path $root 'Languages') -Directory)) {
    $stringsFile = Join-Path $folder.FullName 'Strings.lua'
    if (-not (Test-Path $stringsFile)) { Problem "$($folder.Name) has no Strings.lua."; continue }
    if (-not (Test-Path (Join-Path $folder.FullName 'flag.tga'))) { Problem "$($folder.Name) has no flag.tga." }
    if ($tocText -notmatch [regex]::Escape("Languages\$($folder.Name)\Strings.lua")) { Problem "$($folder.Name) is not listed in the .toc." }
    $table = New-Object System.Collections.Hashtable([StringComparer]::Ordinal)
    foreach ($m in [regex]::Matches($sources[$stringsFile], '\[' + $literal + '\]\s*=\s*' + $literal)) {
        $table[$m.Groups[1].Value] = $m.Groups[2].Value
    }
    foreach ($key in $table.Keys) {
        if (-not $codeLiterals.Contains($key)) { Problem "$($folder.Name): the key is not used by the code: $key" }
        $left = ([regex]::Matches($key, $placeholder) | ForEach-Object { $_.Value } | Sort-Object) -join ' '
        $right = ([regex]::Matches($table[$key], $placeholder) | ForEach-Object { $_.Value } | Sort-Object) -join ' '
        if ($left -ne $right) { Problem "$($folder.Name): different placeholders in: $key" }
    }
    $missing = @($codeKeys | Where-Object { -not $table.ContainsKey($_) })
    if ($folder.Name -eq 'enUS') {
        foreach ($key in $missing) { Problem "enUS (default language) is missing: $key" }
    }
    Note ("{0}: {1} translations, {2} keys fall back to Spanish" -f $folder.Name, $table.Count, $missing.Count)
}

if ($problems.Count -gt 0) {
    Write-Host ("Build stopped: {0} problem(s)." -f $problems.Count) -ForegroundColor Red
    exit 1
}

# --- Package ---------------------------------------------------------------------------------
Step "Building $stage"
if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
New-Item -ItemType Directory -Force $stage | Out-Null
$package = New-Object System.Collections.Generic.List[string]
foreach ($entry in $files) { $package.Add($entry) }
foreach ($folder in 'Media', 'Languages') {
    $path = Join-Path $root $folder
    if (Test-Path $path) {
        Get-ChildItem $path -Recurse -File | Where-Object { $_.Extension -ne '.md' } | ForEach-Object {
            $relative = $_.FullName.Substring($root.Length + 1)
            if (-not $package.Contains($relative)) { $package.Add($relative) }
        }
    }
}
if (Test-Path (Join-Path $root 'LICENSE')) { $package.Add('LICENSE') }
foreach ($relative in $package) {
    $target = Join-Path $stage $relative
    New-Item -ItemType Directory -Force (Split-Path -Parent $target) | Out-Null
    Copy-Item (Join-Path $root $relative) $target
}
$stagedToc = Join-Path $stage "$name.toc"
[IO.File]::WriteAllText($stagedToc, $tocText.Replace('@project-version@', $Version), (New-Object System.Text.UTF8Encoding($false)))
Note ("{0} files" -f ($package.Count + 1))

if (-not $NoZip) {
    $zip = Join-Path $dist "$name-$Version.zip"
    Step "Zipping $zip"
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    if (Test-Path $zip) { Remove-Item $zip -Force }
    $archive = [IO.Compression.ZipFile]::Open($zip, [IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($file in (Get-ChildItem $stage -Recurse -File)) {
            # Forward slashes: CurseForge and the WoW launcher expect them inside the zip.
            $entry = "$name/" + $file.FullName.Substring($stage.Length + 1).Replace('\', '/')
            [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, $file.FullName, $entry, [IO.Compression.CompressionLevel]::Optimal)
        }
    } finally {
        $archive.Dispose()
    }
    Note ("{0:N0} KB" -f ((Get-Item $zip).Length / 1KB))
}

# --- Install ---------------------------------------------------------------------------------
if ($Install) {
    $addons = Join-Path $WowPath 'Interface\AddOns'
    if (-not (Test-Path $addons)) { Write-Host "AddOns folder not found: $addons" -ForegroundColor Red; exit 1 }
    $target = Join-Path $addons $name
    Step "Installing into $target"
    if (Test-Path $target) {
        $item = Get-Item $target -Force
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            Write-Host "    $target is a link; not touching it." -ForegroundColor Yellow
            exit 1
        }
        if (-not (Test-Path (Join-Path $target "$name.toc"))) {
            Write-Host "    $target exists but is not a Profit-Alchemy install; not touching it." -ForegroundColor Yellow
            exit 1
        }
        Remove-Item $target -Recurse -Force
    }
    Copy-Item $stage $target -Recurse
    if (Get-Process Wow -ErrorAction SilentlyContinue) {
        Note 'WoW is running: use /reload for Lua changes; restart the game if the .toc changed.'
    }
}

Write-Host "Done." -ForegroundColor Green
