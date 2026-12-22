' Runs sync_from_server.ps1 with no console window at all (window style 0), for the InstinctSync scheduled task.
Set sh = CreateObject("WScript.Shell")
sh.Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -File ""D:\robot paper\instinct_repro\server_setup\sync_from_server.ps1""", 0, True
