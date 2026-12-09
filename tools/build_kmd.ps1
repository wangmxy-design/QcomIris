# build_kmd.ps1 - build QcomIris.sys (ARM64 WDM driver) for Xiaomi Pad 7 (uke, SM7675 Iris v3)
# with llvm-mingw clang + lld-link, without a local WDK installation.
#
# The freestanding NT kernel shims come from thirdparty/win_nt_kit (vendored from
# https://github.com/SharkyWoA/SM8550Kit, AGPL-3.0-or-later, see NOTICE.md there).
#
# Usage:
#   powershell -ExecutionPolicy Bypass -File tools/build_kmd.ps1 -LlvmMingwBin C:\llvm-mingw\bin
#   powershell -ExecutionPolicy Bypass -File tools/build_kmd.ps1 -Sign -CertThumbprint <SHA1>
#
# Output: build/out/QcomIris.sys (+ build/build_kmd.log)
param(
    [switch]$Sign,
    [switch]$KeepObjs,
    [string]$LlvmMingwBin = '',
    [string]$CertThumbprint = '',
    [string]$Signtool = '',
    [string]$BuildDir = ''
)
# Native tools (clang/lld-link/dlltool/signtool) write diagnostics to stderr; with
# $ErrorActionPreference='Stop' PowerShell 5.1 turns redirected native stderr into terminating
# errors, so keep 'Continue' and gate every step on $LASTEXITCODE instead.
$ErrorActionPreference = 'Continue'

$Repo = Split-Path -Parent $PSScriptRoot
if (-not $BuildDir) { $BuildDir = Join-Path $Repo 'build' }

# --- toolchain discovery -----------------------------------------------------
$candidates = @()
if ($LlvmMingwBin) { $candidates += $LlvmMingwBin }
if ($env:LLVM_MINGW_BIN) { $candidates += $env:LLVM_MINGW_BIN }
$candidates += @(
    'C:\llvm-mingw\bin',
    (Join-Path $env:ProgramFiles 'llvm-mingw\bin'),
    (Join-Path $Repo '..\llvm-mingw\bin')
)
$TC = $null
foreach ($c in $candidates) {
    if ($c -and (Test-Path (Join-Path $c 'clang.exe')) -and (Test-Path (Join-Path $c 'llvm-dlltool.exe'))) { $TC = (Resolve-Path $c).Path; break }
}
if (-not $TC) {
    throw 'llvm-mingw not found. Pass -LlvmMingwBin <path to bin> or set LLVM_MINGW_BIN. Download: https://github.com/mstorsjo/llvm-mingw/releases (20261117 or newer, x86_64 host, UCRT).'
}

if ($Sign -and -not $Signtool) {
    $sigCandidates = @()
    $kits = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin'
    if (Test-Path $kits) {
        $sigCandidates += Get-ChildItem $kits -Directory | Sort-Object Name -Descending | ForEach-Object { Join-Path $_.FullName 'x64\signtool.exe' }
    }
    $sigCandidates += (Join-Path $env:ProgramFiles 'Windows Kits\10\bin\10.0.26100.0\x64\signtool.exe')
    foreach ($c in $sigCandidates) { if ($c -and (Test-Path $c)) { $Signtool = $c; break } }
    if (-not $Signtool) { throw 'signtool.exe not found; pass -Signtool <path>' }
}
if ($Sign -and -not $CertThumbprint) { throw '-Sign requires -CertThumbprint <SHA1>' }

$Qcom     = $Repo
$KitInc   = Join-Path $Repo 'thirdparty\win_nt_kit'
$Build    = $BuildDir
$ObjDir   = Join-Path $Build 'obj'
$OutDir   = Join-Path $Build 'out'
$DefDir   = Join-Path $Build 'def'
$WdDir    = Join-Path $Build 'wd'
$ShimDir  = Join-Path $Build 'shim'
$LogFile  = Join-Path $Build 'build_kmd.log'
New-Item -ItemType Directory -Force -Path $ObjDir,$OutDir,$DefDir,$WdDir,"$ShimDir\sys" | Out-Null
Remove-Item $LogFile -ErrorAction SilentlyContinue
function Log([string]$msg) {
    $line = "[{0}] {1}" -f (Get-Date -Format 'HH:mm:ss'), $msg
    Write-Host $line
    Add-Content -Path $LogFile -Value $line -Encoding utf8
}

