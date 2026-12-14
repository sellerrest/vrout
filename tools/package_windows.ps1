param(
  [Parameter(Mandatory)] [string] $Bundle,
  [Parameter(Mandatory)] [string] $InnoCompiler,
  [string] $Output = 'build/dist'
)

$ErrorActionPreference = 'Stop'
$bundlePath = (Resolve-Path -LiteralPath $Bundle).Path
$compilerPath = (Resolve-Path -LiteralPath $InnoCompiler).Path
$installer = Join-Path $PSScriptRoot '../windows/installer/vrout.iss'
$versionFile = Join-Path $PSScriptRoot '../pubspec.yaml'
$version = [regex]::Match((Get-Content -LiteralPath $versionFile -Raw), '(?m)^version: (\d+\.\d+\.\d+)').Groups[1].Value
if (!$version) { throw 'No release version in pubspec.yaml' }

$payload = @('vrout.exe', 'mihomo.exe', 'flutter_windows.dll', 'data', 'licenses')
foreach ($file in $payload + @('data/app.so', 'data/icudtl.dat')) {
  if (!(Test-Path -LiteralPath (Join-Path $bundlePath $file))) { throw "Missing $file" }
}
$binary = Get-Item -LiteralPath (Join-Path $bundlePath 'vrout.exe')
if (($binary.VersionInfo.ProductVersion -split '\+')[0] -ne $version) {
  throw "vrout.exe version does not match $version"
}

$outputPath = (New-Item -ItemType Directory -Force -Path $Output).FullName
$portableMarker = Join-Path $outputPath 'vrout.portable'
$zip = Join-Path $outputPath "vrout-$version-windows-x64.zip"
New-Item -ItemType File -Path $portableMarker -ErrorAction Stop | Out-Null
try {
  $files = @($payload | ForEach-Object { Join-Path $bundlePath $_ }) + $portableMarker
  Compress-Archive -LiteralPath $files -DestinationPath $zip -CompressionLevel Optimal -Force
} finally {
  Remove-Item -LiteralPath $portableMarker
}

& $compilerPath "/DBuildVersion=$version" "/DBundleDir=$bundlePath" "/O$outputPath" $installer
if ($LASTEXITCODE -ne 0) { throw "ISCC exited with code $LASTEXITCODE" }
