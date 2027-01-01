[CmdletBinding()]
param(
    [ValidateSet('', 'compact', 'full')]
    [string]$Tier = '',

    [string[]]$Agent = @(),

    [ValidateSet('user', 'project')]
    [string]$Scope = 'user',

    [switch]$DryRun,
    [switch]$Uninstall,
    [switch]$Tokens,
    [switch]$Help
)

$ErrorActionPreference = 'Stop'
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$StartMarker = '<!-- third-angle:start -->'
$EndMarker = '<!-- third-angle:end -->'

function Show-Help {
    @"
third-angle installer (Windows PowerShell)

Usage:
  .\install.ps1 [options]

Options:
  -Tier <compact|full>        Rule tier (compact = default daily; full = power-user + /audit)
  -Agent <list>               Target(s): all, claude, codex, agy, gemini, print (comma-separated)
  -Scope <user|project>       Install globally for user (default) or inside current directory
  -DryRun                     Preview exact file operations without modifying anything
  -Uninstall                  Surgically remove third-angle markers and skill files
  -Tokens                     Show live computed token counts and exit
  -Help                       Show this help text

Examples:
  .\install.ps1
  .\install.ps1 -Tier compact -Agent all -Scope user
  .\install.ps1 -Tier full -Agent claude,agy -Scope project
  .\install.ps1 -Uninstall -Agent all -Scope user
"@ | Write-Output
}

function Measure-TextStats {
    param([string]$Text)
    $norm = $Text -replace "`r`n", "`n"
    $chars = $norm.Length
    $trimmed = $norm.Trim()
    $words = if ($trimmed.Length -gt 0) { ($trimmed -split '\s+').Count } else { 0 }
    $charTok = [int][Math]::Ceiling($chars / 4.0)
    $wordTok = [int][Math]::Round($words * 1.3)
    [PSCustomObject]@{
        Chars = $chars
        Words = $words
        Min   = [Math]::Min($charTok, $wordTok)
        Max   = [Math]::Max($charTok, $wordTok)
    }
}

function Get-FrontmatterText {
    param([string]$Text)
    $norm = $Text -replace "`r`n", "`n"
    if ($norm -match '(?s)^---\n.*?\n---\n?') {
        return $Matches[0]
    }
    return ''
}

function Show-TokenTable {
    $ccText = Get-Content -Raw -Encoding UTF8 (Join-Path $ScriptDir 'variants\compact\CORE_RULE.md')
    $fcText = Get-Content -Raw -Encoding UTF8 (Join-Path $ScriptDir 'variants\full\CORE_RULE.md')
    $csText = Get-Content -Raw -Encoding UTF8 (Join-Path $ScriptDir 'variants\compact\SKILL.md')
    $fsText = Get-Content -Raw -Encoding UTF8 (Join-Path $ScriptDir 'variants\full\SKILL.md')

    $cc = Measure-TextStats $ccText
    $fc = Measure-TextStats $fcText
    $cs = Measure-TextStats $csText
    $fs = Measure-TextStats $fsText
    $cfm = Measure-TextStats (Get-FrontmatterText $csText)
    $ffm = Measure-TextStats (Get-FrontmatterText $fsText)

    $saveMin = [Math]::Max(0, $fc.Min - $cc.Min)
    $saveMax = [Math]::Max(0, $fc.Max - $cc.Max)

    Write-Output 'Third-Angle Live Token Footprint (estimated from repo files)'
    Write-Output 'Estimator: range between ~1.3 tokens/word and ~4 chars/token (estimates only)'
    Write-Output '----------------------------------------------------------------------------'
    Write-Output ('{0,-26} {1,9} {2,8}   {3}' -f 'Tier & Loading Mode', 'Chars', 'Words', 'Est. Tokens / Turn')
    Write-Output '----------------------------------------------------------------------------'
    Write-Output ('{0,-26} {1,9} {2,8}   ~{3}-{4} tokens  [Default daily]' -f 'compact (Always-On Core)', $cc.Chars, $cc.Words, $cc.Min, $cc.Max)
    Write-Output ('{0,-26} {1,9} {2,8}   ~{3}-{4} tokens  [Power-user / /audit]' -f 'full    (Always-On Core)', $fc.Chars, $fc.Words, $fc.Min, $fc.Max)
    Write-Output ('{0,-26} {1,9} {2,8}   ~{3}-{4} tokens  (lazy; full body ~{5}-{6})' -f 'compact SKILL frontmatter', $cfm.Chars, $cfm.Words, $cfm.Min, $cfm.Max, $cs.Min, $cs.Max)
    Write-Output ('{0,-26} {1,9} {2,8}   ~{3}-{4} tokens  (lazy; full body ~{5}-{6})' -f 'full    SKILL frontmatter', $ffm.Chars, $ffm.Words, $ffm.Min, $ffm.Max, $fs.Min, $fs.Max)
    Write-Output '----------------------------------------------------------------------------'
    Write-Output 'Estimated Always-On Savings (choosing compact over full):'
    Write-Output ("  - Per prompt / turn:   ~{0:N0}-{1:N0} tokens saved" -f $saveMin, $saveMax)
    Write-Output ("  - Per 20-turn session: ~{0:N0}-{1:N0} tokens saved" -f ($saveMin * 20), ($saveMax * 20))
    Write-Output ("  - Per 100-turn day:    ~{0:N0}-{1:N0} tokens saved" -f ($saveMin * 100), ($saveMax * 100))
    Write-Output ''
    Write-Output 'Always-on vs. Lazy-loaded:'
    Write-Output '  - Core rules (CLAUDE.md, AGENTS.md, GEMINI.md, Saved Info) load on EVERY turn.'
    Write-Output '  - SKILL.md only loads its YAML frontmatter until triggered, so full SKILL.md'
    Write-Output '    gives you the /audit red-team mode on demand with minimal always-on cost.'
}

