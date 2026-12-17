$ErrorActionPreference = 'Stop'

$rootFolder = $env:EXTENSION_ROOT
$outputPath = $env:OUTPUT_PATH
$publisherId = $env:PUBLISHER_ID
$extensionId = $env:EXTENSION_ID
$versionMatch = [regex]::Match($env:EXTENSION_VERSION, '\d+\.\d+\.\d+(?:\.\d+)?')

if ([string]::IsNullOrWhiteSpace($rootFolder) -or -not (Test-Path -LiteralPath $rootFolder -PathType Container)) {
    throw "Extension root does not exist: $rootFolder"
}
if ([string]::IsNullOrWhiteSpace($outputPath)) {
    throw 'The output path is required.'
}
if ([string]::IsNullOrWhiteSpace($publisherId) -or [string]::IsNullOrWhiteSpace($extensionId)) {
    throw 'Publisher ID and extension ID are required.'
}
if (-not $versionMatch.Success) {
    throw "Extension version must contain a version in the form ##.##.##(.##): $($env:EXTENSION_VERSION)"
}

$extensionVersion = $versionMatch.Value
$versionParts = $extensionVersion.Split('.')
$extensionManifestPath = Join-Path $rootFolder 'vss-extension.json'
if (-not (Test-Path -LiteralPath $extensionManifestPath -PathType Leaf)) {
    throw "Extension manifest does not exist: $extensionManifestPath"
}

if ($env:UPDATE_TASKS_VERSION -eq 'true') {
    $extensionManifest = Get-Content -LiteralPath $extensionManifestPath -Raw | ConvertFrom-Json
    foreach ($contribution in $extensionManifest.contributions) {
        if ($contribution.type -ne 'ms.vss-distributed-task.task' -or
            [string]::IsNullOrWhiteSpace($contribution.properties.name)) {
            continue
        }

        $taskRoot = Join-Path $rootFolder $contribution.properties.name
        if (-not (Test-Path -LiteralPath $taskRoot -PathType Container)) {
            continue
        }

        $taskDirectories = @(Get-ChildItem -LiteralPath $taskRoot -Directory)
        if (Test-Path -LiteralPath (Join-Path $taskRoot 'task.json') -PathType Leaf) {
            $taskDirectories = @((Get-Item -LiteralPath $taskRoot))
        }

        foreach ($taskDirectory in $taskDirectories) {
            foreach ($manifestName in @('task.json', 'task.loc.json')) {
                $taskManifestPath = Join-Path $taskDirectory.FullName $manifestName
                if (-not (Test-Path -LiteralPath $taskManifestPath -PathType Leaf)) {
                    continue
                }

                $taskManifest = Get-Content -LiteralPath $taskManifestPath -Raw | ConvertFrom-Json -AsHashtable
                if ($null -eq $taskManifest.version -or $taskManifest.version -isnot [System.Collections.IDictionary]) {
                    $taskManifest.version = [ordered]@{}
                }
                $taskManifest.version.Major = $versionParts[0]
                $taskManifest.version.Minor = $versionParts[1]
                $taskManifest.version.Patch = $versionParts[2]
                $taskManifest | ConvertTo-Json -Depth 100 |
                    Set-Content -LiteralPath $taskManifestPath -Encoding utf8NoBOM
            }
        }
    }
}

$overridePath = Join-Path $env:AGENT_TEMPDIRECTORY "$([guid]::NewGuid().ToString()).json"
$overrides = @{
    version = $extensionVersion
    public = ($env:EXTENSION_VISIBILITY -eq 'public')
}
$overrides | ConvertTo-Json -Compress | Set-Content -LiteralPath $overridePath -Encoding utf8NoBOM

npm install --global tfx-cli
if ($LASTEXITCODE -ne 0) {
    throw "Installing tfx-cli failed with exit code $LASTEXITCODE."
}

$token = az account get-access-token --resource '499b84ac-1321-427f-aa17-267ca6975798' --query accessToken --output tsv
if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($token)) {
    throw 'Unable to get an Azure DevOps access token from the service connection.'
}
Write-Host "##vso[task.setsecret]$token"

tfx extension publish `
    --root $rootFolder `
    --publisher $publisherId `
    --extension-id $extensionId `
    --output-path $outputPath `
    --overrides-file $overridePath `
    --service-url 'https://marketplace.visualstudio.com' `
    --auth-type pat `
    --token $token
if ($LASTEXITCODE -ne 0) {
    throw "tfx extension publish failed with exit code $LASTEXITCODE."
}

if (Test-Path -LiteralPath $outputPath -PathType Leaf) {
    $publishedVsix = $outputPath
}
else {
    $publishedVsix = Join-Path $outputPath "$publisherId.$extensionId-$extensionVersion.vsix"
}
if (-not (Test-Path -LiteralPath $publishedVsix -PathType Leaf)) {
    throw "The published VSIX was not found at the expected output path: $publishedVsix"
}

Write-Host "##vso[task.setvariable variable=Extension.OutputPath]$publishedVsix"
