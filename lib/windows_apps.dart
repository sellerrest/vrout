import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

class WindowsApp {
  const WindowsApp(this.name, this.process, {this.icon});
  final String name, process;
  final Uint8List? icon;

  static final _executableName = RegExp(
    r'^[^,\x00-\x1f\\/:*?"<>|]+\.exe$',
    caseSensitive: false,
  );

  static bool validProcess(String text) =>
      _executableName.hasMatch(text.trim());
}

Future<List<WindowsApp>> scanWindowsApps() => Isolate.run(_scanWindowsApps);

Future<List<WindowsApp>> _scanWindowsApps() async {
  if (!Platform.isWindows) return [];
  final root = Platform.environment['SystemRoot'] ?? r'C:\Windows';
  final command = ByteData(_scan.length * 2);
  for (var index = 0; index < _scan.length; index++) {
    command.setUint16(index * 2, _scan.codeUnitAt(index), Endian.little);
  }
  final result = await Process.run(
    '$root/System32/WindowsPowerShell/v1.0/powershell.exe',
    [
      '-NoProfile',
      '-NonInteractive',
      '-EncodedCommand',
      base64Encode(command.buffer.asUint8List()),
    ],
    stdoutEncoding: utf8,
  ).timeout(const Duration(seconds: 30));
  if (result.exitCode != 0) {
    throw const FormatException(
      'Не удалось прочитать список приложений Windows.',
    );
  }
  final items = jsonDecode(result.stdout as String) as List;
  final apps = <String, WindowsApp>{};
  for (final item in items) {
    final name = (item['name'] as String).trim();
    final process = (item['process'] as String).trim();
    if (!WindowsApp.validProcess(process)) {
      continue;
    }
    apps.putIfAbsent(
      process.toLowerCase(),
      () => WindowsApp(
        name.isEmpty ? process : name,
        process,
        icon: switch (item['icon']) {
          final String png when png.isNotEmpty => base64Decode(png),
          _ => null,
        },
      ),
    );
  }
  return apps.values.toList()
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
}