function Write-Utf8NoBom {
    param([string]$Path, [string]$Content)
    $parent = Split-Path -Parent $Path
    if ($parent -and -not (Test-Path $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, ($Content -replace "`r`n", "`n"), $utf8NoBom)
}

function Upsert-MarkedBlock {
    param([string]$TargetPath, [string]$Body)
    $block = "$StartMarker`n$($Body.Trim())`n$EndMarker`n"

    if (-not (Test-Path $TargetPath)) {
        if ($DryRun) {
            Write-Output "[dry-run] CREATE $TargetPath (with marked third-angle block)"
            return
        }
        Write-Utf8NoBom -Path $TargetPath -Content $block
        Write-Output "[created] $TargetPath"
        return
    }

    $raw = Get-Content -Raw -Encoding UTF8 $TargetPath
    $existing = if ($null -eq $raw) { '' } else { ([string]$raw) -replace "`r`n", "`n" }
    $startIdx = $existing.IndexOf($StartMarker)
    $endIdx = $existing.IndexOf($EndMarker)

    if (($startIdx -eq -1) -ne ($endIdx -eq -1) -or ($startIdx -ne -1 -and $endIdx -lt $startIdx)) {
        throw "Corrupted third-angle markers in $TargetPath. Please inspect manually."
    }

    if ($startIdx -ne -1) {
        $before = $existing.Substring(0, $startIdx)
        $after = $existing.Substring($endIdx + $EndMarker.Length) -replace '^\n', ''
        $updated = "$before$block$after"
        $action = 'updated'
    } elseif ($existing.Length -eq 0) {
        $updated = $block
        $action = 'updated'
    } else {
        $sep = if ($existing.EndsWith("`n`n")) { '' } elseif ($existing.EndsWith("`n")) { "`n" } else { "`n`n" }
        $updated = "$existing$sep$block"
        $action = 'appended'
    }

    if ($DryRun) {
        Write-Output "[dry-run] $($action.ToUpper()) $TargetPath"
        return
    }
    Write-Utf8NoBom -Path $TargetPath -Content $updated
    Write-Output "[$action] $TargetPath"
}

function Remove-MarkedBlock {
    param([string]$TargetPath)
    if (-not (Test-Path $TargetPath)) { return }

    $raw = Get-Content -Raw -Encoding UTF8 $TargetPath
    $existing = if ($null -eq $raw) { '' } else { ([string]$raw) -replace "`r`n", "`n" }
    $startIdx = $existing.IndexOf($StartMarker)
    $endIdx = $existing.IndexOf($EndMarker)

    if ($startIdx -eq -1 -and $endIdx -eq -1) {
        Write-Output "[skip] No third-angle block found in $TargetPath"
        return
    }
    if (($startIdx -eq -1) -ne ($endIdx -eq -1) -or $endIdx -lt $startIdx) {
        throw "Corrupted third-angle markers in $TargetPath. Please clean up manually."
    }

    $before = ($existing.Substring(0, $startIdx)) -replace '\n+$', ''
    $after = ($existing.Substring($endIdx + $EndMarker.Length)) -replace '^\n+', ''
    $combined = if ($before -and $after) { "$before`n`n$after`n" } elseif ($before) { "$before`n" } elseif ($after) { "$after`n" } else { '' }

    if ($DryRun) {
        Write-Output "[dry-run] REMOVE marked block from $TargetPath"
        return
    }
    Write-Utf8NoBom -Path $TargetPath -Content $combined
    Write-Output "[cleaned] Removed third-angle block from $TargetPath"
}

if ($Help) { Show-Help; exit 0 }
if ($Tokens) { Show-TokenTable; exit 0 }

$scopeExplicit = $PSBoundParameters.ContainsKey('Scope')

$agentFlat = ($Agent -join ',').Trim()

if ([string]::IsNullOrWhiteSpace($agentFlat) -or (-not $Uninstall -and [string]::IsNullOrWhiteSpace($Tier))) {
    Write-Output ''
    Show-TokenTable
    Write-Output ''

    if (-not $Uninstall -and [string]::IsNullOrWhiteSpace($Tier)) {
        Write-Output 'Choose tier:'
        Write-Output '  1) compact  [Default daily tier: saves tokens on every turn]'
        Write-Output '  2) full     [Power-user tier: full protocol + /audit red-team mode]'
        $tAns = (Read-Host 'Tier [1]').Trim().ToLower()
        $Tier = if ($tAns -eq '2' -or $tAns -eq 'full') { 'full' } else { 'compact' }
    }

    if ([string]::IsNullOrWhiteSpace($agentFlat)) {
        Write-Output ''
        Write-Output 'Choose target platform(s):'
        Write-Output '  1) all      (Claude Code + Codex CLI + Antigravity + Gemini Skills bundle)'
        Write-Output '  2) claude   (Claude Code)'
        Write-Output '  3) codex    (OpenAI Codex CLI)'
        Write-Output '  4) agy      (Antigravity)'
        Write-Output '  5) gemini   (Gemini Skills folder + Saved Info snippet)'
        Write-Output '  6) print    (Print prompt to stdout for ChatGPT, Cursor, OpenCode, local LLMs)'
        $aAns = (Read-Host 'Platform [1]').Trim().ToLower()
        $agentFlat = switch ($aAns) {
            ''  { 'all' }
            '1' { 'all' }
            '2' { 'claude' }
            '3' { 'codex' }
            '4' { 'agy' }
            '5' { 'gemini' }
            '6' { 'print' }
            default { $aAns }
        }
    }

    if (-not $scopeExplicit -and $agentFlat -ne 'print') {
        Write-Output ''
        Write-Output 'Install scope:'
        Write-Output '  1) user     (Global home directory config)'
        Write-Output '  2) project  (Current working directory)'
        $sAns = (Read-Host 'Scope [1]').Trim().ToLower()
        $Scope = if ($sAns -eq '2' -or $sAns -eq 'project') { 'project' } else { 'user' }
    }
}

if ([string]::IsNullOrWhiteSpace($Tier)) { $Tier = 'compact' }
$CoreSrc = Join-Path $ScriptDir "variants\$Tier\CORE_RULE.md"
$SkillSrc = Join-Path $ScriptDir "variants\$Tier\SKILL.md"
$CoreBody = Get-Content -Raw -Encoding UTF8 $CoreSrc
$SkillBody = Get-Content -Raw -Encoding UTF8 $SkillSrc

if ($agentFlat.ToLower() -eq 'print') {
    Write-Output $CoreBody.Trim()
    exit 0
}

$rawAgents = $agentFlat.ToLower().Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ }
$validAgents = @('all', 'claude', 'codex', 'agy', 'gemini')
foreach ($a in $rawAgents) {
    if ($validAgents -notcontains $a) {
        throw "Invalid -Agent value '$a'. Expected: all, claude, codex, agy, gemini, print."
    }
}
$targets = if ($rawAgents -contains 'all') { @('claude', 'codex', 'agy', 'gemini') } else { $rawAgents | Select-Object -Unique }

