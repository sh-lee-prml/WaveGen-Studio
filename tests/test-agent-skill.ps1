$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$sandbox = Join-Path $repo ('test-output/skill-'+[Guid]::NewGuid().ToString('N').Substring(0,8))
$app = Join-Path $sandbox 'Studio App'
$profileRoot = Join-Path $sandbox 'Sample User'
$codex = Join-Path $profileRoot '.agents/skills/wavegen-studio'
$claude = Join-Path $profileRoot '.claude/skills/wavegen-studio'
$installer = Join-Path $app 'scripts/install-agent-skill.ps1'
$files = @('SKILL.md','scripts/speak.ps1')
foreach ($name in @('scripts/package-common.ps1','scripts/install-agent-skill.ps1','Install-Agent-Skill.cmd','skills/wavegen-studio/SKILL.md','skills/wavegen-studio/scripts/speak.ps1')) {
    $target = Join-Path $app $name
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $target) | Out-Null
    Copy-Item -LiteralPath (Join-Path $repo $name) -Destination $target
}
New-Item -ItemType File -Path (Join-Path $app 'WaveGen Studio.exe') | Out-Null
& (Join-Path $app 'Install-Agent-Skill.cmd') -Target Codex -ProfileDirectory $profileRoot
if ($LASTEXITCODE -ne 0) { throw 'Skill installer command failed.' }
if (Test-Path -LiteralPath $claude) { throw 'Single-agent selection installed a second skill.' }
& $installer -Target Both -ProfileDirectory $profileRoot
foreach ($root in @($codex,$claude)) {
    foreach ($name in $files) {
        $source = Join-Path $app "skills/wavegen-studio/$name"
        if ((Get-FileHash -LiteralPath $source).Hash -ne (Get-FileHash -LiteralPath (Join-Path $root $name)).Hash) {
            throw 'Installed skill content differs from the release.'
        }
    }
    if ([IO.File]::ReadAllText((Join-Path $root 'studio-path.txt')) -cne $app) { throw 'Wrong Studio path.' }
}
if (Test-Path -LiteralPath (Join-Path $app 'skills/wavegen-studio/studio-path.txt')) { throw 'Local path leaked to bundled skill.' }
$sourceFile = Join-Path $app 'skills/wavegen-studio/SKILL.md'
Add-Content -LiteralPath $sourceFile -Value 'Version two'
& $installer -Target Claude -ProfileDirectory $profileRoot
if ((Get-FileHash -LiteralPath $sourceFile).Hash -ne (Get-FileHash -LiteralPath (Join-Path $claude 'SKILL.md')).Hash) {
    throw 'A managed refresh did not pick up the new file.'
}
$original = Get-FileHash -LiteralPath (Join-Path $codex 'SKILL.md')
Add-Content -LiteralPath (Join-Path $claude 'SKILL.md') -Value 'Local edits'
$rejected = $false
try { & $installer -Target Both -ProfileDirectory $profileRoot } catch { $rejected = $true }
if (!$rejected -or $original.Hash -ne (Get-FileHash -LiteralPath $original.Path).Hash) {
    throw 'Install over local edits was accepted or partially applied.'
}
$foreign = Join-Path $sandbox 'Other User'
$foreignSkill = Join-Path $foreign '.agents/skills/wavegen-studio'
New-Item -ItemType Directory -Path $foreignSkill -Force | Out-Null
Set-Content -LiteralPath (Join-Path $foreignSkill 'SKILL.md') -Value 'Other skill'
$rejected = $false
try { & $installer -Target Codex -ProfileDirectory $foreign } catch { $rejected = $true }
if (!$rejected -or (Get-Content -LiteralPath (Join-Path $foreignSkill 'SKILL.md')) -cne 'Other skill') {
    throw 'An unrelated skill was modified.'
}
Write-Host 'Passed skill install, refresh, and conflict tests in isolated user profiles.'
