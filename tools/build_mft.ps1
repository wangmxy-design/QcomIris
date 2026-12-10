# build_mft.ps1 - build WinQcomIrisMft.dll (ARM64X) + WinQcomIrisMft_x86.dll for
# Xiaomi Pad 7 (uke, SM7675 Iris v3) with llvm-mingw (no WDK required).
#
#   powershell -ExecutionPolicy Bypass -File tools/build_mft.ps1 -LlvmMingwBin C:\llvm-mingw\bin
#
# Output: build/mft/WinQcomIrisMft.dll, build/mft/WinQcomIrisMft_x86.dll
param(
    [string]$LlvmMingwBin = '',
    [string]$OutDir = ''
)
$ErrorActionPreference = 'Continue'
$Repo = Split-Path -Parent $PSScriptRoot
if (-not $OutDir) { $OutDir = Join-Path $Repo 'build\mft' }

$candidates = @()
if ($LlvmMingwBin) { $candidates += $LlvmMingwBin }
if ($env:LLVM_MINGW_BIN) { $candidates += $env:LLVM_MINGW_BIN }
$candidates += @('C:\llvm-mingw\bin', (Join-Path $env:ProgramFiles 'llvm-mingw\bin'), (Join-Path $Repo '..\llvm-mingw\bin'))
$TC = $null
foreach ($c in $candidates) {
    if ($c -and (Test-Path (Join-Path $c 'aarch64-w64-mingw32-clang.exe'))) { $TC = (Resolve-Path $c).Path; break }
}
if (-not $TC) { throw 'llvm-mingw not found. Pass -LlvmMingwBin <path to bin> or set LLVM_MINGW_BIN.' }
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

$arm = Join-Path $TC 'aarch64-w64-mingw32-clang.exe'
$i686 = Join-Path $TC 'i686-w64-mingw32-clang.exe'
$inc = @('-Ikmd','-Imft','-Iinclude')
$common = @('-shared','-O2','-fno-stack-protector','-Wall','-Wextra','-Werror','-static-libgcc','-Wl,--subsystem,windows','-lkernel32','-lmfplat')
$def = 'mft/WinQcomIrisMft.def'
$src = 'mft/WinQcomIrisMft.c'

function RunStep([string[]]$cmd, [string]$name) {
    Write-Host ("== " + $name)
    $out = & $cmd[0] @($cmd[1..($cmd.Length-1)]) 2>&1
    $rc = $LASTEXITCODE
    $out | ForEach-Object { Write-Host ("  " + $_) }
    if ($rc -ne 0) { throw ($name + ' failed rc=' + $rc) }
}

Push-Location $Repo
try {
    RunStep (@($arm,'-marm64x') + $common + $inc + @($src,$def,'-o',(Join-Path $OutDir 'WinQcomIrisMft.dll'))) 'ARM64X MFT'
    RunStep (@($i686) + $common + $inc + @($src,$def,'-Wl,--kill-at','-Wl,--enable-stdcall-fixup','-o',(Join-Path $OutDir 'WinQcomIrisMft_x86.dll'))) 'x86 MFT'
} finally { Pop-Location }

$readobj = Join-Path $TC 'llvm-readobj.exe'
foreach ($f in 'WinQcomIrisMft.dll','WinQcomIrisMft_x86.dll') {
    $p = Join-Path $OutDir $f
    $fi = Get-Item $p
    $fh = & $readobj --file-headers $p 2>&1
    $machine = ($fh | Select-String -Pattern 'Machine: (.*)').Matches.Groups[1].Value.Trim()
    Write-Host ("RESULT {0} size={1} machine={2}" -f $f, $fi.Length, $machine)
}
