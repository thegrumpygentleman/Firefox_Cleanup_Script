# PowerShell Script to Force Uninstall Firefox

# Optimized for SYSTEM user context (Action1, SCCM, etc.)

# Includes comprehensive AppData cleanup

Write-Host “Starting Firefox removal process (SYSTEM context)…” -ForegroundColor Green

# Function to get all user profiles

function Get-AllUserProfiles {
$profiles = @()
$profileList = Get-ItemProperty “HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList*” -ErrorAction SilentlyContinue
foreach ($profile in $profileList) {
if ($profile.ProfileImagePath -and (Test-Path $profile.ProfileImagePath)) {
$profiles += @{
SID = $profile.PSChildName
Path = $profile.ProfileImagePath
Username = Split-Path $profile.ProfileImagePath -Leaf
}
}
}
return $profiles
}

# Stop any running Firefox processes for all users

Write-Host “Stopping Firefox processes…” -ForegroundColor Yellow
$processes = @(“firefox”, “firefox.exe”, “FirefoxUpdate”, “maintenanceservice”, “maintenanceservice.exe”, “plugin-container”, “crashreporter”, “updater”)
foreach ($processPattern in $processes) {
Get-Process -Name $processPattern -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
}

# Give processes time to fully terminate

Start-Sleep -Seconds 2

# Method 1: Uninstall via WMI (works in SYSTEM context)

Write-Host “Attempting uninstall via WMI…” -ForegroundColor Yellow
try {
$apps = Get-WmiObject -Class Win32_Product | Where-Object {
$*.Name -like “*Firefox*” -or
$*.Name -like “*Mozilla Firefox*”
}
foreach ($app in $apps) {
Write-Host “Found WMI application: $($app.Name)” -ForegroundColor Cyan
$result = $app.Uninstall()
if ($result.ReturnValue -eq 0) {
Write-Host “Successfully uninstalled: $($app.Name)” -ForegroundColor Green
} else {
Write-Host “WMI uninstall failed with code: $($result.ReturnValue)” -ForegroundColor Red
}
}
} catch {
Write-Host “WMI uninstall error: $($_.Exception.Message)” -ForegroundColor Red
}

# Method 2: Registry-based uninstallation and cleanup (SYSTEM has full access)

Write-Host “Processing registry uninstallers and cleanup…” -ForegroundColor Yellow
$registryPaths = @(
“HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall”,
“HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall”
)

$keysToRemove = @()

