[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$EnginePath,
    [switch]$CheckOnly
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
if ($env:GIT_INDEX_FILE -or $env:GIT_DIR -or $env:GIT_WORK_TREE) {
    throw 'Run this script in a shell without Git index or working tree overrides.'
}
$root = (Get-Item -LiteralPath $EnginePath).FullName
$manifest = Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot 'manifest.json') | ConvertFrom-Json

function Invoke-EngineGit {
    & git -C $root @args
    if ($LASTEXITCODE) { throw "Git failed during $($args[0]). See the Git output above." }
}

function Test-ReverseApply {
    # Windows PowerShell 5.1 treats redirected stderr from an expected mismatch as an error.
    $ErrorActionPreference = 'Continue'
    & git -C $root apply --cached --reverse --whitespace=nowarn @args 2>$null
    return $LASTEXITCODE -eq 0
}

if ((Invoke-EngineGit rev-parse --show-prefix) -or !(Test-Path -LiteralPath (Join-Path $root 'Setup.bat'))) {
    throw 'Specify the root of a cloned Unreal Engine source checkout.'
}
foreach ($state in 'MERGE_HEAD', 'CHERRY_PICK_HEAD', 'REVERT_HEAD', 'rebase-merge', 'rebase-apply', 'sequencer', 'index.lock') {
    $path = Invoke-EngineGit rev-parse --path-format=absolute --git-path $state
    if (Test-Path -LiteralPath $path) { throw "Finish the current Git operation first ($state)." }
}

$seen = @{}
$files = foreach ($patch in $manifest.patches) {
    if ($seen.ContainsKey($patch.id) -or $patch.id -cnotmatch '^[A-Z]+-[0-9]+$' -or
        $patch.file -cne "patches/$($patch.id).patch") {
        throw "Invalid or duplicate manifest entry for $($patch.id)."
    }
    foreach ($required in $patch.dependencies) {
        if (!$seen.ContainsKey($required)) { throw "$($patch.id) needs $required earlier in the manifest." }
    }
    $file = Join-Path $PSScriptRoot $patch.file
    if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $patch.sha256) {
        throw "Checksum mismatch for $($patch.id). Restore the patch package before continuing."
    }
    $seen[$patch.id] = $true
    $file
}
if (!$files) { throw 'Empty patch series.' }

$head = Invoke-EngineGit rev-parse HEAD
$remote = Invoke-EngineGit ls-remote --exit-code $manifest.engineRepository refs/heads/ue6-main
$tip = ($remote -split '\s+')[0]
if ($head -ne $tip) {
    & git -C $root merge-base --is-ancestor $tip $head
    if ($LASTEXITCODE) {
        throw "Cannot confirm this checkout includes Epic ue6-main $tip. Fetch and fast-forward a clean ue6-main or rebase your branch, then retry."
    }
}
Write-Host "Engine HEAD $head includes Epic ue6-main $tip."
$reference = $head -eq $manifest.engineBase
if (!$reference) {
    Write-Host 'Using the current checkout. Review the staged changes and test this revision before building for release.'
}
if (Invoke-EngineGit diff --name-only --) { throw 'Save or commit unstaged changes before installing.' }
$baseTree = Invoke-EngineGit rev-parse 'HEAD^{tree}'
$indexTree = Invoke-EngineGit write-tree
$delta = [IO.Path]::GetTempFileName()
$index = "$delta.index"
try {
    # Replay in a private index. Overlapping patches must be reversed in the opposite order.
    $env:GIT_INDEX_FILE = $index
    $reverse = @($files)
    [array]::Reverse($reverse)
    if (!$reference -or $indexTree -ne $baseTree) {
        Invoke-EngineGit read-tree $indexTree
        if (Test-ReverseApply @reverse) {
            $original = Invoke-EngineGit write-tree
            if ($reference -and ($original -ne $baseTree -or $indexTree -ne $manifest.patchedSourceTree)) {
                throw 'Staged changes differ from the expected reference installation. Review the index.'
            }
            Write-Host "All $($files.Count) patches are already present."
            return
        }
    }
    if ($indexTree -ne $baseTree) { throw 'Save or commit staged changes before installing.' }

    Invoke-EngineGit read-tree $baseTree
    foreach ($file in $files) {
        if (!$reference -and (Test-ReverseApply --check $file)) {
            throw "Already present or upstreamed: $file. Review the partial series."
        }
        & git -C $root apply --cached --whitespace=error-all $file
        if ($LASTEXITCODE) { throw "Review conflicts or upstream replacements for $file. Preflight stopped." }
    }
    $target = Invoke-EngineGit write-tree
    if ($reference -and ($baseTree -ne $manifest.engineBaseTree -or $target -ne $manifest.patchedSourceTree)) {
        throw 'Source trees differ from the recorded reference trees.'
    }
    Invoke-EngineGit apply --cached --reverse --whitespace=nowarn @reverse
    if ((Invoke-EngineGit write-tree) -ne $baseTree) { throw 'Reverse replay did not restore the starting tree.' }

    # Git writes the diff directly to preserve byte order and line endings on Windows PowerShell.
    Invoke-EngineGit diff --binary --full-index --no-renames --no-ext-diff --no-textconv --no-color --src-prefix=a/ --dst-prefix=b/ "--output=$delta" $baseTree $target --
    Remove-Item Env:GIT_INDEX_FILE
    if ((Invoke-EngineGit rev-parse HEAD) -ne $head -or (Invoke-EngineGit write-tree) -ne $baseTree) {
        throw 'HEAD or the index changed during verification. Retry with a clean checkout.'
    }
    Invoke-EngineGit -c core.safecrlf=false apply --index --check --whitespace=nowarn $delta
    Write-Host "Verified $($files.Count) patches. Expected source tree $target."
    if ($CheckOnly) { return }

    Invoke-EngineGit -c core.safecrlf=false apply --index --whitespace=nowarn $delta
    if ((Invoke-EngineGit write-tree) -ne $target -or (Invoke-EngineGit diff --name-only --)) {
        throw 'Review the working tree and index. The installed files differ from preflight.'
    }
    Write-Host "Patches staged. Review with git diff --cached --stat. Follow README.md for Setup.bat and EOS $($manifest.eosSdk)."
}
finally {
    Remove-Item Env:GIT_INDEX_FILE -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $delta, $index, "$index.lock" -Force -ErrorAction SilentlyContinue
}