$homeDir = [Environment]::GetFolderPath('UserProfile')
$cwdDir = (Get-Location).Path
$baseDir = if ($Scope -eq 'user') { $homeDir } else { $cwdDir }

$modeLabel = if ($Uninstall) { 'UNINSTALL' } else { "INSTALL ($Tier)" }
$dryLabel = if ($DryRun) { ' | DRY-RUN' } else { '' }
Write-Output "`nMode: $modeLabel | Scope: $Scope | Targets: $($targets -join ', ')$dryLabel`n"

foreach ($t in $targets) {
    $coreTarget = $null
    $skillTarget = $null
    switch ($t) {
        'claude' {
            $skillTarget = Join-Path $baseDir '.claude\skills\third-angle\SKILL.md'
            $coreTarget = if ($Scope -eq 'user') { Join-Path $homeDir '.claude\CLAUDE.md' } else { Join-Path $cwdDir 'CLAUDE.md' }
        }
        'codex' {
            $skillTarget = Join-Path $baseDir '.codex\skills\third-angle\SKILL.md'
            $coreTarget = if ($Scope -eq 'user') { Join-Path $homeDir '.codex\AGENTS.md' } else { Join-Path $cwdDir 'AGENTS.md' }
        }
        'agy' {
            $skillTarget = Join-Path $baseDir '.agents\skills\third-angle\SKILL.md'
            $coreTarget = if ($Scope -eq 'user') { Join-Path $homeDir '.gemini\GEMINI.md' } else { Join-Path $cwdDir '.agents\rules\third-angle.md' }
        }
        'gemini' {
            $skillTarget = Join-Path $baseDir 'third-angle-gemini-skill\third-angle\SKILL.md'
        }
    }

    if ($Uninstall) {
        if ($coreTarget) { Remove-MarkedBlock -TargetPath $coreTarget }
        if ($skillTarget) {
            if (-not (Test-Path $skillTarget)) {
                Write-Output "[skip] Not present: $skillTarget"
            } elseif ($DryRun) {
                Write-Output "[dry-run] DELETE $skillTarget"
            } else {
                Remove-Item -Force $skillTarget
                $parentDir = Split-Path -Parent $skillTarget
                if ((Get-ChildItem -Force $parentDir -ErrorAction SilentlyContinue).Count -eq 0) {
                    Remove-Item -Force $parentDir -ErrorAction SilentlyContinue
                }
                Write-Output "[removed] $skillTarget"
            }
        }
    } else {
        if ($coreTarget) { Upsert-MarkedBlock -TargetPath $coreTarget -Body $CoreBody }
        if ($skillTarget) {
            if ($DryRun) {
                Write-Output "[dry-run] WRITE $skillTarget"
            } else {
                Write-Utf8NoBom -Path $skillTarget -Content $SkillBody
                Write-Output "[installed] $skillTarget"
            }
        }
        if ($t -eq 'gemini') {
            Write-Output "`n--- Gemini Saved Info Snippet (copy into Gemini -> Settings -> Saved Info) ---"
            Write-Output $CoreBody.Trim()
            Write-Output "--- End Gemini Saved Info Snippet ---"
            Write-Output "Upload folder created at: $(Split-Path -Parent $skillTarget)`n"
        }
    }
}

Write-Output $(if ($DryRun) { "`nDry run complete. No files were changed." } else { "`nDone." })
