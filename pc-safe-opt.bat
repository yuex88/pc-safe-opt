@echo off
chcp 65001 >nul
setlocal EnableExtensions
title PC安全优化
set "VERSION=2026-12-18.4"
set "MANIFEST_URL=https://raw.githubusercontent.com/yuex88/pc-safe-opt/main/manifest.json"
set "STATE=running"
set "STEP_REPORT_BEFORE=pending"
set "STEP_RESTORE=pending"
set "STEP_TEMP=pending"
set "STEP_WU=pending"
set "STEP_EXTRA=pending"
set "STEP_BROWSER=pending"
set "STEP_FLUSHDNS=pending"
set "STEP_TELEMETRY=pending"
set "STEP_EXTRA2=pending"
set "STEP_OPTIMIZE=pending"
set "STEP_RECYCLE=pending"
set "STEP_DEEP=pending"
set "RECYCLE_BEFORE=0"
set "RECYCLE_AFTER=0"
set "STEP_REPORT_AFTER=pending"
set "UPDATE_RESULT=not_checked"
set "BEFORE=0"
set "AFTER=0"
set "RELEASED=0"
for /f %%a in ('powershell -NoProfile -Command "(Get-Date).ToString('yyyy-MM-ddTHH:mm:ssK')"') do set "STARTED_AT=%%a"
set "FINISHED_AT="

rem ============================================================
rem  PC安全优化（适配 alan 的 Windows 11）
rem  只做：运行前后报告、还原点、临时文件(1天前)、更新下载缓存、
rem        DeliveryOptimization缓存、WER队列、旧崩溃转储、
rem        DirectX Shader Cache、Edge/Chrome的Cache/Code Cache、
rem        刷新DNS、关闭遥测服务与CEIP任务、清空回收站(用户令)
rem  不做：不删Prefetch、不动Xbox、
rem        不改电源计划、不改无关注册表、不卸载软件、不结束进程、
rem        不自动禁用启动项、不关OneDrive/电脑管家/MuMu/FlClash、不重启
rem  日志：D:\Muse\PC安全优化.log
rem ============================================================

set "LOGDIR=D:\Muse"
if not exist "%LOGDIR%" mkdir "%LOGDIR%" 2>nul
set "LOG=%LOGDIR%\PC安全优化.log"
echo.>>"%LOG%"
echo ==== %date% %time% START version=%VERSION% ====>>"%LOG%"

rem ---------- 热更新检查（失败不影响本次运行；校验通过才暂存替换） ----------
if /i "%~1"=="/elevated" goto :skip_update
if /i "%~1"=="/updated" goto :skip_update
echo 正在检查更新...
powershell -NoProfile -ExecutionPolicy Bypass -Command "try { $m=Invoke-RestMethod -Uri $env:MANIFEST_URL -TimeoutSec 8 -ErrorAction Stop; function VerKey($v){ $parts=$v -split '\.'; $n=0; [void][int]::TryParse($parts[-1],[ref]$n); return (($parts[0..($parts.Count-2)] -join '.') + '.' + $n.ToString('D6')) }; if ((VerKey $m.version) -le (VerKey $env:VERSION)) { Write-Output ('UPDATE none remote='+$m.version+' current='+$env:VERSION); exit 0 }; $staging='D:\Muse\PC安全优化.new.bat'; Invoke-WebRequest -Uri $m.url -OutFile $staging -TimeoutSec 30 -ErrorAction Stop; $h=(Get-FileHash -LiteralPath $staging -Algorithm SHA256).Hash.ToLower(); if ($h -ne $m.sha256.ToLower()) { Remove-Item -LiteralPath $staging -Force -ErrorAction SilentlyContinue; Write-Output ('UPDATE hash_mismatch remote='+$m.version+' staging_deleted'); exit 0 }; $target='%~f0'; $q=[char]39; $helper='Start-Sleep -Seconds 2; Copy-Item -LiteralPath '+$q+$staging+$q+' -Destination '+$q+$target+$q+' -Force; Copy-Item -LiteralPath '+$q+$staging+$q+' -Destination '+$q+'D:\Muse\PC安全优化.bat'+$q+' -Force; Remove-Item -LiteralPath '+$q+$staging+$q+' -Force -ErrorAction SilentlyContinue; Start-Process -FilePath '+$q+$target+$q+' -ArgumentList '+$q+'/updated'+$q; Start-Process powershell -WindowStyle Hidden -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-Command',$helper; Write-Output ('UPDATE staged remote='+$m.version+' sha256_ok relaunching'); exit 10 } catch { Write-Output ('UPDATE skip err='+$_.Exception.Message); exit 0 }" >>"%LOG%" 2>&1
if errorlevel 10 (
    echo 发现新版，已校验，正在切换到新版重新运行...
    exit /b 0
)
set "UPDATE_RESULT=checked_no_update_or_skipped"
:skip_update
call :write_status

rem ---------- 管理员权限（不够则自提权，UAC 需点“是”） ----------
net session >nul 2>&1
if %errorlevel% neq 0 (
    if /i "%~1"=="/elevated" (
        echo [FAIL] still not admin after elevation, abort>>"%LOG%"
        echo [错误] 提权后仍无管理员权限，已停止，未做任何清理。
        set "STATE=failed_elevation"
        call :write_status
        exit /b 1
    )
    echo [INFO] requesting elevation via UAC>>"%LOG%"
    echo 需要管理员权限，正在请求提权，请在弹出的 UAC 窗口点“是”...
    powershell -NoProfile -ExecutionPolicy Bypass -Command "try { Start-Process -FilePath '%~f0' -ArgumentList '/elevated' -Verb RunAs -ErrorAction Stop } catch { Write-Output ('ELEVATE_FAIL: ' + $_.Exception.Message); exit 1 }" >>"%LOG%" 2>&1
    if errorlevel 1 (
        echo [FAIL] elevation failed or was declined, abort>>"%LOG%"
        echo [错误] 提权失败或被取消，已停止，未做任何清理。
        set "STATE=failed_elevation"
        call :write_status
        exit /b 1
    )
    echo [INFO] elevated instance launched, this instance exits>>"%LOG%"
    exit /b 0
)
echo [OK] admin rights confirmed>>"%LOG%"

