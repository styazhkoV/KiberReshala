# workers\llama\run-llama.ps1
param(
  [string]$ModelPath = "C:\Models\qwen3.5-4b.gguf",
  [string]$HostAddr  = "127.0.0.1",
  [int]$Port         = 18080,
  [int]$Ctx          = 4096,
  [string]$LogPath   = "C:\src\projects\KiberReshala\workers\llama\run-llama.log"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RootDir   = "C:\src\projects\KiberReshala\workers\llama"
$CudaExe   = Join-Path $RootDir "cuda\llama-server.exe"
$VulkanExe = Join-Path $RootDir "vulkan\llama-server.exe"
$CpuExe    = Join-Path $RootDir "cpu\llama-server.exe"

$logDir = Split-Path -Parent $LogPath
if ($logDir -and -not (Test-Path -LiteralPath $logDir)) {
  New-Item -ItemType Directory -Path $logDir -Force | Out-Null
}

function Write-Log {
  param(
    [ValidateSet("INFO", "WARN", "ERROR")]
    [string]$Level,
    [string]$Message
  )
  $ts   = Get-Date -Format "yyyy-MM-dd HH:mm:ss.fff"
  $line = "[$ts] [$Level] $Message"
  Add-Content -LiteralPath $LogPath -Value $line -Encoding UTF8
  switch ($Level) {
    "ERROR" { Write-Host $line -ForegroundColor Red }
    "WARN"  { Write-Host $line -ForegroundColor Yellow }
    default { Write-Host $line }
  }
}

function Format-ExitCode([int]$Code) {
  $hex = "0x{0:X8}" -f ([uint32]$Code)
  if ($Code -eq [int]0xC0000409) {
    return "$Code ($hex, STATUS_STACK_BUFFER_OVERRUN)"
  }
  return "$Code ($hex)"
}

function Invoke-LlamaCandidate {
  param(
    [string]$Backend,
    [string]$ExePath,
    [int]$Ngl
  )

  if (-not (Test-Path -LiteralPath $ExePath)) {
    Write-Log "WARN" "[$Backend] Бинарник не найден: $ExePath"
    return $false
  }

  $argsList = @(
    "-m", $ModelPath,
    "--host", $HostAddr,
    "--port", "$Port",
    "-c", "$Ctx",
    "-ngl", "$Ngl"
  )

  Write-Log "INFO" "[$Backend] Запуск: `"$ExePath`" $($argsList -join ' ')"

  try {
    $proc = Start-Process -FilePath $ExePath -ArgumentList $argsList -NoNewWindow -PassThru -Wait
    $exitCode = $proc.ExitCode
  }
  catch {
    Write-Log "ERROR" "[$Backend] Не удалось запустить процесс: $($_.Exception.Message)"
    return $false
  }

  if ($exitCode -eq 0) {
    Write-Log "INFO" "[$Backend] Процесс завершился штатно (exit code 0)."
    return $true
  }

  Write-Log "ERROR" "[$Backend] Процесс упал с кодом $(Format-ExitCode $exitCode)."
  return $false
}

Write-Log "INFO" "Старт оркестратора llama-server (host=$HostAddr, port=$Port, ctx=$Ctx, log=$LogPath)."

if (-not (Test-Path -LiteralPath $ModelPath)) {
  Write-Log "ERROR" "Файл модели не найден: $ModelPath"
  exit 2
}

$candidates = @(
  @{ Backend = "CUDA";   Exe = $CudaExe;   Ngl = 20 },
  @{ Backend = "Vulkan"; Exe = $VulkanExe; Ngl = 16 },
  @{ Backend = "CPU";    Exe = $CpuExe;    Ngl = 0  }
)

foreach ($c in $candidates) {
  if (Invoke-LlamaCandidate -Backend $c.Backend -ExePath $c.Exe -Ngl $c.Ngl) {
    exit 0
  }
}

Write-Log "ERROR" "Все бэкенды (CUDA -> Vulkan -> CPU) завершились с ошибкой."
exit 1