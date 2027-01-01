@echo off
rem Separate launcher for the registry VBIOS override (see docs\VBIOS-OVERRIDE.md).
rem Default: +350 MHz (1890 MHz). Extra arguments are passed through, e.g.:
rem   apply-vbios-override.cmd -Offset 300
rem   apply-vbios-override.cmd -Unload
rem   apply-vbios-override.cmd -DryRun
powershell -ExecutionPolicy Bypass -File "%~dp0install-vbios-override.ps1" %*
pause
