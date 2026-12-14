import 'dart:io';

import 'github_updates.dart';
import 'local_rules.dart';
import 'mihomo.dart';

class WindowsUpdate {
  WindowsUpdate(this.github, this.storage);
  final GithubUpdates github;
  final Directory storage;

  static final isInstalled =
      Platform.isWindows &&
      File('${applicationDirectory.path}/vrout.installed').existsSync();

  static final _coreVersion = RegExp(r'\bv?(\d+\.\d+\.\d+)\b');
  static final _managedCore = RegExp(
    r'[\\/]core-(\d+\.\d+\.\d+-vrout\.\d+)[\\/]mihomo\.exe$',
    caseSensitive: false,
  );

  static Future<String?> versionOf(String executable) async {
    final result = await Process.run(executable, [
      '-v',
    ]).timeout(const Duration(seconds: 5));
    if (result.exitCode != 0) return null;
    final version = _coreVersion.firstMatch(result.stdout.toString())?[1];
    final managed = _managedCore.firstMatch(executable)?[1];
    return managed != null && managed.startsWith('$version-vrout.')
        ? managed
        : version;
  }

  Future<String> installCore(BinaryRelease release) async {
    final directory = Directory('${storage.path}/core-${release.version}');
    await directory.create(recursive: true);
    final temporary = await directory.createTemp('download-');
    try {
      final binary = File('${temporary.path}/mihomo.exe');
      await github.download(release, binary);
      if (await versionOf(binary.path) != release.version.split('-').first) {
        throw const FormatException('Версия mihomo не совпадает с релизом');
      }
      final installed = await binary.rename('${directory.path}/mihomo.exe');
      return isPortable
          ? 'updates/core-${release.version}/mihomo.exe'
          : installed.absolute.path;
    } finally {
      await temporary.delete(recursive: true);
    }
  }

  Future<void> installRules(BinaryRelease release, String dataDirectory) async {
    if (!LocalRule.releaseVersion.hasMatch(release.version)) {
      throw const FormatException('Некорректная версия списков правил');
    }
    final root = Directory('$dataDirectory/rules-packs');
    await root.create(recursive: true);
    final stage = await root.createTemp('download-');
    try {
      final archive = File('${stage.path}/vrout-rules.zip');
      await github.download(release, archive);
      final files = '${stage.path}/files';
      await _extract(archive, files);
      final unpacked = Directory('$files/local-rule-packs/Fixnet');
      await LocalRule.validatePack(unpacked.path);
      final installed = '${root.path}/${release.version}';
      if (!await Directory(installed).exists()) {
        await unpacked.rename(installed);
      } else {
        await LocalRule.validatePack(installed);
      }
      final version = File('${stage.path}/version');
      await version.writeAsString(release.version, flush: true);
      await version.rename('${root.path}/current');
    } finally {
      await stage.delete(recursive: true);
    }
  }

  Future<void> _extract(File archive, String destination) async {
    final result = await Process.run(
      _powerShell,
      [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        r"$ErrorActionPreference = 'Stop'; Add-Type -AssemblyName System.IO.Compression.FileSystem; [IO.Compression.ZipFile]::ExtractToDirectory($env:VROUT_UPDATE_ARCHIVE, $env:VROUT_UPDATE_FILES)",
      ],
      environment: {
        'VROUT_UPDATE_ARCHIVE': archive.path,
        'VROUT_UPDATE_FILES': destination,
      },
    ).timeout(const Duration(minutes: 2));
    if (result.exitCode != 0) {
      throw const FormatException('Не удалось распаковать обновление');
    }
  }

  Future<Directory> prepareApp(BinaryRelease release) async {
    await storage.create(recursive: true);
    final destination = applicationDirectory;
    if (!await File('${destination.path}/data/app.so').exists()) {
      throw const FormatException('Запустите релизную сборку vrout');
    }
    final stage = await (isInstalled ? storage : destination).createTemp(
      '.vrout-update-',
    );
    try {
      if (isInstalled) {
        await github.download(release, File('${stage.path}/setup.exe'));
        await File(
          '${stage.path}/install.ps1',
        ).writeAsString(_setupLauncher, flush: true);
        return stage;
      }
      final archive = File('${stage.path}/vrout.zip');
      await github.download(release, archive);
      await _extract(archive, '${stage.path}/files');
      await archive.delete();
      for (final path in [
        'vrout.exe',
        'flutter_windows.dll',
        'mihomo.exe',
        'data/app.so',
        'data/icudtl.dat',
      ]) {
        if (!await File('${stage.path}/files/$path').exists()) {
          throw const FormatException('В архиве не хватает файлов vrout');
        }
      }
      await File(
        '${stage.path}/install.ps1',
      ).writeAsString(_installer, flush: true);
      return stage;
    } catch (_) {
      await stage.delete(recursive: true);
      rethrow;
    }
  }