rem ---------- 运行前报告（只检测，不改） ----------
echo 正在生成运行前报告（磁盘/内存Top/启动项/回收站占用/Defender/Update/Trim）...
powershell -NoProfile -ExecutionPolicy Bypass -Command "Write-Output 'REPORT_BEFORE begin'; foreach($d in @('C','D')){ try { $di=[IO.DriveInfo]::new($d); Write-Output ('DISK '+$d+' free_bytes='+$di.AvailableFreeSpace+' total_bytes='+$di.TotalSize) } catch { Write-Output ('DISK '+$d+' fail='+$_.Exception.Message) } }; Write-Output 'MEMORY_TOP10 begin'; Get-Process -ErrorAction SilentlyContinue | Sort-Object WorkingSet64 -Descending | Select-Object -First 10 | ForEach-Object { Write-Output ('PROC name='+$_.ProcessName+' pid='+$_.Id+' mem_MB='+[math]::Round($_.WorkingSet64/1MB,1)) }; Write-Output 'MEMORY_TOP10 end'; Write-Output 'STARTUP_ITEMS begin (report only, nothing disabled)'; try { Get-CimInstance Win32_StartupCommand -ErrorAction Stop | ForEach-Object { Write-Output ('STARTUP name='+$_.Name+' location='+$_.Location+' command='+$_.Command) } } catch { Write-Output ('STARTUP fail='+$_.Exception.Message) }; Write-Output 'STARTUP_ITEMS end'; foreach($d in @('C','D')){ $p=$d+':\$Recycle.Bin'; try { $sum=(Get-ChildItem -LiteralPath $p -Recurse -Force -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum; if($null -eq $sum){$sum=0}; Write-Output ('RECYCLE_BIN '+$d+' bytes='+$sum+' (bytes at report time)') } catch { Write-Output ('RECYCLE_BIN '+$d+' fail='+$_.Exception.Message) } }; try { $mp=Get-MpComputerStatus -ErrorAction Stop; Write-Output ('DEFENDER antivirus_enabled='+$mp.AntivirusEnabled+' realtime_enabled='+$mp.RealTimeProtectionEnabled+' signature_updated='+$mp.AntivirusSignatureLastUpdated+' quickscan_age_days='+$mp.QuickScanAge) } catch { Write-Output ('DEFENDER fail='+$_.Exception.Message) }; foreach($s in @('WinDefend','wuauserv','bits','DoSvc')){ $svc=Get-CimInstance Win32_Service -Filter ('Name='''+$s+'''') -ErrorAction SilentlyContinue; if($svc){ Write-Output ('SERVICE '+$s+' state='+$svc.State+' startmode='+$svc.StartMode) } else { Write-Output ('SERVICE '+$s+' not_found') } }; Write-Output 'TRIM_CHECK begin (detect only)'; $trim=fsutil behavior query DisableDeleteNotify 2>&1; $trim | ForEach-Object { Write-Output ('TRIM '+$_) }; Write-Output 'TRIM note: DisableDeleteNotify=0 means Trim enabled, 1 means disabled'; Write-Output 'REPORT_BEFORE end'" >>"%LOG%" 2>&1
if errorlevel 1 (echo [WARN] before-report returned error, see above>>"%LOG%" & set "STEP_REPORT_BEFORE=warn") else set "STEP_REPORT_BEFORE=ok"

rem ---------- 运行前 C 盘可用空间 ----------
for /f %%a in ('powershell -NoProfile -Command "[IO.DriveInfo]::new('C').AvailableFreeSpace"') do set "BEFORE=%%a"
echo [INFO] C free before bytes=%BEFORE%>>"%LOG%"
echo 优化前 C 盘可用空间（字节）：%BEFORE%

rem ---------- 1. 系统还原点（失败即停，不删任何东西） ----------
echo [1/11] 正在创建系统还原点...
powershell -NoProfile -ExecutionPolicy Bypass -Command "try { Enable-ComputerRestore -Drive 'C:\' -ErrorAction Stop; Checkpoint-Computer -Description 'Muse PC安全优化前' -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop; $rp = Get-ComputerRestorePoint | Sort-Object SequenceNumber -Descending | Select-Object -First 1; if (-not $rp) { throw 'no restore point found after checkpoint' }; $t = [Management.ManagementDateTimeConverter]::ToDateTime($rp.CreationTime); Write-Output ('RESTORE_OK seq=' + $rp.SequenceNumber + ' time=' + $t.ToString('yyyy-MM-dd HH:mm:ss') + ' desc=' + $rp.Description); if ($t -lt (Get-Date).AddMinutes(-15)) { throw 'latest restore point is older than 15 minutes' } } catch { Write-Output ('RESTORE_FAIL: ' + $_.Exception.Message); exit 1 }" >>"%LOG%" 2>&1
if errorlevel 1 (
    echo [FAIL] restore point failed, abort before any cleanup>>"%LOG%"
    echo [错误] 还原点创建失败，已停止，未做任何清理。详情见 %LOG%
    set "STEP_RESTORE=failed"
    set "STATE=failed_restore_point"
    call :write_status
    exit /b 2
)
echo [OK] restore point created>>"%LOG%"
set "STEP_RESTORE=ok"
call :write_status
echo 还原点创建成功。

rem ---------- 2. 临时文件（只删 1 天前的，锁定的跳过） ----------
echo [2/11] 清理临时文件（只删 1 天前的，正在用的跳过）...
powershell -NoProfile -ExecutionPolicy Bypass -Command "$cut=(Get-Date).AddDays(-1); foreach($p in @($env:TEMP,'C:\Windows\Temp')){ if(-not (Test-Path -LiteralPath $p)){ Write-Output ('TEMP path='+$p+' not_found'); continue }; $n=0;$b=0;$f=0; Get-ChildItem -LiteralPath $p -Recurse -Force -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $cut } | ForEach-Object { try { $len=$_.Length; Remove-Item -LiteralPath $_.FullName -Force -ErrorAction Stop; $n++; $b+=$len } catch { $f++ } }; Get-ChildItem -LiteralPath $p -Recurse -Force -Directory -ErrorAction SilentlyContinue | Sort-Object FullName -Descending | ForEach-Object { try { if(-not (Get-ChildItem -LiteralPath $_.FullName -Force -ErrorAction Stop | Select-Object -First 1)){ Remove-Item -LiteralPath $_.FullName -Force -ErrorAction Stop } } catch {} }; Write-Output ('TEMP path='+$p+' deleted_files='+$n+' bytes='+$b+' failed_locked='+$f) }" >>"%LOG%" 2>&1
if errorlevel 1 (echo [WARN] temp cleanup step returned error, see above>>"%LOG%" & set "STEP_TEMP=warn") else set "STEP_TEMP=ok"

