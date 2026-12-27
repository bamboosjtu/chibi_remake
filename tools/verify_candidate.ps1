param([Parameter(Mandatory=$true)][string]$Executable,[string]$StageDirectory)
# Required build gate: execute the release binary on all maps, then debug-check
# the same PCK with assertions and deterministic baselines.
$ErrorActionPreference='Stop'
$projectRoot=Split-Path $PSScriptRoot -Parent
$Executable=[IO.Path]::GetFullPath($Executable)
$candidate=Split-Path $Executable -Parent
$pack=[IO.Path]::ChangeExtension($Executable,'.pck')
if (!(Test-Path -LiteralPath $Executable) -or !(Test-Path -LiteralPath $pack)) { throw 'Invalid candidate EXE/PCK' }
if (Test-Path -LiteralPath (Join-Path $candidate 'release-info.json')) { throw 'Reverify the build candidate, not an installed version' }
if (!$StageDirectory) {
    $leaf=Split-Path $candidate -Leaf
    if ($leaf -match '^candidate-(.+)$') {
        $inferred=Join-Path $projectRoot ('_work/build/stage-'+$Matches[1])
        if (Test-Path -LiteralPath (Join-Path $inferred 'release_inputs.json')) { $StageDirectory=$inferred }
    }
}
if ($StageDirectory -and !(Test-Path -LiteralPath (Join-Path $StageDirectory 'release_inputs.json'))) { throw 'Explicit stage has no release input manifest' }
$acceptancePack=Join-Path $candidate 'ChibiAcceptance.testpack'
if (!(Test-Path -LiteralPath $acceptancePack) -and !$StageDirectory) { throw 'Candidate has no acceptance companion and no build stage; pass -StageDirectory' }
$engine=Join-Path $candidate ('_validation-engine-'+[Guid]::NewGuid().ToString('N')+'.exe')
$output=Join-Path $projectRoot ('_work/candidate-smoke/'+[Guid]::NewGuid().ToString('N'))
. (Join-Path $PSScriptRoot 'workspace_lock.ps1')
$workspaceLock=Enter-WorkspaceLock $projectRoot 'candidate verification'
try {
. (Join-Path $PSScriptRoot 'candidate_lock.ps1')
$validationLock=Enter-CandidateValidationLock $candidate
$priorAcceptance = $env:CHIBI_ACCEPTANCE
try {
$env:CHIBI_ACCEPTANCE = '1'
$sourceEngine=$null
if (!(Test-Path -LiteralPath $acceptancePack)) {
    $acceptanceStage=$StageDirectory+'-acceptance'
    if (!(Test-Path -LiteralPath $acceptanceStage -PathType Container)) { throw 'Build stage has no acceptance scripts directory' }
    . (Join-Path $PSScriptRoot 'engine_environment.ps1')
    $sourceEngine=Resolve-ChibiEngine $projectRoot
    & node (Join-Path $PSScriptRoot 'godot_cli.mjs') --timeout 180 --log (Join-Path $candidate 'acceptance-pack.log') $sourceEngine --headless --path $StageDirectory --script (Join-Path $PSScriptRoot 'gd/pack_acceptance.gd') -- $acceptanceStage $acceptancePack
    if ($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $acceptancePack)) { throw 'Acceptance companion packaging failed' }
}
$artifacts=@(Get-ChildItem -LiteralPath $candidate -File -Recurse | Where-Object { ($_.Extension -in @('.exe','.pck','.dll') -or $_.Name -eq 'portable.txt') -and $_.Name -notlike '_validation-engine*.exe' } | ForEach-Object {
    @{path=$_.FullName.Substring($candidate.Length+1).Replace('\','/');sha256=(Get-FileHash -LiteralPath $_.FullName).Hash}
})
try {
    & node (Join-Path $PSScriptRoot 'run_regressions.mjs') --engine $Executable --native --maps --output (Join-Path $output 'maps')
    if ($LASTEXITCODE -ne 0) { throw "Candidate map loading failed: $output" }
    . (Join-Path $PSScriptRoot 'engine_environment.ps1')
    if (!$sourceEngine) { $sourceEngine=Resolve-ChibiEngine $projectRoot }
    Copy-Item -LiteralPath $sourceEngine -Destination $engine
    # Assertions enabled; native DLLs resolve beside this owned temporary engine.
    $nativeWorldArgs=@()
    if (Get-ChildItem -LiteralPath $candidate -Recurse -File -Filter 'ChibiSimulationMath.dll') { $nativeWorldArgs+= '--require-native-world' }
    & node (Join-Path $PSScriptRoot 'run_regressions.mjs') --engine $engine --pack $pack --suite (Join-Path $PSScriptRoot 'inputs/release_tests.json') --baselines --output (Join-Path $output 'regressions') @nativeWorldArgs
    if ($LASTEXITCODE -ne 0) { throw "Candidate smoke failed: $output" }
    & node (Join-Path $PSScriptRoot 'verify_native_save.mjs') --exe $Executable --output (Join-Path $output 'native')
    if ($LASTEXITCODE -ne 0) { throw "Native EXE save/restart acceptance failed: $output" }
    & node (Join-Path $PSScriptRoot 'test_native_isolation.mjs') --exe $Executable --output (Join-Path $output 'native/isolation')
    if ($LASTEXITCODE -ne 0) { throw "Exported test-entry isolation failed: $output" }
    $standardPerformance=@()
    $hostShell=(Get-Process -Id $PID).Path
    foreach ($round in 1..3) {
        $performancePath=Join-Path $output ('performance/standard-'+$round+'.json')
        & $hostShell -NoProfile -File (Join-Path $PSScriptRoot 'bench_full_battle.ps1') -ReleasePack $pack -ReleaseExecutable $Executable -RunnerDirectory (Join-Path $output 'performance/runner') -Output $performancePath
        if ($LASTEXITCODE -ne 0) { throw ('Candidate release performance failed in round '+$round+': '+$performancePath) }
        $standardPerformance+=Get-Content -Raw -LiteralPath $performancePath | ConvertFrom-Json
    }
    . (Join-Path $PSScriptRoot 'candidate_verification.ps1')
    $results=@(Read-CandidateResults $output)
    $evidence=[ordered]@{
        schemaVersion=1; verifiedAt=(Get-Date).ToUniversalTime().ToString('o')
        suiteSha256=(Get-FileHash -LiteralPath (Join-Path $PSScriptRoot 'inputs/release_tests.json')).Hash
        baselineSha256=(Get-FileHash -LiteralPath (Join-Path $PSScriptRoot 'inputs/baselines.json')).Hash
        performanceContract="release-standard-3-runs-v2"; standardPerformance=@($standardPerformance)
        stressRealtime="not-certified-by-standard-gate"
        artifacts=$artifacts
        results=@($results | Select-Object name,ok,code,timedOut,missing)
    }
    Assert-StandardPerformanceEvidence $evidence (Get-FileHash -LiteralPath $pack).Hash (Get-FileHash -LiteralPath $Executable).Hash
    Save-CandidateVerification $candidate $evidence
    Write-Output "CANDIDATE SMOKE PASS maps / release suite / baselines: $output"
} finally {
    if (Test-Path -LiteralPath $engine) { Remove-Item -LiteralPath $engine -Force }
}
} finally {
    $env:CHIBI_ACCEPTANCE = $priorAcceptance
    $validationLock.Dispose()
}
} finally { Exit-WorkspaceLock $workspaceLock }
