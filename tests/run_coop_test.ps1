param(
    [ValidateRange(1024, 65535)][int]$Port = 17779,
    [string]$Godot = 'Godot_v4.8-stable_win64_console.exe'
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$exe = (Get-Command $Godot -CommandType Application).Source
$actors = @()
$failed = $false

function Start-CoopPeer([string]$Role) {
    $log = Join-Path $PSScriptRoot ".qa-$PID-$Role.log"
    $start = [System.Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $exe
    $start.Arguments = "--headless --max-fps 120 --path `"$root`" --log-file `"$log`" --script res://tests/test_coop_two_process.gd -- --role $Role --port $Port"
    $start.WorkingDirectory = $root
    $start.CreateNoWindow = $true
    $start.UseShellExecute = $false
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.StandardOutputEncoding = [Text.Encoding]::UTF8
    $start.StandardErrorEncoding = [Text.Encoding]::UTF8
    $process = [System.Diagnostics.Process]::Start($start)
    return [PSCustomObject]@{
        Process = $process
        Role = $Role
        Log = $log
        Output = $process.StandardOutput.ReadToEndAsync()
        Errors = $process.StandardError.ReadToEndAsync()
    }
}

try {
    $server = Start-CoopPeer 'host'
    $actors += $server
    $timer = [Diagnostics.Stopwatch]::StartNew()
    while (-not $server.Process.HasExited -and $timer.Elapsed.TotalSeconds -lt 12) {
        if ((Test-Path -LiteralPath $server.Log) -and (Select-String -LiteralPath $server.Log -Pattern 'HOST_READY' -Quiet)) {
            $actors += Start-CoopPeer 'client'
            break
        }
        Start-Sleep -Milliseconds 75
    }
    if ($actors.Count -ne 2) {
        Write-Output 'FAIL host did not report readiness'
        $failed = $true
    }
    foreach ($actor in $actors) {
        if (-not $actor.Process.WaitForExit(35000)) {
            Write-Output "FAIL $($actor.Role) process timeout"
            $failed = $true
            continue
        }
        $stdout = $actor.Output.Result
        $stderr = $actor.Errors.Result
        Write-Output $stdout.TrimEnd()
        if ($stderr) { Write-Output $stderr.TrimEnd() }
        $code = $actor.Process.ExitCode
        Write-Output "$($actor.Role) exit=$code"
        if ($code -ne 0 -or $stderr -match '(ERROR|WARNING):' -or
                $stdout -notmatch "SUMMARY $($actor.Role) PASS=\d+ FAIL=0") {
            $failed = $true
        }
    }
} finally {
    foreach ($actor in $actors) {
        if (-not $actor.Process.HasExited) { $actor.Process.Kill() }
        $actor.Process.Dispose()
        if (Test-Path -LiteralPath $actor.Log) { Remove-Item -LiteralPath $actor.Log }
    }
}
if ($failed) { exit 1 }
exit 0