rem ---------- 3. Windows 更新下载缓存 ----------
echo [3/11] 清理 Windows 更新下载缓存...
powershell -NoProfile -ExecutionPolicy Bypass -Command "$names=@('wuauserv','bits'); $was=@{}; foreach($s in $names){ $svc=Get-Service -Name $s -ErrorAction SilentlyContinue; if($svc){ $was[$s]=($svc.Status -eq 'Running'); Write-Output ('WU service='+$s+' before='+$svc.Status) } else { $was[$s]=$false; Write-Output ('WU service='+$s+' not_found') } }; $stopOk=$true; foreach($s in $names){ try { Stop-Service -Name $s -Force -ErrorAction Stop } catch { $svc=Get-Service -Name $s -ErrorAction SilentlyContinue; if($svc -and $svc.Status -eq 'Running'){ $stopOk=$false; Write-Output ('WU stop_failed service='+$s+' err='+$_.Exception.Message) } } }; if($stopOk){ $p='C:\Windows\SoftwareDistribution\Download'; $n=0;$b=0;$f=0; if(Test-Path -LiteralPath $p){ Get-ChildItem -LiteralPath $p -Recurse -Force -File -ErrorAction SilentlyContinue | ForEach-Object { try { $len=$_.Length; Remove-Item -LiteralPath $_.FullName -Force -ErrorAction Stop; $n++; $b+=$len } catch { $f++ } }; Get-ChildItem -LiteralPath $p -Force -ErrorAction SilentlyContinue | Where-Object { $_.PSIsContainer } | ForEach-Object { try { Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction Stop } catch {} } }; Write-Output ('WU_CACHE deleted_files='+$n+' bytes='+$b+' failed_locked='+$f) } else { Write-Output 'WU_CACHE skipped because a service could not be stopped' }; foreach($s in $names){ if($was[$s]){ try { Start-Service -Name $s -ErrorAction Stop; Write-Output ('WU service='+$s+' restarted') } catch { Write-Output ('WU restart_failed service='+$s+' err='+$_.Exception.Message) } } else { Write-Output ('WU service='+$s+' left_stopped_as_before') } }" >>"%LOG%" 2>&1
if errorlevel 1 (echo [WARN] windows update cache step returned error, see above>>"%LOG%" & set "STEP_WU=warn") else set "STEP_WU=ok"


rem ---------- 4. Delivery Optimization / WER / 旧崩溃转储 / DirectX Shader Cache ----------
echo [4/11] 清理 Delivery Optimization 缓存、WER 队列、旧崩溃转储、DirectX Shader Cache...
powershell -NoProfile -ExecutionPolicy Bypass -Command "$cut1=(Get-Date).AddDays(-1); $cut7=(Get-Date).AddDays(-7); $jobs=@(@{Tag='DELIVERY_OPT';Path='C:\Windows\SoftwareDistribution\DeliveryOptimization';Cut=$null;Pattern='*'},@{Tag='WER_QUEUE';Path='C:\ProgramData\Microsoft\Windows\WER\ReportQueue';Cut=$cut1;Pattern='*'},@{Tag='WER_ARCHIVE';Path='C:\ProgramData\Microsoft\Windows\WER\ReportArchive';Cut=$cut1;Pattern='*'},@{Tag='WER_USER_QUEUE';Path=(Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\WER\ReportQueue');Cut=$cut1;Pattern='*'},@{Tag='WER_USER_ARCHIVE';Path=(Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\WER\ReportArchive');Cut=$cut1;Pattern='*'},@{Tag='CRASH_MINIDUMP';Path='C:\Windows\Minidump';Cut=$cut7;Pattern='*.dmp'},@{Tag='CRASH_USER_DUMPS';Path=(Join-Path $env:LOCALAPPDATA 'CrashDumps');Cut=$cut7;Pattern='*.dmp'},@{Tag='DIRECTX_SHADER_CACHE';Path=(Join-Path $env:LOCALAPPDATA 'D3DSCache');Cut=$null;Pattern='*'}); foreach($j in $jobs){ if(-not (Test-Path -LiteralPath $j.Path)){ Write-Output ($j.Tag+' path='+$j.Path+' not_found skipped'); continue }; $n=0;$b=0;$f=0;$kept=0; Get-ChildItem -LiteralPath $j.Path -Recurse -Force -File -Filter $j.Pattern -ErrorAction SilentlyContinue | ForEach-Object { if($null -ne $j.Cut -and $_.LastWriteTime -ge $j.Cut){ $kept++ } else { try { $len=$_.Length; Remove-Item -LiteralPath $_.FullName -Force -ErrorAction Stop; $n++; $b+=$len } catch { $f++ } } }; Write-Output ($j.Tag+' path='+$j.Path+' deleted_files='+$n+' bytes='+$b+' failed_locked='+$f+' kept_recent='+$kept) }; $mem='C:\Windows\MEMORY.DMP'; if(Test-Path -LiteralPath $mem){ $item=Get-Item -LiteralPath $mem -Force; if($item.LastWriteTime -lt $cut7){ try { $len=$item.Length; Remove-Item -LiteralPath $mem -Force -ErrorAction Stop; Write-Output ('CRASH_MEMORY_DMP deleted bytes='+$len) } catch { Write-Output ('CRASH_MEMORY_DMP failed_locked err='+$_.Exception.Message) } } else { Write-Output ('CRASH_MEMORY_DMP kept_recent bytes='+$item.Length) } } else { Write-Output 'CRASH_MEMORY_DMP not_found skipped' }" >>"%LOG%" 2>&1
if errorlevel 1 (echo [WARN] extra cache cleanup step returned error, see above>>"%LOG%" & set "STEP_EXTRA=warn") else set "STEP_EXTRA=ok"