const _scan = r'''
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$apps = [ordered]@{}
$canDraw = $true
try { Add-Type -AssemblyName System.Drawing } catch { $canDraw = $false }
function Read-AppIcon([string] $iconSource, [string] $executable) {
  if (-not $canDraw) { return }
  foreach ($candidate in @($iconSource, $executable)) {
    if (-not $candidate) { continue }
    $path = [Environment]::ExpandEnvironmentVariables($candidate.Trim())
    $path = ($path -replace ',\s*-?\d+\s*$', '').Trim('"')
    if (-not [IO.Path]::IsPathRooted($path) -or $path.StartsWith('\\') -or
        -not [IO.File]::Exists($path)) { continue }
    $icon = $null
    $image = $null
    $bitmap = $null
    $stream = $null
    try {
      switch ([IO.Path]::GetExtension($path).ToLowerInvariant()) {
        '.ico' {
          $icon = [Drawing.Icon]::new($path, 32, 32)
          $bitmap = $icon.ToBitmap()
        }
        '.png' {
          $image = [Drawing.Image]::FromFile($path)
          $bitmap = [Drawing.Bitmap]::new($image, 32, 32)
        }
        '.exe' {
          $icon = [Drawing.Icon]::ExtractAssociatedIcon($path)
          if ($icon) { $bitmap = $icon.ToBitmap() }
        }
      }
      if ($bitmap) {
        $stream = [IO.MemoryStream]::new()
        $bitmap.Save($stream, [Drawing.Imaging.ImageFormat]::Png)
        return [Convert]::ToBase64String($stream.ToArray())
      }
    } catch {
      # Some Windows packages prevent reading their resources.
    } finally {
      foreach ($object in @($stream, $bitmap, $image, $icon)) {
        if ($object) { $object.Dispose() }
      }
    }
  }
}
function Add-App([string] $name, [string] $path, [string] $iconSource = '') {
  if (-not $path) { return }
  $path = [Environment]::ExpandEnvironmentVariables($path.Trim())
  if ($path -match '^"([^"]+\.exe)"(?=\s|,|$)' -or
      $path -match '^(.+?\.exe)(?=\s|,|$)') {
    $path = $Matches[1]
  }
  try {
    if (-not [IO.Path]::IsPathRooted($path) -or $path.StartsWith('\\')) { return }
    $file = [IO.Path]::GetFileName($path)
    if ($file -notmatch '\.exe$' -or
        $file -match '^(unins.*|uninstall|update|updater|setup|rundll32|cmd|powershell|explorer|msiexec|UnityCrashHandler.*|CrashReportClient.*|vc_redist.*|DXSETUP)\.exe$' -or
        -not [IO.File]::Exists($path)) { return }
    if ($apps.Contains($file) -and $apps[$file].icon) { return }
    $png = Read-AppIcon $iconSource $path
    if ($apps.Contains($file)) {
      $apps[$file].icon = $png
      return
    }
    if (-not $name) {
      $name = [Diagnostics.FileVersionInfo]::GetVersionInfo($path).ProductName
    }
    $apps[$file] = @{name = if ($name) { $name } else { $file }; process = $file; icon = $png}
  } catch {}
}
function Read-VdfValue([string] $text, [string] $key) {
  $match = [regex]::Match($text, '(?im)^\s*"' + [regex]::Escape($key) + '"\s*"((?:\\.|[^"\\])*)"')
  if ($match.Success) {
    return $match.Groups[1].Value.Replace('\\', '\').Replace('\"', '"')
  }
}
function Add-SteamGames {
  $libraries = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
  $roots = @(
    (Get-ItemPropertyValue 'HKCU:\Software\Valve\Steam' -Name SteamPath -ErrorAction SilentlyContinue)
    (Get-ItemPropertyValue 'HKLM:\Software\WOW6432Node\Valve\Steam' -Name InstallPath -ErrorAction SilentlyContinue)
    (Get-ItemPropertyValue 'HKLM:\Software\Valve\Steam' -Name InstallPath -ErrorAction SilentlyContinue)
  )
  foreach ($root in $roots) {
    if (-not $root) { continue }
    try {
      $root = [IO.Path]::GetFullPath($root)
      if (-not $libraries.Add($root)) { continue }
      $list = Join-Path $root 'steamapps\libraryfolders.vdf'
      if (-not [IO.File]::Exists($list)) { continue }
      $vdf = Get-Content -LiteralPath $list -Raw
      foreach ($match in [regex]::Matches($vdf, '(?im)^\s*"path"\s*"((?:\\.|[^"\\])*)"')) {
        $path = $match.Groups[1].Value.Replace('\\', '\')
        if ([IO.Path]::IsPathRooted($path) -and -not $path.StartsWith('\\')) {
          [void]$libraries.Add([IO.Path]::GetFullPath($path))
        }
      }
    } catch {}
  }
  foreach ($library in $libraries) {
    $steamapps = Join-Path $library 'steamapps'
    Get-ChildItem -LiteralPath $steamapps -File -Filter 'appmanifest_*.acf' -ErrorAction SilentlyContinue |
      ForEach-Object {
        try {
          $manifest = Get-Content -LiteralPath $_.FullName -Raw
          $installDir = Read-VdfValue $manifest 'installdir'
          $name = Read-VdfValue $manifest 'name'
          if (-not $installDir -or $installDir -in @('.', '..') -or
              $installDir.IndexOfAny([IO.Path]::GetInvalidFileNameChars()) -ge 0) { return }
          $game = Join-Path (Join-Path $steamapps 'common') $installDir
          if (-not [IO.Directory]::Exists($game)) { return }
          if ($_.BaseName -eq 'appmanifest_730') {
            Add-App 'Counter-Strike 2' (Join-Path $game 'game\bin\win64\cs2.exe')
            return
          }
          foreach ($relative in @('.', 'bin', 'bin\win64', 'bin\x64', 'game\bin\win64', 'Binaries\Win64', 'x64', 'Win64')) {
            Get-ChildItem -LiteralPath (Join-Path $game $relative) -File -Filter '*.exe' -ErrorAction SilentlyContinue |
              ForEach-Object { Add-App $name $_.FullName }
          }
          Get-ChildItem -LiteralPath $game -Directory -ErrorAction SilentlyContinue |
            ForEach-Object {
              Get-ChildItem -LiteralPath (Join-Path $_.FullName 'Binaries\Win64') -File -Filter '*.exe' -ErrorAction SilentlyContinue |
                ForEach-Object { Add-App $name $_.FullName }
            }
        } catch {}
      }
  }
}
$shell = New-Object -ComObject WScript.Shell
foreach ($folder in @([Environment]::GetFolderPath('Programs'),
                      [Environment]::GetFolderPath('CommonPrograms'))) {
  if (-not $folder) { continue }
  Get-ChildItem -LiteralPath $folder -Filter '*.lnk' -Recurse -File -ErrorAction SilentlyContinue |
    ForEach-Object {
      try {
        $link = $shell.CreateShortcut($_.FullName)
        $target = [Environment]::ExpandEnvironmentVariables($link.TargetPath)
        if ($target -match '\\Update\.exe$' -and
            $link.Arguments -match '--processStart\s+"?([^"\s\\/]+\.exe)') {
          $process = $Matches[1]
          Get-ChildItem -LiteralPath ([IO.Path]::GetDirectoryName($target)) -Directory -Filter 'app-*' -ErrorAction SilentlyContinue |
            ForEach-Object {
              Add-App $_.Parent.Name (Join-Path $_.FullName $process) $link.IconLocation
            }
        } else {
          Add-App $_.BaseName $target $link.IconLocation
        }
      } catch {}
    }
}
foreach ($registry in @('HKCU:\Software', 'HKLM:\Software', 'HKLM:\Software\WOW6432Node')) {
  foreach ($kind in @('App Paths', 'Uninstall')) {
    Get-ChildItem -LiteralPath "$registry\Microsoft\Windows\CurrentVersion\$kind" -ErrorAction SilentlyContinue |
      ForEach-Object {
        try {
          if ($kind -eq 'App Paths') {
            Add-App '' ($_.GetValue(''))
          } elseif (-not $_.GetValue('SystemComponent')) {
            Add-App ($_.GetValue('DisplayName')) ($_.GetValue('DisplayIcon'))
          }
        } catch {}
      }
  }
}
Add-SteamGames
foreach ($folder in @($env:ProgramFiles, [Environment]::GetEnvironmentVariable('ProgramFiles(x86)'), $env:LOCALAPPDATA, (Join-Path $env:LOCALAPPDATA 'Programs'))) {
  if ($folder) { Add-App 'AnyDesk' (Join-Path $folder 'AnyDesk\AnyDesk.exe') }
}
foreach ($folder in @([Environment]::GetFolderPath('DesktopDirectory'), (Join-Path $env:USERPROFILE 'Downloads'))) {
  if (-not $folder) { continue }
  Get-ChildItem -LiteralPath $folder -File -Filter 'AnyDesk*.exe' -ErrorAction SilentlyContinue |
    ForEach-Object { Add-App '' $_.FullName }
}
Get-ChildItem 'HKLM:\SYSTEM\CurrentControlSet\Services' -ErrorAction SilentlyContinue |
  Where-Object PSChildName -Like 'AnyDesk*' |
  ForEach-Object { Add-App 'AnyDesk' ($_.GetValue('ImagePath')) }
Get-Process -ErrorAction SilentlyContinue | ForEach-Object {
  try {
    $path = $_.Path
    if ($path -and -not $path.StartsWith($env:SystemRoot + '\', [StringComparison]::OrdinalIgnoreCase)) {
      Add-App '' $path
    }
  } catch {}
}
if (Get-Command Get-AppxPackage -ErrorAction SilentlyContinue) {
  Get-AppxPackage -ErrorAction SilentlyContinue | ForEach-Object {
    try {
      if (-not $_.InstallLocation) { return }
      $package = $_
      $manifest = Get-AppxPackageManifest $package
      foreach ($app in $manifest.Package.Applications.Application) {
        if ($app.Executable -and $app.Executable -notmatch '(^[\\/]|:|(^|[\\/])\.\.([\\/]|$))') {
          $logo = $app.VisualElements.Square44x44Logo
          if ($logo -and $logo -notmatch '(^[\\/]|:|(^|[\\/])\.\.([\\/]|$))') {
            $logo = Join-Path $package.InstallLocation $logo
            if (-not [IO.File]::Exists($logo)) {
              $folder = [IO.Path]::GetDirectoryName($logo)
              $stem = [IO.Path]::GetFileNameWithoutExtension($logo)
              $variant = Get-ChildItem -LiteralPath $folder -Filter "$stem.*.png" -File -ErrorAction SilentlyContinue |
                Where-Object Name -Match 'targetsize-32|scale-100' | Select-Object -First 1
              if ($variant) { $logo = $variant.FullName }
            }
          }
          Add-App '' (Join-Path $package.InstallLocation $app.Executable) $logo
        }
      }
    } catch {}
  }
}
ConvertTo-Json -InputObject @($apps.Values) -Compress -Depth 3
''';
