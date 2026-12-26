param([string]$Exe)
$ErrorActionPreference = 'Stop'

# Works from either the extracted zip or the source tree.
if (!$Exe) {
    $Exe = Join-Path $PSScriptRoot 'CatCursor.exe'
    if (!(Test-Path -LiteralPath $Exe)) {
        $Exe = Join-Path $PSScriptRoot '../../dist/native/CatCursor.exe'
    }
}
$Exe = (Resolve-Path -LiteralPath $Exe).Path

function Measure-CatCursor {
    param([string]$Mode, [double]$From, [double]$Until)
    $dir = Join-Path ([IO.Path]::GetTempPath()) ("CatCursor-" + [guid]::NewGuid())
    $file = Join-Path $dir 'benchmark.txt'
    [void][IO.Directory]::CreateDirectory($dir)
    $main = $guard = $null
    try {
        $main = Start-Process -FilePath $Exe -ArgumentList $Mode -WorkingDirectory $dir -WindowStyle Hidden -PassThru
        $clock = [Diagnostics.Stopwatch]::StartNew()
        Start-Sleep -Milliseconds 1000
        if ($main.HasExited) { throw "Benchmark exited early ($($main.ExitCode)). Quit any running CatCursor first." }
        $child = Get-CimInstance Win32_Process -Filter "ParentProcessId=$($main.Id)" |
            Where-Object { $_.ExecutablePath -eq $Exe -and $_.CommandLine -match ' --guard ' }
        if (!$child) { throw 'Could not find the pointer recovery process.' }
        $guard = Get-Process -Id $child.ProcessId
        $samples = while ($clock.Elapsed.TotalSeconds -lt $Until) {
            if ($clock.Elapsed.TotalSeconds -ge $From) {
                $main.Refresh()
                $guard.Refresh()
                if ($main.HasExited -or $guard.HasExited) { throw 'A process exited during sampling.' }
                [pscustomobject]@{
                    Seconds = $clock.Elapsed.TotalSeconds
                    CPU = $main.TotalProcessorTime.TotalSeconds + $guard.TotalProcessorTime.TotalSeconds
                    Private = ($main.PrivateMemorySize64 + $guard.PrivateMemorySize64) / 1MB
                    WorkingSet = ($main.WorkingSet64 + $guard.WorkingSet64) / 1MB
                }
            }
            Start-Sleep -Milliseconds 200
        }
        if (!$main.WaitForExit(15000) -or $main.ExitCode -ne 0 -or !$guard.WaitForExit(3000)) {
            throw "Benchmark failed or timed out ($Mode)."
        }
        if ($samples.Count -lt 2) { throw 'Too few samples.' }
        $cpu = 100 * ($samples[-1].CPU - $samples[0].CPU) / ($samples[-1].Seconds - $samples[0].Seconds)
        [pscustomobject]@{
            Mode = $Mode
            Samples = $samples.Count
            OneCorePercent = [Math]::Round($cpu, 3)
            SystemPercent = [Math]::Round($cpu / [Environment]::ProcessorCount, 3)
            PrivateMiB = [Math]::Round(($samples | Measure-Object Private -Average).Average, 2)
            WorkingSetMiB = [Math]::Round(($samples | Measure-Object WorkingSet -Average).Average, 2)
            Result = (Get-Content -LiteralPath $file) -join ' '
        }
    } finally {
        if ($main) { $main.Dispose() }
        if ($guard) { $guard.Dispose() }
        if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file }
        [IO.Directory]::Delete($dir)
    }
}

Measure-CatCursor '--benchmark'      2   9.5
Measure-CatCursor '--benchmark-30'   2   9.5
Measure-CatCursor '--benchmark-idle' 9.5 17.5