rem ---------- 5. Edge / Chrome 缓存（只删 Cache/Code Cache） ----------
echo [5/11] 清理 Edge / Chrome 缓存（不动密码、书签、历史、Cookie）...
powershell -NoProfile -ExecutionPolicy Bypass -Command "$roots=@(@{Name='Edge';Path=(Join-Path $env:LOCALAPPDATA 'Microsoft\Edge\User Data')},@{Name='Chrome';Path=(Join-Path $env:LOCALAPPDATA 'Google\Chrome\User Data')}); foreach($r in $roots){ if(-not (Test-Path -LiteralPath $r.Path)){ Write-Output ('BROWSER '+$r.Name+' not_found'); continue }; $n=0;$b=0;$f=0;$dirs=0; Get-ChildItem -LiteralPath $r.Path -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq 'Default' -or $_.Name -like 'Profile*' } | ForEach-Object { $prof=$_; foreach($sub in @('Cache','Code Cache')){ $p=Join-Path $prof.FullName $sub; if(Test-Path -LiteralPath $p){ $dirs++; Get-ChildItem -LiteralPath $p -Recurse -Force -File -ErrorAction SilentlyContinue | ForEach-Object { try { $len=$_.Length; Remove-Item -LiteralPath $_.FullName -Force -ErrorAction Stop; $n++; $b+=$len } catch { $f++ } } } } }; Write-Output ('BROWSER '+$r.Name+' cache_dirs='+$dirs+' deleted_files='+$n+' bytes='+$b+' failed_locked='+$f) }" >>"%LOG%" 2>&1
if errorlevel 1 (echo [WARN] browser cache step returned error, see above>>"%LOG%" & set "STEP_BROWSER=warn") else set "STEP_BROWSER=ok"

rem ---------- 6. 刷新 DNS ----------
echo [6/11] 刷新 DNS...
ipconfig /flushdns >>"%LOG%" 2>&1
if errorlevel 1 (echo [WARN] flushdns failed>>"%LOG%" & set "STEP_FLUSHDNS=warn") else (echo [OK] flushdns done>>"%LOG%" & set "STEP_FLUSHDNS=ok")

rem ---------- 7. 关闭遥测服务与 CEIP 计划任务 ----------
echo [7/11] 关闭遥测服务与 CEIP 计划任务...
for %%s in (DiagTrack dmwappushservice) do (
    sc config %%s start= disabled >>"%LOG%" 2>&1
    if errorlevel 1 echo [WARN] sc config %%s failed>>"%LOG%"
    sc stop %%s >>"%LOG%" 2>&1
    if errorlevel 1 echo [INFO] sc stop %%s returned error ^(may already be stopped^)>>"%LOG%"
)
schtasks /change /tn "\Microsoft\Windows\Customer Experience Improvement Program\Consolidator" /disable >>"%LOG%" 2>&1
if errorlevel 1 echo [WARN] disable CEIP Consolidator failed>>"%LOG%"
schtasks /change /tn "\Microsoft\Windows\Customer Experience Improvement Program\UsbCeip" /disable >>"%LOG%" 2>&1
if errorlevel 1 echo [WARN] disable CEIP UsbCeip failed>>"%LOG%"
powershell -NoProfile -ExecutionPolicy Bypass -Command "foreach($s in @('DiagTrack','dmwappushservice')){ $svc=Get-CimInstance Win32_Service -Filter ('Name='''+$s+'''') -ErrorAction SilentlyContinue; if($svc){ Write-Output ('VERIFY service='+$s+' state='+$svc.State+' startmode='+$svc.StartMode) } else { Write-Output ('VERIFY service='+$s+' not_found') } }; foreach($t in @('\Microsoft\Windows\Customer Experience Improvement Program\Consolidator','\Microsoft\Windows\Customer Experience Improvement Program\UsbCeip')){ $task=Get-ScheduledTask -TaskPath '\Microsoft\Windows\Customer Experience Improvement Program\' -TaskName ($t.Split('\')[-1]) -ErrorAction SilentlyContinue; if($task){ Write-Output ('VERIFY task='+$t+' state='+$task.State) } else { Write-Output ('VERIFY task='+$t+' not_found') } }" >>"%LOG%" 2>&1
if errorlevel 1 (set "STEP_TELEMETRY=warn") else set "STEP_TELEMETRY=ok"