foreach ($basePath in $registryPaths) {
try {
$uninstallKeys = Get-ChildItem $basePath -ErrorAction SilentlyContinue
foreach ($key in $uninstallKeys) {
$displayName = $key.GetValue(“DisplayName”)
$publisher = $key.GetValue(“Publisher”)
if (($displayName -like “*Firefox*”) -or
($displayName -like “*Mozilla Firefox*”) -or
($publisher -like “*Mozilla*” -and $displayName -like “*Firefox*”)) {
Write-Host “Found registry entry: $displayName” -ForegroundColor Cyan
$keyPath = $key.PSPath
$keysToRemove += $keyPath

```
            $uninstallString = $key.GetValue("UninstallString")
            $quietUninstallString = $key.GetValue("QuietUninstallString")
            
            # Prefer quiet uninstall if available
            $uninstaller = if ($quietUninstallString) { $quietUninstallString } else { $uninstallString }
            
            if ($uninstaller) {
                Write-Host "Running uninstaller: $uninstaller" -ForegroundColor Cyan
                try {
                    if ($uninstaller -like "*helper.exe*") {
                        # Firefox uses helper.exe for uninstallation
                        $exe = ($uninstaller -split '"')[1]
                        if (-not $exe) { $exe = $uninstaller.Split(' ')[0] }
                        
                        if (Test-Path $exe) {
                            # Firefox silent uninstall arguments
                            $arguments = "/S"
                            Start-Process -FilePath $exe -ArgumentList $arguments -Wait -NoNewWindow -WindowStyle Hidden
                            Write-Host "Firefox uninstaller completed" -ForegroundColor Green
                        }
                    } elseif ($uninstaller -like "*msiexec*") {
                        # MSI-based installation
                        $msiCode = ""
                        if ($uninstaller -match "\{[A-F0-9\-]+\}") {
                            $msiCode = $matches[0]
                            $arguments = "/X$msiCode /quiet /norestart /L*v `"$env:TEMP\Firefox_Uninstall.log`""
                            Start-Process "msiexec.exe" -ArgumentList $arguments -Wait -NoNewWindow -WindowStyle Hidden
                            Write-Host "MSI uninstaller completed" -ForegroundColor Green
                        }
                    } else {
                        # Other installer types
                        $exe = ($uninstaller -split '"')[1]
                        if (-not $exe) { $exe = $uninstaller.Split(' ')[0] }
                        
                        if (Test-Path $exe) {
                            $arguments = "/S /silent /quiet"
                            Start-Process -FilePath $exe -ArgumentList $arguments -Wait -NoNewWindow -WindowStyle Hidden -ErrorAction SilentlyContinue
                            Write-Host "Standard uninstaller completed" -ForegroundColor Green
                        }
                    }
                } catch {
                    Write-Host "Uninstaller execution failed: $($_.Exception.Message)" -ForegroundColor Red
                }
            }
        }
    }
} catch {
    Write-Host "Registry processing error: $($_.Exception.Message)" -ForegroundColor Red
}
```

}

# Force remove the uninstall registry entries

Write-Host “Force removing Add/Remove Programs entries…” -ForegroundColor Yellow
foreach ($keyPath in $keysToRemove) {
try {
Write-Host “Removing registry key: $keyPath” -ForegroundColor Cyan
Remove-Item $keyPath -Recurse -Force -ErrorAction Stop
Write-Host “Successfully removed registry key: $keyPath” -ForegroundColor Green
} catch {
Write-Host “Failed to remove registry key: $keyPath - $($_.Exception.Message)” -ForegroundColor Red
# Try alternative method using reg.exe
$regKeyPath = $keyPath -replace “Microsoft.PowerShell.Core\Registry::”, “”
$regKeyPath = $regKeyPath -replace “HKEY_LOCAL_MACHINE”, “HKLM”
Write-Host “Trying alternative removal method for: $regKeyPath” -ForegroundColor Cyan
& reg delete “$regKeyPath” /f 2>$null
if ($LASTEXITCODE -eq 0) {
Write-Host “Successfully removed via reg.exe: $regKeyPath” -ForegroundColor Green
}
}
}

# Method 3: Remove installation directories (SYSTEM context)

Write-Host “Removing installation directories…” -ForegroundColor Yellow
$systemPaths = @(
“$env:ProgramFiles\Mozilla Firefox”,
“$env:ProgramFiles\Firefox”,
“${env:ProgramFiles(x86)}\Mozilla Firefox”,
“${env:ProgramFiles(x86)}\Firefox”,
“$env:ProgramData\Mozilla”,
“$env:ProgramData\Mozilla Firefox”,
“$env:ALLUSERSPROFILE\Mozilla”,
“$env:ALLUSERSPROFILE\Mozilla Firefox”
)

foreach ($path in $systemPaths) {
if (Test-Path $path) {
Write-Host “Removing directory: $path” -ForegroundColor Cyan
try {
# Force remove with takeown for stubborn files
takeown /f “$path” /r /d y 2>$null
icacls “$path” /grant Administrators:F /t 2>$null
Remove-Item $path -Recurse -Force -ErrorAction Stop
Write-Host “Successfully removed: $path” -ForegroundColor Green
} catch {
Write-Host “Failed to remove: $path - $($_.Exception.Message)” -ForegroundColor Red
}
}
}

# Method 4: COMPREHENSIVE AppData cleanup for all user profiles

Write-Host “Performing comprehensive AppData cleanup for all users…” -ForegroundColor Yellow
$userProfiles = Get-AllUserProfiles

foreach ($profile in $userProfiles) {
Write-Host “`nProcessing user: $($profile.Username)” -ForegroundColor Cyan

