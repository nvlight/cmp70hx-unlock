@echo off
call "C:\Program Files\Microsoft Visual Studio\18\Community\VC\Auxiliary\Build\vcvars64.bat" >nul
cd /d C:\Temp\70hx-work
cl /nologo /EHsc /O2 /std:c++17 stage1_d3d.cpp /Fe:stage1_d3d.exe /link d3d11.lib d3d12.lib dxgi.lib
echo CL_RC=%ERRORLEVEL%