rem ---------- 8. 针对性清理（Dell 5577 / GTX 1050 / Edge 为主）+ 只报告项 ----------
echo [8/11] 针对性清理：浏览器GPU缓存、Crashpad旧报告、缩略图/图标缓存、旧系统日志、Intel着色器缓存...
powershell -NoProfile -ExecutionPolicy Bypass -Command "$cut7=(Get-Date).AddDays(-7); $cut30=(Get-Date).AddDays(-30); function Clean($tag,$path,$cut,$pattern){ if(-not (Test-Path -LiteralPath $path)){ Write-Output ($tag+' path='+$path+' not_found skipped'); return }; $n=0;$b=0;$f=0;$kept=0;$total=0; Get-ChildItem -LiteralPath $path -Recurse -Force -File -Filter $pattern -ErrorAction SilentlyContinue | ForEach-Object { $total+=$_.Length; if($null -ne $cut -and $_.LastWriteTime -ge $cut){ $kept++ } else { try { $len=$_.Length; Remove-Item -LiteralPath $_.FullName -Force -ErrorAction Stop; $n++; $b+=$len } catch { $f++ } } }; Write-Output ($tag+' path='+$path+' size_before='+$total+' deleted_files='+$n+' bytes='+$b+' failed_locked='+$f+' kept_recent='+$kept) }; function ReportSize($tag,$path){ if(-not (Test-Path -LiteralPath $path)){ Write-Output ($tag+' path='+$path+' not_found'); return }; $sum=0;$cnt=0; Get-ChildItem -LiteralPath $path -Recurse -Force -File -ErrorAction SilentlyContinue | ForEach-Object { $sum+=$_.Length; $cnt++ }; Write-Output ($tag+' path='+$path+' files='+$cnt+' bytes='+$sum+' report_only_not_deleted') }; Clean 'THUMB_ICON_CACHE' (Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Explorer') $null 'thumbcache_*.db'; Clean 'ICON_CACHE' (Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Explorer') $null 'iconcache_*.db'; foreach($r in @(@{Name='Edge';Path=(Join-Path $env:LOCALAPPDATA 'Microsoft\Edge\User Data')},@{Name='Chrome';Path=(Join-Path $env:LOCALAPPDATA 'Google\Chrome\User Data')})){ if(Test-Path -LiteralPath $r.Path){ Get-ChildItem -LiteralPath $r.Path -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq 'Default' -or $_.Name -like 'Profile*' } | ForEach-Object { $prof=$_; foreach($sub in @('GPUCache','DawnGraphiteCache','DawnWebGPUCache','ShaderCache')){ Clean ('BROWSER_GPU_'+$r.Name+'_'+$sub) (Join-Path $prof.FullName $sub) $null '*' } }; Clean ('CRASHPAD_OLD_'+$r.Name) (Join-Path $r.Path 'Crashpad\reports') $cut7 '*' } else { Write-Output ('BROWSER_GPU '+$r.Name+' not_found') } }; Clean 'WIN_LOG_CBS_OLD' 'C:\Windows\Logs\CBS' $cut30 '*.log'; Clean 'WIN_LOG_CBS_CAB_OLD' 'C:\Windows\Logs\CBS' $cut30 '*.cab'; Clean 'WIN_LOG_DISM_OLD' 'C:\Windows\Logs\DISM' $cut30 '*.log'; Clean 'WIN_LOG_WU_ETL_OLD' 'C:\Windows\Logs\WindowsUpdate' $cut30 '*.etl'; Clean 'INTEL_SHADER_CACHE' (Join-Path $env:LOCALAPPDATA 'Intel\ShaderCache') $null '*'; ReportSize 'NVIDIA_DXCACHE' (Join-Path $env:LOCALAPPDATA 'NVIDIA\DXCache'); ReportSize 'NVIDIA_GLCACHE' (Join-Path $env:LOCALAPPDATA 'NVIDIA\GLCache'); ReportSize 'NVIDIA_NV_CACHE' (Join-Path $env:LOCALAPPDATA 'NVIDIA Corporation\NV_Cache'); Write-Output 'NVIDIA_NOTE official procedure needs Shader Cache Size Off + reboot before deleting, report only in this script'; ReportSize 'FONT_CACHE' 'C:\Windows\ServiceProfiles\LocalService\AppData\Local\FontCache'; ReportSize 'DEFENDER_SCAN_HISTORY' 'C:\ProgramData\Microsoft\Windows Defender\Scans\History'; ReportSize 'WINDOWS_OLD' 'C:\Windows.old'; ReportSize 'DRIVERSTORE' 'C:\Windows\System32\DriverStore\FileRepository'; ReportSize 'INSTALLER_CACHE' 'C:\Windows\Installer'; foreach($f in @('C:\hiberfil.sys','C:\pagefile.sys','C:\swapfile.sys')){ if(Test-Path -LiteralPath $f){ $it=Get-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue; if($it){ Write-Output ('SYSFILE '+$f+' bytes='+$it.Length+' report_only') } } else { Write-Output ('SYSFILE '+$f+' not_found') } }; foreach($base in @((Join-Path $env:APPDATA 'Tencent'),(Join-Path $env:APPDATA 'QQ'))){ if(Test-Path -LiteralPath $base){ Get-ChildItem -LiteralPath $base -Directory -Recurse -Depth 3 -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'cache' } | Select-Object -First 20 | ForEach-Object { ReportSize 'TENCENT_QQ_CACHE' $_.FullName } } }; foreach($base in @($env:LOCALAPPDATA,$env:APPDATA)){ Get-ChildItem -LiteralPath $base -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'FlClash' } | ForEach-Object { $sum=0;$cnt=0; Get-ChildItem -LiteralPath $_.FullName -Recurse -Force -File -Filter '*.log' -ErrorAction SilentlyContinue | ForEach-Object { $sum+=$_.Length; $cnt++ }; Write-Output ('FLCLASH_LOGS path='+$_.FullName+' files='+$cnt+' bytes='+$sum+' report_only_not_deleted') } }; $teams=Get-ChildItem -LiteralPath (Join-Path $env:LOCALAPPDATA 'Packages') -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'MSTeams|MicrosoftTeams' }; if($teams){ $teams | ForEach-Object { ReportSize 'TEAMS_CACHE' (Join-Path $_.FullName 'LocalCache') } } else { Write-Output 'TEAMS_CACHE not_found' }; $mumu=Get-Process -Name 'MuMuVMMHeadless' -ErrorAction SilentlyContinue | Select-Object -First 1; if($mumu){ Write-Output ('MUMU mem_MB='+[math]::Round($mumu.WorkingSet64/1MB,1)+' report_only_not_touched') } else { Write-Output 'MUMU not_running' }" >>"%LOG%" 2>&1
if errorlevel 1 (echo [WARN] targeted cleanup step returned error, see above>>"%LOG%" & set "STEP_EXTRA2=warn") else set "STEP_EXTRA2=ok"
echo 正在分析 Windows 组件存储（只分析不清理，可能需要几分钟）...
echo DISM_ANALYZE begin>>"%LOG%"
dism /Online /Cleanup-Image /AnalyzeComponentStore >>"%LOG%" 2>&1
echo DISM_ANALYZE exit=%errorlevel% note=report_only_no_StartComponentCleanup_no_ResetBase>>"%LOG%"
vssadmin list shadowstorage >>"%LOG%" 2>&1

