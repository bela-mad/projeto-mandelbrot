@echo off
setlocal
cd /d "%~dp0"
if not exist "mandelbrot_cuda.exe" (
  echo Coloque este arquivo ao lado de mandelbrot_cuda.exe.
  exit /b 1
)
set "dest=coleta_final_%RANDOM%_%RANDOM%"
mkdir "%dest%" || exit /b 1
powershell -NoProfile -Command "Get-CimInstance Win32_Processor | Select-Object Name,NumberOfCores,NumberOfLogicalProcessors; Get-CimInstance Win32_ComputerSystem | Select-Object @{Name='RAM_GiB';Expression={[math]::Round($_.TotalPhysicalMemory/1GB,1)}} | Format-List; Get-CimInstance Win32_OperatingSystem | Select-Object Caption,Version,BuildNumber | Format-List" > "%dest%\ambiente.txt" 2>&1
nvidia-smi --query-gpu=name,driver_version,memory.total --format=csv >> "%dest%\ambiente.txt" 2>&1
nvcc --version >> "%dest%\ambiente.txt" 2>&1
gcc --version >> "%dest%\ambiente.txt" 2>&1
cl >> "%dest%\ambiente.txt" 2>&1
call :medir 8192 544
if errorlevel 1 goto falha
call :medir 16384 2176
if errorlevel 1 goto falha
echo Concluido. Resultados em %dest%.
exit /b 0
:medir
echo Executando %1 x %1 com %2 blocos. Aguarde as cinco repeticoes.
mandelbrot_cuda.exe %1 %1 8 8 5 --cena vista --blocos %2 --verificar --sem-saida --csv "%dest%\escala_%1_b%2.csv" > "%dest%\escala_%1_b%2.log" 2>&1
if errorlevel 1 exit /b 1
type "%dest%\escala_%1_b%2.log"
exit /b 0
:falha
echo A execucao parou. Log do erro em %dest%.
exit /b 1
