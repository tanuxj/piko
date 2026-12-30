param(
    [ValidateSet('Run', 'Doctor', 'Test', 'Build', 'Emulator')]
    [string]$Action = 'Run',
    [string]$Device = ''
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$flutterCommand = Get-Command flutter.bat -ErrorAction SilentlyContinue
$flutterExecutable = if ($flutterCommand) { $flutterCommand.Source } else { 'C:\tools\flutter\bin\flutter.bat' }
if (-not (Test-Path -LiteralPath $flutterExecutable)) {
    throw 'Flutter was not found. Install Flutter and add its bin directory to PATH.'
}
$env:PATH = (Split-Path -Parent $flutterExecutable) + ';' + $env:PATH
$env:DEBUG = ''
if (Test-Path -LiteralPath 'C:\tools\jdk-21.0.13.1+2\bin\java.exe') {
    $env:JAVA_HOME = 'C:\tools\jdk-21.0.13.1+2'
}

Push-Location -LiteralPath $projectRoot
try {
    switch ($Action) {
        'Doctor' { & $flutterExecutable doctor -v }
        'Run' {
            if ($Device) { & $flutterExecutable run -d $Device }
            else { & $flutterExecutable run }
        }
        'Test' {
            & $flutterExecutable analyze
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
            & $flutterExecutable test --concurrency 1
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
            Push-Location -LiteralPath (Join-Path $projectRoot 'android')
            try {
                & .\gradlew.bat '-Ptarget-platform=android-x64' ':app:testDebugUnitTest'
            } finally {
                Pop-Location
            }
        }
        'Build' { & $flutterExecutable build apk --debug }
        'Emulator' {
            & $flutterExecutable emulators --launch piko_api35
        }
    }
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
} finally {
    Pop-Location
}
