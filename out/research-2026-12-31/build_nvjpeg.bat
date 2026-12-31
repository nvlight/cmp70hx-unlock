@echo off
call "C:\Program Files\Microsoft Visual Studio\18\Community\VC\Auxiliary\Build\vcvars64.bat" >nul
cd /d C:\Temp\70hx-work
"C:\Program Files\NVIDIA GPU Computing Toolkit\CUDA\v13.3\bin\nvcc.exe" -O2 -arch=sm_86 -o nvjpeg_probe.exe nvjpeg_probe.cpp -lnvjpeg
echo NVCC_RC=%ERRORLEVEL%