# lld-link is shipped as swappable-flavour ld.lld.exe: copy it under the lld-link name and make
# sure the toolchain bin dir is on PATH so libLLVM-23.dll / libc++.dll resolve.
$lldLink = Join-Path $WdDir 'lld-link.exe'
Copy-Item (Join-Path $TC 'ld.lld.exe') $lldLink -Force
$env:PATH = "$TC;$env:PATH"
$clang = Join-Path $TC 'clang.exe'
$dlltool = Join-Path $TC 'llvm-dlltool.exe'
$readobj = Join-Path $TC 'llvm-readobj.exe'

# sys/errno.h freestanding shim (src/IrisCore.c & src/IrisMmu.c include <sys/errno.h>; the kmd_inc
# directory only provides errno.h). Lives in the build tree, the QcomIris checkout is untouched.
Set-Content -Path (Join-Path $ShimDir 'sys\errno.h') -Encoding ascii -Value @'
#pragma once
#include <errno.h>
'@

if (-not $KeepObjs) { Remove-Item "$ObjDir\*.obj" -ErrorAction SilentlyContinue }

$inc = @(
    "-I$KitInc",
    "-I$Qcom\include",
    "-I$Qcom\kmd",
    "-I$Qcom\kmd\kmd_inc",
    "-I$Qcom\kits\ArmSmmu4K",
    "-I$Qcom\kits\sm7675",
    "-I$Qcom\kits\sm8550",
    "-I$Qcom\shim",
    "-I$ShimDir"
)
$cflags = @(
    '--target=aarch64-pc-windows-msvc',
    '-ffreestanding', '-fno-builtin', '-fno-stack-protector', '-mno-stack-arg-probe',
    '-O2', '-Wall', '-Wextra'
)

# ---------------------------------------------------------------------------------------------
# 1. Source set
# ---------------------------------------------------------------------------------------------
$srcs = @()
$srcs += Join-Path $Qcom 'kmd\QcomIris.c'
$srcs += Get-ChildItem (Join-Path $Qcom 'src') -Filter '*.c' | Select-Object -ExpandProperty FullName
$srcs += Get-ChildItem (Join-Path $Qcom 'kits\ArmSmmu4K') -Filter '*.c' | Select-Object -ExpandProperty FullName
$srcs += Join-Path $Qcom 'kits\sm7675\Sm7675VideoCc.c'
$srcs += Join-Path $Qcom 'kits\sm8550\QcomMdt.c'
$srcs += Join-Path $Qcom 'kits\sm8550\QcomRpmh.c'
Log ("sources: {0}" -f $srcs.Count)

# ---------------------------------------------------------------------------------------------
# 2. Compile (warnings are recorded, only hard errors stop the build)
# ---------------------------------------------------------------------------------------------
$objs = @()
$warnTotal = 0
foreach ($s in $srcs) {
    $stem = [System.IO.Path]::GetFileNameWithoutExtension($s)
    $obj = Join-Path $ObjDir ($stem + '.obj')
    $out = & $clang @cflags @inc -c $s -o $obj 2>&1
    $rc = $LASTEXITCODE
    $warn = ($out | Select-String -Pattern ': warning:').Count
    $err = ($out | Select-String -Pattern ': error:').Count
    $warnTotal += $warn
    Log ("compile {0,-24} rc={1} warn={2} err={3}" -f $stem, $rc, $warn, $err)
    if ($warn -gt 0) { $out | Select-String -Pattern ': warning:' | ForEach-Object { Log ("  " + $_.Line) } }
    if ($rc -ne 0) {
        $out | Select-Object -First 40 | ForEach-Object { Log ("  " + $_) }
        throw "compile failed: $s"
    }
    $objs += $obj
}
Log ("compiled {0} objects, total warnings={1}" -f $objs.Count, $warnTotal)

