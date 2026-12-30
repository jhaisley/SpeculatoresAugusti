# Run xEdit minimized for the whole build and wait for it to exit (it exits by itself with -autoexit).
# Git Bash can't set a window style, so build.sh calls this. Usage:
#   powershell -NoProfile -File run_xedit.ps1 <xEditDir> <pluginsTxt> <logFile> <scriptName>
param([string]$Dir, [string]$Plugins, [string]$Log, [string]$Script)
$argList = @('-FNV', '-autoload', '-nobuildrefs', "-P:`"$Plugins`"", "-R:`"$Log`"", "-script:`"$Script`"", '-autoexit')
$p = Start-Process -FilePath (Join-Path $Dir 'xFOEdit.exe') -WorkingDirectory $Dir -ArgumentList $argList `
  -WindowStyle Minimized -PassThru
$p.WaitForExit()
exit $p.ExitCode