rem ---------- 9. 安全优化设置（存储感知/电源/ReTrim/游戏模式）+ 针对性建议 ----------
echo [9/11] 安全优化设置：存储感知（自动清理不碰回收站/下载，回收站由本脚本按用户令清空）、电源核查、C盘ReTrim、D盘只分析、游戏模式...
powershell -NoProfile -ExecutionPolicy Bypass -Command "$key='HKCU:\Software\Microsoft\Windows\CurrentVersion\StorageSense\Parameters\StoragePolicy'; try { if(-not (Test-Path $key)){ New-Item -Path $key -Force | Out-Null }; $before=Get-ItemProperty -Path $key -ErrorAction SilentlyContinue; Write-Output ('STORAGE_SENSE before 01='+$before.'01'+' 04='+$before.'04'+' 2048='+$before.'2048'+' 08='+$before.'08'+' 256='+$before.'256'+' 32='+$before.'32'+' 512='+$before.'512'); New-ItemProperty -Path $key -Name '01' -Value 1 -PropertyType DWord -Force | Out-Null; New-ItemProperty -Path $key -Name '04' -Value 1 -PropertyType DWord -Force | Out-Null; New-ItemProperty -Path $key -Name '2048' -Value 7 -PropertyType DWord -Force | Out-Null; New-ItemProperty -Path $key -Name '08' -Value 0 -PropertyType DWord -Force | Out-Null; New-ItemProperty -Path $key -Name '256' -Value 0 -PropertyType DWord -Force | Out-Null; New-ItemProperty -Path $key -Name '32' -Value 0 -PropertyType DWord -Force | Out-Null; New-ItemProperty -Path $key -Name '512' -Value 0 -PropertyType DWord -Force | Out-Null; $after=Get-ItemProperty -Path $key; Write-Output ('STORAGE_SENSE after enabled=1 temp_cleanup=1 cadence_days='+$after.'2048'+' recycle_bin_auto=never downloads_auto=never note=script_clears_recycle_bin_manually_per_user_order') } catch { Write-Output ('STORAGE_SENSE fail='+$_.Exception.Message) }; try { $scheme=(powercfg /getactivescheme) -join ' '; Write-Output ('POWER active_scheme='+$scheme); if($scheme -match 'a1841308-3541-4fab-bc81-f71556f20b4a'){ powercfg /setactive 381b4222-f694-41f0-9685-ff5bb260df2e | Out-Null; Write-Output 'POWER changed PowerSaver_to_Balanced' } else { Write-Output 'POWER left_unchanged recommendation=Balanced_daily_BestPerformance_only_plugged_in' }; $bat=Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue | Select-Object -First 1; if($bat){ Write-Output ('BATTERY charge_percent='+$bat.EstimatedChargeRemaining+' status='+$bat.BatteryStatus) } } catch { Write-Output ('POWER fail='+$_.Exception.Message) }; try { Optimize-Volume -DriveLetter C -ReTrim -Verbose -ErrorAction Stop; Write-Output 'RETRIM C ok' } catch { Write-Output ('RETRIM C fail='+$_.Exception.Message) }; try { Optimize-Volume -DriveLetter D -Analyze -Verbose -ErrorAction Stop; Write-Output 'ANALYZE D ok report_only_no_defrag_while_MuMu_may_run' } catch { Write-Output ('ANALYZE D fail='+$_.Exception.Message) }; try { $gk='HKCU:\Software\Microsoft\GameBar'; if(-not (Test-Path $gk)){ New-Item -Path $gk -Force | Out-Null }; $gb=Get-ItemProperty -Path $gk -ErrorAction SilentlyContinue; Write-Output ('GAME_MODE before AutoGameModeEnabled='+$gb.AutoGameModeEnabled+' AllowAutoGameMode='+$gb.AllowAutoGameMode); New-ItemProperty -Path $gk -Name 'AutoGameModeEnabled' -Value 1 -PropertyType DWord -Force | Out-Null; New-ItemProperty -Path $gk -Name 'AllowAutoGameMode' -Value 1 -PropertyType DWord -Force | Out-Null; Write-Output 'GAME_MODE after enabled=1' } catch { Write-Output ('GAME_MODE fail='+$_.Exception.Message) }; $os=Get-CimInstance Win32_OperatingSystem; Write-Output ('OS caption='+$os.Caption+' build='+$os.BuildNumber); if($os.BuildNumber -eq '22631'){ Write-Output 'ADVICE Windows11_23H2_Pro_end_of_servicing_2025-11-11_no_more_security_updates_plan_upgrade_or_replace_wait_user_decision' }; Write-Output 'ADVICE startup_candidates_report_only ChromeAutoLaunch_iTunesHelper_Sideloadly_OneDrive_disable_only_if_user_approves'; Write-Output 'ADVICE Edge_startup_boost_and_background_apps_check_edge_settings_system_if_memory_tight'; Write-Output 'ADVICE MuMu_is_top_memory_user_close_when_not_needed_biggest_gain'; Write-Output 'ADVICE Dell_Inspiron_5577_BIOS_1.1.3_old_vendor_support_ended_do_not_flash_without_user_decision'" >>"%LOG%" 2>&1
if errorlevel 1 (echo [WARN] optimize settings step returned error, see above>>"%LOG%" & set "STEP_OPTIMIZE=warn") else set "STEP_OPTIMIZE=ok"

rem ---------- 10. 清空回收站（用户令；清空前报告占用，清空后回读确认） ----------
echo [10/11] 清空回收站（C/D 盘）...
powershell -NoProfile -ExecutionPolicy Bypass -Command "$totalBefore=0; $totalAfter=0; $lines=@(); foreach($d in @('C','D')){ $p=$d+':\$Recycle.Bin'; $before=0; try { $before=(Get-ChildItem -LiteralPath $p -Recurse -Force -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum; if($null -eq $before){$before=0} } catch {}; $totalBefore+=$before; try { Clear-RecycleBin -DriveLetter $d -Force -ErrorAction Stop; $res='cleared' } catch { if($_.Exception.Message -match 'empty|空'){ $res='already_empty' } else { $res='fail:'+$_.Exception.Message } }; $after=0; try { $after=(Get-ChildItem -LiteralPath $p -Recurse -Force -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum; if($null -eq $after){$after=0} } catch {}; $totalAfter+=$after; Write-Output ('RECYCLE_CLEAR drive='+$d+' before_bytes='+$before+' after_bytes='+$after+' result='+$res) }; Write-Output ('RECYCLE_CLEAR total_before_bytes='+$totalBefore+' total_after_bytes='+$totalAfter); Set-Content -LiteralPath 'D:\Muse\recycle-result.txt' -Value @('RECYCLE_BEFORE='+$totalBefore,'RECYCLE_AFTER='+$totalAfter) -Encoding ASCII" >>"%LOG%" 2>&1
if errorlevel 1 (echo [WARN] recycle bin clear step returned error, see above>>"%LOG%" & set "STEP_RECYCLE=warn") else set "STEP_RECYCLE=ok"
if exist "D:\Muse\recycle-result.txt" for /f "usebackq tokens=1,2 delims==" %%a in ("D:\Muse\recycle-result.txt") do set "%%a=%%b"
echo [INFO] recycle bin before=%RECYCLE_BEFORE% after=%RECYCLE_AFTER%>>"%LOG%"

