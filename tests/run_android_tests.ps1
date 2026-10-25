# Dependency-free launcher checks; no real device, Flutter or backend is started.
# Run: powershell -NoProfile -File tests/run_android_tests.ps1
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
. (Join-Path $PSScriptRoot '../run_android.ps1')

$script:passed = 0
function Assert-Equal($Actual, $Expected) {
    if (($Actual | ConvertTo-Json -Compress) -ne ($Expected | ConvertTo-Json -Compress)) {
        throw "Expected '$Expected', received '$Actual'"
    }
}
function Assert-Fails([scriptblock]$Action, [string]$Message) {
    try { & $Action } catch {
        if ($_.Exception.Message -notlike "*$Message*") { throw }
        return
    }
    throw "Expected a failure containing '$Message'"
}
function Test-Case([string]$Name, [scriptblock]$Action) {
    & $Action
    $script:passed++
    Write-Host "PASS: $Name"
}

Test-Case 'selects the single ready emulator' {
    Assert-Equal (Select-FitCoachDevice @('List of devices attached', 'emulator-5554 device')) 'emulator-5554'
}
Test-Case 'selects the single ready USB phone' {
    Assert-Equal (Select-FitCoachDevice @('R58M123 device', 'emulator-5554 offline')) 'R58M123'
}
Test-Case 'requires an explicit choice for multiple devices' {
    Assert-Fails { Select-FitCoachDevice @('R58M123 device', 'emulator-5554 device') } 'More than one'
}
Test-Case 'honours the exact requested device' {
    Assert-Equal (Select-FitCoachDevice @('R58M123 device', 'emulator-5554 device') 'R58M123') 'R58M123'
}
Test-Case 'does not use an unauthorized or offline device' {
    Assert-Fails { Select-FitCoachDevice @('R58M123 unauthorized', 'emulator-5554 offline') } 'No Android device is ready'
    Assert-Fails { Select-FitCoachDevice @('R58M123 unauthorized') 'R58M123' } 'not ready'
}
Test-Case 'does not mistake an unrelated HTTP service for FitCoach' {
    Assert-Fails { Assert-FitCoachHealth @{ status = 'ok' } 'http://127.0.0.1:8000' } 'not a ready FitCoach'
}
Test-Case 'identifies a reachable server with a missing key' {
    Assert-Fails { Assert-FitCoachHealth @{ status = 'ok'; firebase_auth = $true; openrouter_configured = $false } 'http://127.0.0.1:8000' } 'OPENROUTER_API_KEY is missing'
}

# Mock process and network boundaries for orchestration checks.
function Get-Command {
    [CmdletBinding()]
    param([string]$Name)
    if ($Name -eq 'flutter') { return [pscustomobject]@{ Source = 'Invoke-TestFlutter' } }
    Microsoft.PowerShell.Core\Get-Command -Name $Name
}
function Find-FitCoachAdb { param($ProjectDirectory) return 'Invoke-TestAdb' }
function Invoke-TestAdb {
    $global:LASTEXITCODE = 0
    if ($args[0] -eq 'devices') { return 'test-phone device' }
    $script:calls.Add("adb $($args -join ' ')")
    $global:LASTEXITCODE = $script:reverseExit
}
function Invoke-TestFlutter {
    $script:calls.Add("flutter $($args -join ' ')")
    $global:LASTEXITCODE = 0
}
function Get-FitCoachHealth { param($BaseUrl) return $script:health }
function Start-Process {
    param($FilePath, $WorkingDirectory, $ArgumentList, $RedirectStandardOutput, $RedirectStandardError, [switch]$PassThru)
    $script:calls.Add("backend $($ArgumentList -join ' ')")
    if (!$script:startupFailure) { $script:health = $script:readyHealth }
    return [pscustomobject]@{ HasExited = $script:startupFailure; ExitCode = 1 }
}
function Start-Sleep { param($Seconds) }

$script:readyHealth = @{ status = 'ok'; firebase_auth = $true; openrouter_configured = $true; knowledge_chunks = 100 }
$testProject = Join-Path ([System.IO.Path]::GetTempPath()) "fitcoach-launcher-test-$([guid]::NewGuid())"
New-Item -ItemType Directory -Path (Join-Path $testProject 'mobile') -Force > $null
New-Item -ItemType Directory -Path (Join-Path $testProject 'backend/.venv/Scripts') -Force > $null
New-Item -ItemType File -Path (Join-Path $testProject 'backend/.venv/Scripts/python.exe') > $null
try {
    Test-Case 'reuses a healthy backend, reverses the port, then runs the exact device' {
        $script:calls = [System.Collections.Generic.List[string]]::new()
        $script:health = $script:readyHealth
        $script:reverseExit = 0
        Start-FitCoachAndroid $testProject '' 8123 10
        Assert-Equal $script:calls.ToArray() @(
            'adb -s test-phone reverse tcp:8123 tcp:8123',
            'flutter run -d test-phone --dart-define=API_BASE_URL=http://127.0.0.1:8123'
        )
    }
    Test-Case 'starts an absent backend before launching the app' {
        $script:calls.Clear()
        $script:health = $null
        $script:startupFailure = $false
        Start-FitCoachAndroid $testProject '' 8000 10
        Assert-Equal $script:calls.Count 3
        Assert-Equal $script:calls[0] 'backend -m uvicorn app.main:app --host 127.0.0.1 --port 8000'
        Assert-Equal $script:calls[2] 'flutter run -d test-phone --dart-define=API_BASE_URL=http://127.0.0.1:8000'
    }
    Test-Case 'does not launch the app when backend startup fails' {
        $script:calls.Clear()
        $script:health = $null
        $script:startupFailure = $true
        Assert-Fails { Start-FitCoachAndroid $testProject '' 8000 10 } 'Backend startup failed'
        Assert-Equal $script:calls.Count 1
    }
    Test-Case 'does not launch the app if ADB port mapping fails' {
        $script:calls.Clear()
        $script:health = $script:readyHealth
        $script:reverseExit = 1
        Assert-Fails { Start-FitCoachAndroid $testProject '' 8000 10 } 'Could not connect'
        Assert-Equal $script:calls.Count 1
    }
} finally {
    Remove-Item $testProject -Recurse -Force
}
Write-Host "$script:passed launcher checks passed."
