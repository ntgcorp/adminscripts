@ECHO OFF
REM Get the base name of this batch file (without extension)
for %%F in ("%0") do set PYSCRIPT=%%~nF.py
REM Show the command with all parameters
ECHO x pyn "%PYSCRIPT%" %*
REM Execute passing all parameters
x pyn.cmd "%PYSCRIPT%" %*