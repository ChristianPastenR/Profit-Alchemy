<#
.SYNOPSIS
    Copies the saved data of the old addon names (AlquimiaRentable, AlquimiaGanancias) to Profit-Alchemy.

.DESCRIPTION
    For every character, creates WTF\...\SavedVariables\Profit-Alchemy.lua from AlquimiaRentable.lua
    (or AlquimiaGanancias.lua) and renames the variables. The original files are kept.
    Close WoW first: the game rewrites saved variables when it exits.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File scripts\migrate-saved-variables.ps1
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File scripts\migrate-saved-variables.ps1 -Force
#>
param(
    [string]$WowPath = 'C:\World of Warcraft\_forever_',
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
$accounts = Join-Path $WowPath 'WTF\Account'
if (-not (Test-Path $accounts)) { Write-Host "WTF folder not found: $accounts" -ForegroundColor Red; exit 1 }
if (Get-Process Wow -ErrorAction SilentlyContinue) {
    Write-Host 'WoW is running. Close it first, or the game may overwrite the data when it exits.' -ForegroundColor Yellow
}

$sources = @(
    @{ File = 'AlquimiaRentable.lua'; Recipes = 'AlquimiaRentableRecetas'; Db = 'AlquimiaRentableDB' },
    @{ File = 'AlquimiaGanancias.lua'; Recipes = 'AlquimiaGananciasRecetas'; Db = 'AlquimiaGananciasDB' }
)
$utf8 = New-Object System.Text.UTF8Encoding($false)
$done = 0
foreach ($folder in (Get-ChildItem $accounts -Recurse -Directory -Filter SavedVariables)) {
    $target = Join-Path $folder.FullName 'Profit-Alchemy.lua'
    if ((Test-Path $target) -and -not $Force) { continue }
    foreach ($source in $sources) {
        $path = Join-Path $folder.FullName $source.File
        if (-not (Test-Path $path)) { continue }
        $text = [IO.File]::ReadAllText($path, $utf8)
        $text = [regex]::Replace($text, '(?m)^' + $source.Recipes + ' = ', 'ProfitAlchemyRecipes = ')
        $text = [regex]::Replace($text, '(?m)^' + $source.Db + ' = ', 'ProfitAlchemyDB = ')
        [IO.File]::WriteAllText($target, $text, $utf8)
        Write-Host "Migrated $path"
        $done++
        break
    }
}
Write-Host ("{0} character(s) migrated." -f $done)
