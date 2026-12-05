<#
    The two fixes every imported 1.1.1.13 GSC tree needs. Shared by tools\import-data.ps1 and the direct
    tools\codol_build_compat_pack.ps1 build so a packed tree is identical either way. Idempotent: a tree that
    already carries a fix is left alone.

      . "$PSScriptRoot\codol_patch_scripts.ps1"
      Update-ServerScripts <scripts dir>

    SPDX-License-Identifier: AGPL-3.0-or-later
#>
function Update-ServerScripts([string] $scripts) {
    if (-not $scripts -or -not (Test-Path -LiteralPath $scripts)) { return }

    # The mounted C1 challenge table ends with zm_* rows. _missions::buildChallegeInfo asserts every
    # row starts ch_/pr_ and dies on the first zm row, which aborts rank/challenge init on every MP
    # map (qconsole 2026-12-03). The zm rows belong to _zombiemode_challenges; skip them here.
    $missions = Join-Path $scripts 'maps\mp\gametypes\_missions.gsc'
    if (Test-Path -LiteralPath $missions) {
        $text = [IO.File]::ReadAllText($missions)
        $old = 'assertEx( isSubStr( refString, "ch_" ) || isSubStr( refString, "pr_" ), "Invalid challenge name: " + refString + " found in " + tableName );'
        $loop = $text.IndexOf('for ( index = 1; refString != ""; index++ )')
        $pos = if ($loop -ge 0) { $text.IndexOf($old, $loop) } else { -1 }
        if ($pos -ge 0) {
            $new = "`t`tif ( !isSubStr( refString, `"ch_`" ) && !isSubStr( refString, `"pr_`" ) )`r`n`t`t{`r`n`t`t`trefString = tableLookupByRow( tableName, index, CH_REF_COL );`r`n`t`t`tcontinue;`r`n`t`t}"
            $text = $text.Substring(0, $pos) + $new + $text.Substring($pos + $old.Length)
            [IO.File]::WriteAllText($missions, $text)
            Write-Host '  patched _missions.gsc: skip non-MP challenge rows'
        }
    }

    # _teams.gsc's developer-only playerConnectedTest reads getPlayerData("experience") for every
    # level player. Bots and unbound test clients have no secure profile, so developer 1 floods the
    # log with a script error. Gate the probe behind an opt-in dvar; the function stays available.
    $teams = Join-Path $scripts 'maps\mp\gametypes\_teams.gsc'
    if (Test-Path -LiteralPath $teams) {
        $text = [IO.File]::ReadAllText($teams)
        if ($text.Contains('thread playerConnectedTest();') -and
            -not $text.Contains('scr_playerConnectedTest')) {
            $nl = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }
            $old = "`tthread playerConnectedTest();"
            $new = "`tif ( getdvarint( `"scr_playerConnectedTest`" ) == 1 )${nl}`t`tthread playerConnectedTest();"
            [IO.File]::WriteAllText($teams, $text.Replace($old, $new))
            Write-Host '  patched _teams.gsc: playerConnectedTest is opt-in'
        }
    }
}