# ---------------------------------------------------------------------------------------------
# 3. ntoskrnl.exe import library, grown from lld-link's unresolved symbols
# ---------------------------------------------------------------------------------------------
$ntSyms = New-Object System.Collections.Generic.List[string]
@(
    # --- base list (from SM8550Kit/tools/win_arm64_build.py) ---
    'MmMapIoSpace','MmUnmapIoSpace','MmAllocateContiguousMemorySpecifyCache',
    'MmFreeContiguousMemory','MmFreeContiguousMemorySpecifyCache','MmGetPhysicalAddress',
    'ZwCreateFile','ZwReadFile','ZwWriteFile','ZwDeviceIoControlFile','ZwFlushBuffersFile',
    'ZwQueryInformationFile','ZwQueryDirectoryFile','ZwQuerySystemInformation',
    'IoRegisterShutdownNotification','IoUnregisterShutdownNotification',
    'KeStallExecutionProcessor','KeDelayExecutionThread',
    'KeWaitForSingleObject','KeWaitForMultipleObjects','KeInitializeEvent','KeSetEvent',
    'KeInitializeSpinLock','KeAcquireSpinLockRaiseToDpc','KeReleaseSpinLock',
    'KeQueryPerformanceCounter',
    'KeInitializeDpc','KeInsertQueueDpc','KeRemoveQueueDpc','KeFlushQueuedDpcs',
    'ExInitializeRundownProtection','ExAcquireRundownProtection','ExReleaseRundownProtection',
    'ExWaitForRundownProtectionRelease','IoForwardIrpSynchronously',
    'IoInitializeRemoveLockEx','IoAcquireRemoveLockEx','IoReleaseRemoveLockEx',
    'IoReleaseRemoveLockAndWaitEx',
    'IoWMIRegistrationControl',
    'IoConnectInterruptEx','IoDisconnectInterruptEx','IoAcquireCancelSpinLock','IoReleaseCancelSpinLock',
    'IoAllocateWorkItem','IoFreeWorkItem','IoQueueWorkItem',
    'PsCreateSystemThread','PsTerminateSystemThread','ObReferenceObjectByHandle',
    'ObfDereferenceObject','IoCreateDevice','IoDeleteDevice','IoCreateSymbolicLink',
    'IoDeleteSymbolicLink','IoAttachDeviceToDeviceStack','IoDetachDevice',
    'IofCallDriver','IofCompleteRequest','PoCallDriver','PoStartNextPowerIrp',
    'PoRegisterPowerSettingCallback','PoUnregisterPowerSettingCallback',
    'RtlInitUnicodeString','ZwClose','ExAllocatePool2','ExFreePoolWithTag',
    'ExCreateCallback','ExRegisterCallback','ExUnregisterCallback','ExNotifyCallback'
) | ForEach-Object { if (-not $ntSyms.Contains($_)) { $ntSyms.Add($_) } }

function Write-NtDef([string]$path) {
    $lines = @('LIBRARY ntoskrnl.exe', 'EXPORTS')
    ($ntSyms | Sort-Object -Unique) | ForEach-Object { $lines += ('  ' + $_) }
    Set-Content -Path $path -Value $lines -Encoding ascii
}
function New-NtLib {
    $def = Join-Path $DefDir 'ntoskrnl.def'
    $lib = Join-Path $DefDir 'ntoskrnl.lib'
    Write-NtDef $def
    $o = & $dlltool -m arm64 -d $def -l $lib 2>&1
    if ($LASTEXITCODE -ne 0) { $o | ForEach-Object { Log ("  dlltool: " + $_) }; throw 'llvm-dlltool failed' }
    return $lib
}

$unsigned = Join-Path $OutDir 'QcomIris.unsigned.sys'
$mapFile = Join-Path $OutDir 'QcomIris.map'
$lib = New-NtLib
Log ("ntoskrnl import lib: {0} exports" -f (($ntSyms | Sort-Object -Unique).Count))