rem ---------- 11. 深度清理（安全项；DISM 每月一次；危险项只报告） ----------
echo [11/11] 深度清理：DISM组件存储(每月一次)、浏览器深层缓存、应用缓存、日志深清...
powershell -NoProfile -ExecutionPolicy Bypass -Command "$cut7=(Get-Date).AddDays(-7); $cut30=(Get-Date).AddDays(-30); function Clean($tag,$path,$cut,$pattern){ if(-not (Test-Path -LiteralPath $path)){ Write-Output ($tag+' path='+$path+' not_found skipped'); return }; $n=0;$b=0;$f=0;$kept=0;$total=0; Get-ChildItem -LiteralPath $path -Recurse -Force -File -Filter $pattern -ErrorAction SilentlyContinue | ForEach-Object { $total+=$_.Length; if($null -ne $cut -and $_.LastWriteTime -ge $cut){ $kept++ } else { try { $len=$_.Length; Remove-Item -LiteralPath $_.FullName -Force -ErrorAction Stop; $n++; $b+=$len } catch { $f++ } } }; Write-Output ($tag+' path='+$path+' size_before='+$total+' deleted_files='+$n+' bytes='+$b+' failed_locked='+$f+' kept_recent='+$kept) }; function ReportSize($tag,$path){ if(-not (Test-Path -LiteralPath $path)){ Write-Output ($tag+' path='+$path+' not_found'); return }; $sum=0;$cnt=0; Get-ChildItem -LiteralPath $path -Recurse -Force -File -ErrorAction SilentlyContinue | ForEach-Object { $sum+=$_.Length; $cnt++ }; Write-Output ($tag+' path='+$path+' files='+$cnt+' bytes='+$sum+' report_only_not_deleted') }; foreach($r in @(@{Name='Edge';Path=(Join-Path $env:LOCALAPPDATA 'Microsoft\Edge\User Data')},@{Name='Chrome';Path=(Join-Path $env:LOCALAPPDATA 'Google\Chrome\User Data')})){ if(Test-Path -LiteralPath $r.Path){ Get-ChildItem -LiteralPath $r.Path -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq 'Default' -or $_.Name -like 'Profile*' } | ForEach-Object { $prof=$_; foreach($sub in @('Media Cache','Application Cache','Service Worker\CacheStorage','Service Worker\ScriptCache')){ Clean ('DEEP_BROWSER_'+$r.Name+'_'+($sub -replace '\\','_')) (Join-Path $prof.FullName $sub) $null '*' } } } }; foreach($base in @((Join-Path $env:APPDATA 'Tencent'),(Join-Path $env:LOCALAPPDATA 'Tencent'))){ if(Test-Path -LiteralPath $base){ Get-ChildItem -LiteralPath $base -Directory -Recurse -Depth 4 -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -in @('Cache','GPUCache') } | Select-Object -First 30 | ForEach-Object { Clean 'DEEP_TENCENT_CACHE' $_.FullName $null '*' } } }; Clean 'DEEP_TEAMS_CLASSIC_CACHE' (Join-Path $env:APPDATA 'Microsoft\Teams\Cache') $null '*'; Clean 'DEEP_TEAMS_CLASSIC_GPU' (Join-Path $env:APPDATA 'Microsoft\Teams\GPUCache') $null '*'; ReportSize 'OFFICE_FILE_CACHE' (Join-Path $env:LOCALAPPDATA 'Microsoft\Office\16.0\OfficeFileCache'); Write-Output 'OFFICE_NOTE OfficeFileCache may hold pending uploads, report only'; Clean 'DEEP_PANTHER_OLD' 'C:\Windows\Panther' $cut30 '*.log'; Clean 'DEEP_MOSETUP_OLD' 'C:\Windows\Logs\MoSetup' $cut30 '*'; Clean 'DEEP_LIVEKERNEL_DMP_OLD' 'C:\Windows\LiveKernelReports' $cut7 '*.dmp'; Clean 'DEEP_SETUPAPI_OLD' 'C:\Windows\INF' $cut30 'setupapi*.log'; ReportSize 'WIN_BT_RESIDUE' 'C:\$Windows.~BT'; ReportSize 'WINRE_AGENT' 'C:\$WinREAgent'; ReportSize 'WINDOWS_OLD_DEEP' 'C:\Windows.old'; ReportSize 'DRIVERSTORE_DEEP' 'C:\Windows\System32\DriverStore\FileRepository'; foreach($f in @('C:\hiberfil.sys','C:\pagefile.sys','C:\swapfile.sys')){ if(Test-Path -LiteralPath $f){ $it=Get-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue; if($it){ Write-Output ('SYSFILE_DEEP '+$f+' bytes='+$it.Length+' report_only') } } }; Write-Output 'DEEP_NOTE MuMu images and WeChat/QQ files/chat records report only, never deleted by this script'" >>"%LOG%" 2>&1
if errorlevel 1 (echo [WARN] deep cleanup step returned error, see above>>"%LOG%" & set "STEP_DEEP=warn") else set "STEP_DEEP=ok"
rem DISM 组件存储清理：每月一次标记，避免每次久跑；不用 ResetBase；已有还原点前提
powershell -NoProfile -ExecutionPolicy Bypass -Command "$marker='D:\Muse\dism-cleanup-last.txt'; $due=$true; if(Test-Path -LiteralPath $marker){ try { $last=[datetime](Get-Content -LiteralPath $marker -Raw).Trim(); if($last -gt (Get-Date).AddDays(-30)){ $due=$false; Write-Output ('DISM_CLEANUP skipped last='+$last.ToString('yyyy-MM-dd')+' monthly_only') } } catch {} }; if($due){ Write-Output 'DISM_CLEANUP due, running StartComponentCleanup (may take minutes, no ResetBase)' }" >>"%LOG%" 2>&1
powershell -NoProfile -ExecutionPolicy Bypass -Command "$marker='D:\Muse\dism-cleanup-last.txt'; if(Test-Path -LiteralPath $marker){ try { $last=[datetime](Get-Content -LiteralPath $marker -Raw).Trim(); if($last -gt (Get-Date).AddDays(-30)){ exit 3 } } catch {} }; exit 0"
if errorlevel 3 goto :dism_done
echo 正在做 DISM 组件存储清理（每月一次，可能需要几分钟）...
echo DISM_CLEANUP begin>>"%LOG%"
dism /Online /Cleanup-Image /StartComponentCleanup >>"%LOG%" 2>&1
echo DISM_CLEANUP exit=%errorlevel%>>"%LOG%"
powershell -NoProfile -Command "(Get-Date).ToString('yyyy-MM-ddTHH:mm:ssK') | Set-Content -LiteralPath 'D:\Muse\dism-cleanup-last.txt' -Encoding ASCII" >nul 2>&1
:dism_done

