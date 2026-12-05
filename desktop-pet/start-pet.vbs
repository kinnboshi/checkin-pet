' Checkin pet launcher: starts the WPF pet without a console window.
' Clicking it again while a cat is already running only brings that cat forward.
Set fso = CreateObject("Scripting.FileSystemObject")
Set sh = CreateObject("WScript.Shell")
dir = fso.GetParentFolderName(WScript.ScriptFullName)
script = dir & "\pet-app.ps1"

Set svc = GetObject("winmgmts:\\.\root\cimv2")
Set procs = svc.ExecQuery("SELECT CommandLine FROM Win32_Process WHERE Name='powershell.exe'")
For Each p In procs
  If Not IsNull(p.CommandLine) Then
    If InStr(1, p.CommandLine, script, 1) > 0 Then
      sh.AppActivate p.ProcessId
      WScript.Quit 0
    End If
  End If
Next

sh.Run "powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & script & """", 0, False