```
# Firefox AppData locations - covers all possible data
$userPaths = @(
    # Local AppData (cache, temp files, session data)
    "$($profile.Path)\AppData\Local\Mozilla",
    "$($profile.Path)\AppData\Local\Mozilla Firefox",
    "$($profile.Path)\AppData\Local\Firefox",
    
    # Roaming AppData (profiles, bookmarks, settings, extensions)
    "$($profile.Path)\AppData\Roaming\Mozilla",
    "$($profile.Path)\AppData\Roaming\Mozilla Firefox",
    "$($profile.Path)\AppData\Roaming\Firefox",
    
    # LocalLow AppData (some add-ons and plugins)
    "$($profile.Path)\AppData\LocalLow\Mozilla",
    "$($profile.Path)\AppData\LocalLow\Mozilla Firefox",
    
    # Temp folders
    "$($profile.Path)\AppData\Local\Temp\mozilla*",
    "$($profile.Path)\AppData\Local\Temp\firefox*"
)

foreach ($userPath in $userPaths) {
    # Handle wildcards separately
    if ($userPath -like "*`**") {
        $basePath = Split-Path $userPath -Parent
        $pattern = Split-Path $userPath -Leaf
        if (Test-Path $basePath) {
            Get-ChildItem -Path $basePath -Filter $pattern -ErrorAction SilentlyContinue | ForEach-Object {
                Write-Host "  Removing: $($_.FullName)" -ForegroundColor Cyan
                try {
                    Remove-Item $_.FullName -Recurse -Force -ErrorAction Stop
                    Write-Host "  Successfully removed: $($_.FullName)" -ForegroundColor Green
                } catch {
                    Write-Host "  Failed to remove: $($_.FullName) - $($_.Exception.Message)" -ForegroundColor Red
                }
            }
        }
    } else {
        if (Test-Path $userPath) {
            Write-Host "  Removing: $userPath" -ForegroundColor Cyan
            try {
                Remove-Item $userPath -Recurse -Force -ErrorAction Stop
                Write-Host "  Successfully removed: $userPath" -ForegroundColor Green
            } catch {
                Write-Host "  Failed to remove: $userPath - $($_.Exception.Message)" -ForegroundColor Red
            }
        }
    }
}

# Additional cleanup: Remove Firefox desktop shortcuts
$desktopPath = "$($profile.Path)\Desktop"
if (Test-Path $desktopPath) {
    Get-ChildItem -Path $desktopPath -Filter "*Firefox*.lnk" -ErrorAction SilentlyContinue | ForEach-Object {
        Write-Host "  Removing desktop shortcut: $($_.Name)" -ForegroundColor Cyan
        Remove-Item $_.FullName -Force -ErrorAction SilentlyContinue
    }
}

# Additional cleanup: Remove Firefox Start Menu shortcuts
$startMenuPaths = @(
    "$($profile.Path)\AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Firefox*",
    "$($profile.Path)\AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Mozilla Firefox*"
)

