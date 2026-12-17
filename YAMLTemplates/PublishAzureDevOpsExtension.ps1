$ErrorActionPreference = 'Stop'

$sourceVsix = $env:PUBLISH_VSIX
if ([string]::IsNullOrWhiteSpace($sourceVsix) -or -not (Test-Path -LiteralPath $sourceVsix -PathType Leaf)) {
    throw "VSIX file does not exist: $sourceVsix"
}

$visibility = $env:EXTENSION_VISIBILITY
$allowedVisibility = @('', 'default', 'private', 'privatepreview', 'publicpreview', 'public')
if ($visibility -notin $allowedVisibility) {
    throw "Unsupported extension visibility: $visibility"
}

$publishVsix = Join-Path $env:AGENT_TEMPDIRECTORY "$([guid]::NewGuid().ToString()).vsix"
Copy-Item -LiteralPath $sourceVsix -Destination $publishVsix

Add-Type -AssemblyName System.IO.Compression.FileSystem
$archive = [System.IO.Compression.ZipFile]::Open($publishVsix, [System.IO.Compression.ZipArchiveMode]::Update)
try {
    $manifestEntry = $archive.GetEntry('extension.vsixmanifest')
    if ($null -eq $manifestEntry) {
        throw 'The VSIX does not contain extension.vsixmanifest.'
    }

    $manifestStream = $manifestEntry.Open()
    try {
        $manifest = [System.Xml.XmlDocument]::new()
        $manifest.PreserveWhitespace = $true
        $manifest.Load($manifestStream)
    }
    finally {
        $manifestStream.Dispose()
    }

    $identity = $manifest.SelectSingleNode("//*[local-name()='Identity']")
    if ($null -eq $identity) {
        throw 'The VSIX manifest does not contain an extension identity.'
    }

    if (-not [string]::IsNullOrEmpty($env:EXTENSION_TAG)) {
        $identity.SetAttribute('Id', $identity.GetAttribute('Id') + $env:EXTENSION_TAG)
    }

    if (-not [string]::IsNullOrEmpty($visibility) -and $visibility -ne 'default') {
        $galleryFlags = $manifest.SelectSingleNode("//*[local-name()='GalleryFlags']")
        if ($null -eq $galleryFlags) {
            throw 'The VSIX manifest does not contain GalleryFlags.'
        }

        $flags = [System.Collections.Generic.List[string]]::new()
        foreach ($flag in ($galleryFlags.InnerText -split '\s+' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })) {
            $flags.Add($flag)
        }

        $isPublic = $visibility.Contains('public')
        $isPreview = $visibility.Contains('preview')
        if ($isPublic -and -not $flags.Contains('Public')) {
            $flags.Add('Public')
        }
        elseif (-not $isPublic) {
            [void]$flags.Remove('Public')
        }

        if ($isPreview -and -not $flags.Contains('Preview')) {
            $flags.Add('Preview')
        }
        elseif (-not $isPreview) {
            [void]$flags.Remove('Preview')
        }

        $galleryFlags.InnerText = [string]::Join(' ', $flags)
    }

    $manifestEntry.Delete()
    $updatedEntry = $archive.CreateEntry('extension.vsixmanifest', [System.IO.Compression.CompressionLevel]::Optimal)
    $updatedStream = $updatedEntry.Open()
    try {
        $settings = [System.Xml.XmlWriterSettings]::new()
        $settings.Encoding = [System.Text.UTF8Encoding]::new($false)
        $settings.Indent = $false
        $writer = [System.Xml.XmlWriter]::Create($updatedStream, $settings)
        try {
            $manifest.Save($writer)
        }
        finally {
            $writer.Dispose()
        }
    }
    finally {
        $updatedStream.Dispose()
    }
}
finally {
    $archive.Dispose()
}

npm install --global tfx-cli
if ($LASTEXITCODE -ne 0) {
    throw "Installing tfx-cli failed with exit code $LASTEXITCODE."
}

$token = az account get-access-token --resource '499b84ac-1321-427f-aa17-267ca6975798' --query accessToken --output tsv
if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($token)) {
    throw 'Unable to get an Azure DevOps access token from the service connection.'
}
Write-Host "##vso[task.setsecret]$token"

tfx extension publish --vsix $publishVsix --service-url 'https://marketplace.visualstudio.com' --auth-type pat --token $token
if ($LASTEXITCODE -ne 0) {
    throw "tfx extension publish failed with exit code $LASTEXITCODE."
}

Write-Host "##vso[task.setvariable variable=Extension.OutputPath]$publishVsix"