$osVersion = '/OSVERSION:10.0'
$linkBase = @(
    '/NOLOGO', '/DRIVER:WDM', '/SUBSYSTEM:NATIVE,10.00', $osVersion,
    '/BASE:0x1C0000000', '/DYNAMICBASE', '/HIGHENTROPYVA', '/FIXED:NO',
    '/NXCOMPAT', '/TSAWARE:NO', '/INTEGRITYCHECK', '/INCREMENTAL:NO', '/ENTRY:DriverEntry',
    "/MAP:$mapFile",
    "/OUT:$unsigned"
)
$done = $false
for ($iter = 1; $iter -le 25 -and -not $done; $iter++) {
    $out = & $lldLink @linkBase @objs $lib 2>&1
    $rc = $LASTEXITCODE
    if ($rc -eq 0) { $done = $true; break }
    # lld-link reports dllimport thunks as "__declspec(dllimport) NAME"
    $missing = @()
    foreach ($line in $out) {
        $m = [regex]::Match($line, 'undefined symbol:\s+(?:__declspec\(dllimport\)\s+)?([A-Za-z_][A-Za-z0-9_]*)')
        if ($m.Success) { $missing += $m.Groups[1].Value }
    }
    $missing = $missing | Sort-Object -Unique
    if ($missing.Count -eq 0) {
        Log ("link iteration {0}: rc={1}, no parsable undefined symbols" -f $iter, $rc)
        $out | Select-Object -First 40 | ForEach-Object { Log ("  " + $_) }
        throw 'link failed without parsable undefined symbols'
    }
    Log ("link iteration {0}: added {1} ntoskrnl exports: {2}" -f $iter, $missing.Count, ($missing -join ', '))
    foreach ($s in $missing) { if (-not $ntSyms.Contains($s)) { $ntSyms.Add($s) } }
    $lib = New-NtLib
}
if (-not $done) { throw 'link did not converge' }
Log ("linked unsigned: " + $unsigned)

# ---------------------------------------------------------------------------------------------
# 4. Sign + PE verification
# ---------------------------------------------------------------------------------------------
$final = Join-Path $OutDir 'QcomIris.sys'
Copy-Item $unsigned $final -Force
if ($Sign) {
    if (-not (Test-Path $Signtool)) { throw "signtool not found: $Signtool" }
    $so = & $Signtool sign /fd SHA256 /sha1 $CertThumbprint $final 2>&1
    $src = $LASTEXITCODE
    $so | ForEach-Object { Log ("  " + $_) }
    Log ("signtool sign rc=" + $src)
    if ($src -ne 0) { throw "signtool sign failed rc=$src" }
    Log ("signed: " + $final)
} else {
    Log ("unsigned copy (no -Sign): " + $final)
}

$fh = & $readobj --file-headers $final 2>&1
$fh | Select-String -Pattern 'Format:|Arch:|Machine:|Subsystem:|EntryPoint|WDM_DRIVER|FORCE_INTEGRITY|NX_COMPAT|DYNAMIC_BASE' | ForEach-Object { Log ("  " + $_.Line.Trim()) }
$imp = & $readobj --coff-imports $final 2>&1
$dllList = @($imp | Select-String -Pattern 'Name: (\S+\.(?:exe|dll))' | ForEach-Object { $_.Matches[0].Groups[1].Value } | Sort-Object -Unique)
Log ("import DLLs: " + ($dllList -join ', '))
if (($dllList.Count -ne 1) -or ([string]$dllList[0] -ne 'ntoskrnl.exe')) { Log 'WARNING: unexpected import DLL set' }
if (Test-Path $mapFile) {
    $dep = Select-String -Path $mapFile -Pattern 'DriverEntry' | Select-Object -First 3
    $dep | ForEach-Object { Log ("  map: " + $_.Line.Trim()) }
}
$entryRva = ($fh | Select-String -Pattern 'AddressOfEntryPoint: (\S+)').Matches.Groups[1].Value
Log ("AddressOfEntryPoint=" + $entryRva)

$fi = Get-Item $final
$sha = (Get-FileHash $final -Algorithm SHA256).Hash
Log ("RESULT size={0} sha256={1}" -f $fi.Length, $sha)
if ($Sign) {
    $vs = & $Signtool verify /pa $final 2>&1
    Log ("signtool verify /pa exit=" + $LASTEXITCODE + " (untrusted-root expected on this host)")
}
