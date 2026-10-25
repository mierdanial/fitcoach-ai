# Connect an Android emulator or USB phone to the local FastAPI server.
# Run from PowerShell: .\run_android.ps1
[CmdletBinding()]
param(
    [string]$DeviceId,
    [ValidateRange(1024, 65535)][int]$Port = 8000,
    [ValidateRange(10, 1800)][int]$StartupTimeoutSeconds = 600
)

$ErrorActionPreference = 'Stop'

function Find-FitCoachAdb {
    param([string]$ProjectDirectory)

    $command = Get-Command adb -ErrorAction SilentlyContinue
    if ($command) { return $command.Source }

    $sdkRoots = @($env:ANDROID_HOME, $env:ANDROID_SDK_ROOT)
    if ($env:LOCALAPPDATA) {
        $sdkRoots += Join-Path $env:LOCALAPPDATA 'Android\Sdk'
    }
    $properties = Join-Path $ProjectDirectory 'mobile/android/local.properties'
    if (Test-Path $properties) {
        foreach ($line in Get-Content $properties) {
            if ($line -match '^sdk\.dir=(.+)$') {
                $sdkRoots += $Matches[1].Replace('\:', ':').Replace('\\', '\')
            }
        }
    }
    foreach ($sdkRoot in $sdkRoots) {
        if ($sdkRoot) {
            $candidate = Join-Path $sdkRoot 'platform-tools/adb.exe'
            if (Test-Path $candidate) { return $candidate }
        }
    }
    throw 'Android Platform-Tools were not found. Install them in Android Studio and set ANDROID_HOME to the SDK directory, then rerun this script.'
}

function Select-FitCoachDevice {
    param([string[]]$DeviceLines, [string]$RequestedId)

    $connected = @()
    $unavailable = @()
    foreach ($line in $DeviceLines) {
        if ($line -match '^([^\s]+)\s+(device|unauthorized|offline)(?:\s|$)') {
            if ($Matches[2] -eq 'device') {
                $connected += $Matches[1]
            } else {
                $unavailable += "$($Matches[1]) ($($Matches[2]))"
            }
        }
    }
    if ($RequestedId) {
        if ($connected -contains $RequestedId) { return $RequestedId }
        throw "Android device '$RequestedId' is not ready. Unlock the phone, accept USB debugging, or start the emulator. Unavailable: $($unavailable -join ', ')"
    }
    if ($connected.Count -eq 1) { return $connected[0] }
    if ($connected.Count -gt 1) {
        throw "More than one Android device is connected. Rerun with -DeviceId ID. Available IDs: $($connected -join ', ')"
    }
    throw "No Android device is ready. Start an emulator, or connect and unlock a USB phone and accept USB debugging. Unavailable: $($unavailable -join ', ')"
}

function Get-FitCoachHealth {
    param([string]$BaseUrl)
    try {
        return Invoke-RestMethod -Uri "$BaseUrl/api/v1/health" -TimeoutSec 3
    } catch {
        return $null
    }
}

function Assert-FitCoachHealth {
    param($Health, [string]$BaseUrl)
    if ($null -eq $Health -or $Health.status -ne 'ok' -or $Health.firebase_auth -ne $true) {
        throw "The service at $BaseUrl is not a ready FitCoach backend. Check its terminal for startup errors."
    }
    if ($Health.openrouter_configured -ne $true) {
        throw 'The backend is reachable, but OPENROUTER_API_KEY is missing. Set it in backend/.env, stop the backend with Ctrl+C, then rerun this script.'
    }
}

function Start-FitCoachAndroid {
    param(
        [string]$ProjectDirectory,
        [string]$RequestedDeviceId,
        [int]$BackendPort,
        [int]$TimeoutSeconds
    )

    $flutter = Get-Command flutter -ErrorAction SilentlyContinue
    if (!$flutter) { throw 'Flutter was not found. Add the Flutter SDK bin directory to PATH, then reopen PowerShell.' }
    $adb = Find-FitCoachAdb -ProjectDirectory $ProjectDirectory
    $deviceLines = @(& $adb devices)
    if ($LASTEXITCODE -ne 0) { throw 'ADB could not list devices. Check Android Studio Platform-Tools.' }
    $selectedDevice = Select-FitCoachDevice -DeviceLines $deviceLines -RequestedId $RequestedDeviceId

    $baseUrl = "http://127.0.0.1:$BackendPort"
    $health = Get-FitCoachHealth -BaseUrl $baseUrl
    if ($null -eq $health) {
        $backendDirectory = Join-Path $ProjectDirectory 'backend'
        $python = Join-Path $backendDirectory '.venv/Scripts/python.exe'
        if (!(Test-Path $python)) {
            throw 'Backend Python environment is missing. Follow section 3 of RUN_WINDOWS.md to create backend/.venv and install requirements, then rerun this script.'
        }
        $stdoutLog = Join-Path $backendDirectory 'startup.stdout.log'
        $stderrLog = Join-Path $backendDirectory 'startup.stderr.log'
        Write-Host 'Starting the backend. Startup output is saved in backend/startup.stdout.log and backend/startup.stderr.log.'
        $backendProcess = Start-Process -FilePath $python -WorkingDirectory $backendDirectory -ArgumentList @(
            '-m', 'uvicorn', 'app.main:app', '--host', '127.0.0.1', '--port', "$BackendPort"
        ) -RedirectStandardOutput $stdoutLog -RedirectStandardError $stderrLog -PassThru
        $timer = [System.Diagnostics.Stopwatch]::StartNew()
        while ($null -eq $health -and $timer.Elapsed.TotalSeconds -lt $TimeoutSeconds) {
            if ($backendProcess.HasExited) {
                if (Test-Path $stderrLog) { Get-Content $stderrLog -Tail 20 | Write-Host }
                throw "Backend startup failed (exit $($backendProcess.ExitCode)). See backend/startup.stderr.log, or run .\.venv\Scripts\python.exe -m uvicorn app.main:app --host 127.0.0.1 --port $BackendPort from the backend folder. Check RUN_WINDOWS.md for credentials and dependencies."
            }
            Write-Progress -Activity 'Starting FitCoach backend' -Status 'Waiting for Firebase and the RAG model to load...'
            Start-Sleep -Seconds 2
            $health = Get-FitCoachHealth -BaseUrl $baseUrl
        }
        Write-Progress -Activity 'Starting FitCoach backend' -Completed
        if ($null -eq $health) {
            throw "The backend is still not ready after $TimeoutSeconds seconds. Inspect backend/startup.stderr.log and backend/startup.stdout.log for a model download or startup error. Leave it running if it is downloading, then rerun this script when startup completes."
        }
    }
    Assert-FitCoachHealth -Health $health -BaseUrl $baseUrl
    Write-Host "Backend ready: $baseUrl ($($health.knowledge_chunks) knowledge chunks)."

    # The same loopback URL now works on either an emulator or a USB phone.
    # No LAN address, emulator-specific alias or Windows firewall change needed.
    & $adb -s $selectedDevice reverse "tcp:$BackendPort" "tcp:$BackendPort"
    if ($LASTEXITCODE -ne 0) {
        throw 'Could not connect the Android device to the backend. Reconnect USB debugging or restart the emulator and rerun this script.'
    }
    Write-Host "Launching FitCoach on $selectedDevice. Keep the USB connection and backend window open."
    Push-Location (Join-Path $ProjectDirectory 'mobile')
    try {
        & $flutter.Source run -d $selectedDevice "--dart-define=API_BASE_URL=$baseUrl"
        if ($LASTEXITCODE -ne 0) { throw 'Flutter could not launch the app. Review the Flutter output above.' }
    } finally {
        Pop-Location
    }
}

# Dot-sourcing only defines functions, which also allows isolated launcher tests.
if ($MyInvocation.InvocationName -ne '.') {
    try {
        Start-FitCoachAndroid -ProjectDirectory $PSScriptRoot -RequestedDeviceId $DeviceId -BackendPort $Port -TimeoutSeconds $StartupTimeoutSeconds
    } catch {
        Write-Error $_ -ErrorAction Continue
        exit 1
    }
}