  Future<void> launchInstaller(
    Directory stage, {
    required bool reconnect,
  }) async {
    await Process.start(
      _powerShell,
      [
        '-NoProfile',
        '-NonInteractive',
        '-ExecutionPolicy',
        'Bypass',
        '-WindowStyle',
        'Hidden',
        '-File',
        '${stage.path}/install.ps1',
      ],
      environment: {
        'VROUT_UPDATE_PID': pid.toString(),
        'VROUT_UPDATE_DESTINATION': applicationDirectory.path,
        'VROUT_UPDATE_LOG': '${storage.path}/update-error.log',
        'VROUT_UPDATE_ARGS': reconnect ? '--connect-after-update' : '',
      },
      mode: ProcessStartMode.detached,
    );
  }

  static String get _powerShell =>
      '${Platform.environment['SystemRoot'] ?? r'C:\Windows'}'
      r'\System32\WindowsPowerShell\v1.0\powershell.exe';

  static const _setupLauncher = r'''
$ErrorActionPreference = 'Stop'
try {
  $previous = Get-Process -Id ([int]$env:VROUT_UPDATE_PID) -ErrorAction SilentlyContinue
  if ($previous -and -not $previous.WaitForExit(45000)) { throw 'vrout did not exit' }
  $arguments = @('/VROUTRECONNECT=0')
  if ($env:VROUT_UPDATE_ARGS) { $arguments = @('/VROUTRECONNECT=1') }
  $setup = Start-Process -FilePath (Join-Path $PSScriptRoot 'setup.exe') -ArgumentList $arguments -WorkingDirectory $env:TEMP -PassThru
  $setup.WaitForExit()
  if ($setup.ExitCode -ne 0) { throw "Setup exited with code $($setup.ExitCode)" }
} catch {
  $_.ToString() | Set-Content -LiteralPath $env:VROUT_UPDATE_LOG
  if (-not $previous -or $previous.HasExited) {
    $app = Join-Path $env:VROUT_UPDATE_DESTINATION 'vrout.exe'
    if ($env:VROUT_UPDATE_ARGS) {
      Start-Process -FilePath $app -ArgumentList $env:VROUT_UPDATE_ARGS
    } else {
      Start-Process -FilePath $app
    }
  }
} finally {
  Remove-Item -LiteralPath (Join-Path $PSScriptRoot 'setup.exe'), $PSCommandPath -ErrorAction SilentlyContinue
  try { [IO.Directory]::Delete($PSScriptRoot) } catch [IO.IOException] {}
}
''';

  static const _installer = r'''
$ErrorActionPreference = 'Stop'
$destination = $env:VROUT_UPDATE_DESTINATION
$log = $env:VROUT_UPDATE_LOG
$backup = Join-Path $destination ('.vrout-backup-' + [guid]::NewGuid().ToString('N'))
$placed = [System.Collections.Generic.List[string]]::new()
$saved = [System.Collections.Generic.List[string]]::new()
try {
  $previous = Get-Process -Id ([int]$env:VROUT_UPDATE_PID) -ErrorAction SilentlyContinue
  if ($previous -and -not $previous.WaitForExit(45000)) { throw 'vrout did not exit' }
  New-Item -ItemType Directory $backup | Out-Null
  foreach ($item in @('vrout.exe', 'flutter_windows.dll', 'mihomo.exe', 'data', 'licenses')) {
    $source = Join-Path (Join-Path $PSScriptRoot 'files') $item
    if (-not (Test-Path -LiteralPath $source)) { continue }
    $target = Join-Path $destination $item
    if (Test-Path -LiteralPath $target) {
      Move-Item -LiteralPath $target -Destination (Join-Path $backup $item)
      $saved.Add($item)
    }
    Move-Item -LiteralPath $source -Destination $target
    $placed.Add($item)
  }
  $start = @{
    FilePath = (Join-Path $destination 'vrout.exe')
    WorkingDirectory = $destination
    WindowStyle = 'Hidden'
    PassThru = $true
  }
  if ($env:VROUT_UPDATE_ARGS) { $start.ArgumentList = $env:VROUT_UPDATE_ARGS }
  $next = Start-Process @start
  if ($next.WaitForExit(1500) -and $next.ExitCode -ne 0) {
    throw "Updated vrout exited with code $($next.ExitCode)"
  }
} catch {
  $_.ToString() | Set-Content -LiteralPath $log
  if ($placed.Count -or $saved.Count) {
    foreach ($item in $placed) {
      $source = Join-Path $destination $item
      Move-Item -LiteralPath $source -Destination (Join-Path (Join-Path $PSScriptRoot 'files') $item)
    }
    foreach ($item in $saved) {
      Move-Item -LiteralPath (Join-Path $backup $item) -Destination (Join-Path $destination $item)
    }
    $start = @{
      FilePath = (Join-Path $destination 'vrout.exe')
      WorkingDirectory = $destination
      WindowStyle = 'Hidden'
    }
    if ($env:VROUT_UPDATE_ARGS) { $start.ArgumentList = $env:VROUT_UPDATE_ARGS }
    Start-Process @start
  }
}
''';
}