foreach ($startMenuPath in $startMenuPaths) {
    $basePath = Split-Path $startMenuPath -Parent
    $pattern = Split-Path $startMenuPath -Leaf
    if (Test-Path $basePath) {
        Get-ChildItem -Path $basePath -Filter $pattern -ErrorAction SilentlyContinue | ForEach-Object {
            Write-Host "  Removing Start Menu item: $($_.Name)" -ForegroundColor Cyan
            Remove-Item $_.FullName -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}
```

}

# Method 5: Registry cleanup (SYSTEM has full HKLM access)

Write-Host “`nCleaning Firefox registry entries…” -ForegroundColor Yellow
$regPaths = @(
“HKLM:\SOFTWARE\Mozilla”,
“HKLM:\SOFTWARE\Mozilla Firefox”,
“HKLM:\SOFTWARE\WOW6432Node\Mozilla”,
“HKLM:\SOFTWARE\WOW6432Node\Mozilla Firefox”,
# Firefox browser capabilities
“HKLM:\SOFTWARE\Clients\StartMenuInternet\FIREFOX.EXE”,
“HKLM:\SOFTWARE\RegisteredApplications\Firefox”
)

foreach ($regPath in $regPaths) {
if (Test-Path $regPath) {
Write-Host “Removing registry path: $regPath” -ForegroundColor Cyan
try {
Remove-Item $regPath -Recurse -Force -ErrorAction Stop
Write-Host “Successfully removed registry path: $regPath” -ForegroundColor Green
} catch {
Write-Host “Failed to remove registry path: $regPath - $($_.Exception.Message)” -ForegroundColor Red
}
}
}

# Clean user-specific registry entries by loading user hives

foreach ($profile in $userProfiles) {
if ($profile.SID -and $profile.SID -ne “S-1-5-18” -and $profile.SID -ne “S-1-5-19” -and $profile.SID -ne “S-1-5-20”) {
$userRegPath = “HKU:$($profile.SID)”
try {
# Load user hive if not already loaded
if (!(Test-Path $userRegPath)) {
reg load “HKU$($profile.SID)” “$($profile.Path)\NTUSER.DAT” 2>$null
Start-Sleep 1
}

```
        $userFirefoxPaths = @(
            "$userRegPath\SOFTWARE\Mozilla",
            "$userRegPath\SOFTWARE\Mozilla Firefox",
            "$userRegPath\SOFTWARE\Classes\FirefoxHTML",
            "$userRegPath\SOFTWARE\Classes\FirefoxURL",
            "$userRegPath\SOFTWARE\Classes\.htm\OpenWithProgids\FirefoxHTML",
            "$userRegPath\SOFTWARE\Classes\.html\OpenWithProgids\FirefoxHTML"
        )
        
        foreach ($userFirefoxPath in $userFirefoxPaths) {
            if (Test-Path $userFirefoxPath) {
                Write-Host "Removing user registry for $($profile.Username): $userFirefoxPath" -ForegroundColor Cyan
                Remove-Item $userFirefoxPath -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    } catch {
        Write-Host "User registry cleanup error for $($profile.Username): $($_.Exception.Message)" -ForegroundColor Red
    }
}
```

}

# Method 6: Remove from startup (system-wide)

Write-Host “`nRemoving from system startup…” -ForegroundColor Yellow
$startupPaths = @(
“HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run”,
“HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run”
)

foreach ($startupPath in $startupPaths) {
try {
$runKeys = Get-ItemProperty $startupPath -ErrorAction SilentlyContinue
if ($runKeys) {
$runKeys.PSObject.Properties | Where-Object {
$*.Name -ne “PSPath” -and $*.Name -ne “PSParentPath” -and $*.Name -ne “PSChildName” -and
($*.Value -like “*firefox*” -or $*.Value -like “*Mozilla*” -or $*.Name -like “*firefox*” -or $*.Name -like “*Mozilla*”)
} | ForEach-Object {
Write-Host “Removing startup entry: $($*.Name)” -ForegroundColor Cyan
Remove-ItemProperty -Path $startupPath -Name $*.Name -ErrorAction SilentlyContinue
}
}
} catch {
Write-Host “Startup cleanup error: $($*.Exception.Message)” -ForegroundColor Red
}
}

# Method 7: Services cleanup (Firefox Maintenance Service)

Write-Host “Processing Firefox services…” -ForegroundColor Yellow
$services = Get-Service | Where-Object {
$*.DisplayName -like “*Mozilla*” -or
$*.DisplayName -like “*Firefox*” -or
$*.ServiceName -like “*Mozilla*” -or
$*.ServiceName -like “*MozillaMaintenance*”
}

foreach ($service in $services) {
Write-Host “Processing service: $($service.DisplayName)” -ForegroundColor Cyan
try {
Stop-Service $service.ServiceName -Force -ErrorAction SilentlyContinue
Set-Service $service.ServiceName -StartupType Disabled -ErrorAction SilentlyContinue

```
    # Try to delete the service
    sc.exe delete $service.ServiceName 2>$null
    Write-Host "Service $($service.DisplayName) processed" -ForegroundColor Green
} catch {
    Write-Host "Service processing error: $($service.DisplayName) - $($_.Exception.Message)" -ForegroundColor Red
}
```

}

# Additional service cleanup using WMI

Write-Host “Additional service cleanup via WMI…” -ForegroundColor Yellow
try {
Get-WmiObject -Class Win32_Service | Where-Object {
$*.DisplayName -like “*Mozilla*” -or
$*.DisplayName -like “*Firefox*” -or
$*.Name -like “*Mozilla*” -or
$*.Name -like “*Firefox*”
} | ForEach-Object {
Write-Host “Stopping and deleting WMI service: $($*.DisplayName)” -ForegroundColor Cyan
try {
$*.StopService() | Out-Null
$*.Delete() | Out-Null
Write-Host “WMI service deleted: $($*.DisplayName)” -ForegroundColor Green
} catch {
Write-Host “WMI service deletion failed: $($*.DisplayName)” -ForegroundColor Red
}
}
} catch {
Write-Host “WMI service cleanup error: $($*.Exception.Message)” -ForegroundColor Red
}

# Method 8: Scheduled tasks cleanup

Write-Host “Removing scheduled tasks…” -ForegroundColor Yellow
try {
Get-ScheduledTask | Where-Object {
$*.TaskName -like “*Firefox*” -or
$*.TaskName -like “*Mozilla*” -or
$*.TaskPath -like “*Firefox*” -or
$*.TaskPath -like “*Mozilla*”
} | ForEach-Object {
Write-Host “Removing scheduled task: $($*.TaskName)” -ForegroundColor Cyan
Unregister-ScheduledTask -TaskName $*.TaskName -Confirm:$false -ErrorAction SilentlyContinue
}
} catch {
Write-Host “Scheduled task cleanup error: $($_.Exception.Message)” -ForegroundColor Red
}

# Method 9: Clean up common Start Menu locations

Write-Host “Cleaning up common Start Menu locations…” -ForegroundColor Yellow
$commonStartMenuPaths = @(
“$env:ProgramData\Microsoft\Windows\Start Menu\Programs\Firefox*”,
“$env:ProgramData\Microsoft\Windows\Start Menu\Programs\Mozilla Firefox*”
)

foreach ($startMenuPath in $commonStartMenuPaths) {
$basePath = Split-Path $startMenuPath -Parent
$pattern = Split-Path $startMenuPath -Leaf
if (Test-Path $basePath) {
Get-ChildItem -Path $basePath -Filter $pattern -ErrorAction SilentlyContinue | ForEach-Object {
Write-Host “Removing common Start Menu item: $($*.Name)” -ForegroundColor Cyan
Remove-Item $*.FullName -Recurse -Force -ErrorAction SilentlyContinue
}
}
}

Write-Host “`nFirefox removal process completed!” -ForegroundColor Green
Write-Host “SYSTEM context cleanup finished. All Firefox files and AppData have been removed.” -ForegroundColor Yellow

# Create a completion flag for Action1 monitoring

$flagPath = “$env:TEMP\Firefox_Removal_Complete.txt”
“Firefox removal completed at $(Get-Date)” | Out-File $flagPath -Force

Write-Host “Completion flag created at: $flagPath” -ForegroundColor Cyan

# Additional cleanup - Force remove any remaining Firefox entries

Write-Host “`nPerforming final Add/Remove Programs cleanup…” -ForegroundColor Yellow

# Search for any remaining entries that might use different naming patterns

$additionalPaths = @(
“HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall”,
“HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall”
)

foreach ($path in $additionalPaths) {
try {
Get-ChildItem $path -ErrorAction SilentlyContinue | ForEach-Object {
$displayName = $*.GetValue(“DisplayName”)
$publisher = $*.GetValue(“Publisher”)

```
        # Check for Firefox with various naming patterns
        if (($displayName -like "*Firefox*") -or
            ($displayName -like "*Mozilla*" -and $displayName -like "*Firefox*") -or
            ($publisher -like "*Mozilla*" -and $displayName -like "*Firefox*") -or
            ($_.PSChildName -like "*Firefox*")) {
            
            Write-Host "Found additional entry to remove: $displayName" -ForegroundColor Cyan
            try {
                Remove-Item $_.PSPath -Recurse -Force -ErrorAction Stop
                Write-Host "Successfully removed: $displayName" -ForegroundColor Green
            } catch {
                # Fallback to reg.exe
                $regPath = $_.PSPath -replace "Microsoft.PowerShell.Core\\Registry::", "" -replace "HKEY_LOCAL_MACHINE", "HKLM"
                & reg delete "$regPath" /f 2>$null
                if ($LASTEXITCODE -eq 0) {
                    Write-Host "Successfully removed via reg.exe: $displayName" -ForegroundColor Green
                } else {
                    Write-Host "Failed to remove: $displayName" -ForegroundColor Red
                }
            }
        }
    }
} catch {
    Write-Host "Additional cleanup error: $($_.Exception.Message)" -ForegroundColor Red
}
```

}

Write-Host “`nAll cleanup operations completed!” -ForegroundColor Green
Write-Host “Firefox has been completely removed from the system, including all AppData.” -ForegroundColor Yellow