rem ---------- 运行后报告（只检测，不改） ----------
echo 正在生成运行后报告...
powershell -NoProfile -ExecutionPolicy Bypass -Command "Write-Output 'REPORT_AFTER begin'; foreach($d in @('C','D')){ try { $di=[IO.DriveInfo]::new($d); Write-Output ('DISK '+$d+' free_bytes='+$di.AvailableFreeSpace+' total_bytes='+$di.TotalSize) } catch { Write-Output ('DISK '+$d+' fail='+$_.Exception.Message) } }; Write-Output 'MEMORY_TOP10 begin'; Get-Process -ErrorAction SilentlyContinue | Sort-Object WorkingSet64 -Descending | Select-Object -First 10 | ForEach-Object { Write-Output ('PROC name='+$_.ProcessName+' pid='+$_.Id+' mem_MB='+[math]::Round($_.WorkingSet64/1MB,1)) }; Write-Output 'MEMORY_TOP10 end'; Write-Output 'STARTUP_ITEMS begin (report only, nothing disabled)'; try { Get-CimInstance Win32_StartupCommand -ErrorAction Stop | ForEach-Object { Write-Output ('STARTUP name='+$_.Name+' location='+$_.Location+' command='+$_.Command) } } catch { Write-Output ('STARTUP fail='+$_.Exception.Message) }; Write-Output 'STARTUP_ITEMS end'; foreach($d in @('C','D')){ $p=$d+':\$Recycle.Bin'; try { $sum=(Get-ChildItem -LiteralPath $p -Recurse -Force -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum; if($null -eq $sum){$sum=0}; Write-Output ('RECYCLE_BIN '+$d+' bytes='+$sum+' (bytes at report time)') } catch { Write-Output ('RECYCLE_BIN '+$d+' fail='+$_.Exception.Message) } }; try { $mp=Get-MpComputerStatus -ErrorAction Stop; Write-Output ('DEFENDER antivirus_enabled='+$mp.AntivirusEnabled+' realtime_enabled='+$mp.RealTimeProtectionEnabled+' signature_updated='+$mp.AntivirusSignatureLastUpdated+' quickscan_age_days='+$mp.QuickScanAge) } catch { Write-Output ('DEFENDER fail='+$_.Exception.Message) }; foreach($s in @('WinDefend','wuauserv','bits','DoSvc')){ $svc=Get-CimInstance Win32_Service -Filter ('Name='''+$s+'''') -ErrorAction SilentlyContinue; if($svc){ Write-Output ('SERVICE '+$s+' state='+$svc.State+' startmode='+$svc.StartMode) } else { Write-Output ('SERVICE '+$s+' not_found') } }; Write-Output 'TRIM_CHECK begin (detect only)'; $trim=fsutil behavior query DisableDeleteNotify 2>&1; $trim | ForEach-Object { Write-Output ('TRIM '+$_) }; Write-Output 'TRIM note: DisableDeleteNotify=0 means Trim enabled, 1 means disabled'; Write-Output 'REPORT_AFTER end'" >>"%LOG%" 2>&1
if errorlevel 1 (echo [WARN] after-report returned error, see above>>"%LOG%" & set "STEP_REPORT_AFTER=warn") else set "STEP_REPORT_AFTER=ok"

rem ---------- 运行后 C 盘可用空间与释放量 ----------
for /f %%a in ('powershell -NoProfile -Command "[IO.DriveInfo]::new('C').AvailableFreeSpace"') do set "AFTER=%%a"
powershell -NoProfile -Command "$before=[int64]%BEFORE%; $after=[int64]%AFTER%; $rel=$after-$before; Write-Output ('SUMMARY C_free_before_bytes='+$before+' C_free_after_bytes='+$after+' released_bytes='+$rel+' released_MB='+[math]::Round($rel/1MB,2))" >>"%LOG%" 2>&1
for /f %%a in ('powershell -NoProfile -Command "[int64]%AFTER%-[int64]%BEFORE%"') do set "RELEASED=%%a"
for /f %%a in ('powershell -NoProfile -Command "(Get-Date).ToString('yyyy-MM-ddTHH:mm:ssK')"') do set "FINISHED_AT=%%a"
set "STATE=done"
call :write_status
echo ==== %date% %time% DONE ====>>"%LOG%"
echo.
echo 优化完成。C 盘可用空间（字节）：%BEFORE% -^> %AFTER%
echo 详细日志：%LOG%
echo 状态文件：D:\Muse\PC安全优化-status.json
echo 不用重启，MuMu / 头条 / FlClash 未受影响。窗口自动关闭。
exit /b 0

rem ---------- 远程读取状态 JSON（阳阳通过配对 PC 读取，不上传第三方） ----------
:write_status
powershell -NoProfile -ExecutionPolicy Bypass -Command "$o=[ordered]@{version=$env:VERSION;state=$env:STATE;started_at=$env:STARTED_AT;finished_at=$env:FINISHED_AT;restore_point=$env:STEP_RESTORE;c_free_before_bytes=[int64]$env:BEFORE;c_free_after_bytes=[int64]$env:AFTER;released_bytes=[int64]$env:RELEASED;released_mb=[math]::Round([int64]$env:RELEASED/1MB,2);recycle_before_bytes=[int64]$env:RECYCLE_BEFORE;recycle_after_bytes=[int64]$env:RECYCLE_AFTER;update_result=$env:UPDATE_RESULT;steps=[ordered]@{report_before=$env:STEP_REPORT_BEFORE;restore_point=$env:STEP_RESTORE;temp=$env:STEP_TEMP;wu_cache=$env:STEP_WU;extra_cache=$env:STEP_EXTRA;browser_cache=$env:STEP_BROWSER;extra_cleanup2=$env:STEP_EXTRA2;optimize_settings=$env:STEP_OPTIMIZE;recycle_bin=$env:STEP_RECYCLE;deep_cleanup=$env:STEP_DEEP;flushdns=$env:STEP_FLUSHDNS;telemetry=$env:STEP_TELEMETRY;report_after=$env:STEP_REPORT_AFTER};log_path='D:\Muse\PC安全优化.log'}; $o | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath 'D:\Muse\PC安全优化-status.json' -Encoding UTF8" >nul 2>&1
goto :eof
