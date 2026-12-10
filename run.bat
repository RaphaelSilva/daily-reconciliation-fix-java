@echo off
rem Runs the daily reconciliation, then the checker. Works from any folder.
cd /d "%~dp0"

echo === Reconciliation report ===
java Reconcile.java
if errorlevel 1 goto :end

echo.
echo === Check ===
java check/Check.java

:end
echo.
pause
