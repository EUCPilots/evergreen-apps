function Get-GoogleDrive {
    <#
        .NOTES
            Authors: Aaron Parker & Adrian Scott
            Updated to use the Omaha 3.1 JSON protocol.

        .DESCRIPTION
            Queries Google's Omaha 3.1 update service for the current
            Google Drive for desktop Windows x64 release.

            The Omaha response is used to return the version, architecture,
            SHA-256, file size, file type, and version-specific download URI.
    #>
    [OutputType([System.Management.Automation.PSObject])]
    [CmdletBinding(SupportsShouldProcess = $false)]
    param (
        [Parameter(Mandatory = $false, Position = 0)]
        [ValidateNotNull()]
        [System.Management.Automation.PSObject]
        $res = (
            Get-FunctionResource `
                -AppName ("$($MyInvocation.MyCommand)".Split("-"))[1]
        )
    )

    $SessionId = "{$([System.Guid]::NewGuid().ToString().ToUpperInvariant())}"
    $RequestId = "{$([System.Guid]::NewGuid().ToString().ToUpperInvariant())}"

    $Request = [ordered]@{
        request = [ordered]@{
            protocol       = $res.Get.Update.Protocol
            updater        = $res.Get.Update.Updater
            updaterversion = $res.Get.Update.UpdaterVersion
            ismachine      = 1
            sessionid      = $SessionId
            requestid      = $RequestId
            testsource     = "evergreen-version-discovery"

            os             = [ordered]@{
                platform = $res.Get.Update.Platform
                version  = $res.Get.Update.OperatingSystemVersion
                sp       = ""
                arch     = $res.Get.Update.Architecture
            }

            app            = @(
                [ordered]@{
                    appid         = $res.Get.Update.AppId
                    version       = "0.0.0.0"
                    nextversion   = ""
                    lang          = $res.Get.Update.Language
                    brand         = $res.Get.Update.Brand
                    client        = ""
                    installage    = 0
                    installsource = $res.Get.Update.InstallSource
                    ismachine     = 1
                    updatecheck   = [ordered]@{}
                }
            )
        }
    }

    $RequestBody = $Request | ConvertTo-Json -Depth 10 -Compress

    $Headers = @{
        "Accept"                      = "application/json"
        "X-Goog-Update-Interactivity" = "fg"
        "X-Goog-Update-AppId"         = $res.Get.Update.AppId
        "X-Goog-Update-Updater"       = "$($res.Get.Update.Updater)-$($res.Get.Update.UpdaterVersion)"
    }

    $params = @{
        Uri         = $res.Get.Update.Uri
        Method      = $res.Get.Update.Method
        ContentType = $res.Get.Update.ContentType
        Headers     = $Headers
        Body        = $RequestBody
    }

    $Response = Invoke-EvergreenRestMethod @params

    if ($null -eq $Response) {
        Write-Error -Message (
            "Google's Omaha service returned an empty response for Google Drive."
        )

        return
    }

    # Google prefixes Omaha 3.1 responses with an anti-XSSI prefix:
    #
    # )]}'
    #
    # Invoke-RestMethod therefore commonly returns the response as a string
    # instead of automatically deserializing it.

    if ($Response -is [string]) {
        $ResponseText = $Response.TrimStart()

        $ResponseText = $ResponseText -replace (
            "^\)\]\}'(?:`r`n|`n|`r)?"
        ), ""

        try {
            $Response = $ResponseText |
            ConvertFrom-Json -ErrorAction Stop
        }
        catch {
            Write-Error -Message (
                "Failed to convert the Google Omaha 3.1 response from JSON. " +
                "Error: $($_.Exception.Message)"
            )

            return
        }
    }

    $ResponseRoot = $Response.response

    if ($null -eq $ResponseRoot) {
        Write-Error -Message (
            "The Google Omaha response does not contain a response object."
        )

        return
    }

    $AppResponse = @(
        $ResponseRoot.app |
        Where-Object {
            $_.appid -eq $res.Get.Update.AppId
        }
    )[0]

    if ($null -eq $AppResponse) {
        Write-Error -Message (
            "The Google Omaha response does not contain the requested " +
            "Google Drive AppID '$($res.Get.Update.AppId)'."
        )

        return
    }

    if ($AppResponse.status -ne "ok") {
        Write-Error -Message (
            "Google returned application status " +
            "'$($AppResponse.status)' for Google Drive AppID " +
            "'$($res.Get.Update.AppId)'."
        )

        return
    }

    $UpdateCheck = $AppResponse.updatecheck

    if ($null -eq $UpdateCheck) {
        Write-Error -Message (
            "The Google Drive Omaha response does not contain an " +
            "updatecheck object."
        )

        return
    }

    switch ($UpdateCheck.status) {
        "ok" {
            # Continue processing the available update.
        }

        "noupdate" {
            Write-Verbose -Message "Google returned 'noupdate' for Google Drive."
            return
        }

        default {
            $ErrorMessage = "Google returned update status '$($UpdateCheck.status)' for Google Drive."

            if (-not [string]::IsNullOrWhiteSpace($UpdateCheck.info)) {
                $ErrorMessage += " Information: $($UpdateCheck.info)"
            }

            Write-Error -Message $ErrorMessage
            return
        }
    }

    $Manifest = $UpdateCheck.manifest

    if ($null -eq $Manifest) {
        Write-Error -Message "The Google Drive Omaha response does not contain a manifest."
        return
    }

    $Package = @(
        $Manifest.packages.package |
        Where-Object {
            $_.required -eq $true
        }
    )[0]

    if ($null -eq $Package) {
        # Fall back to the first package if Google omits the required property.
        $Package = @($Manifest.packages.package)[0]
    }

    if ($null -eq $Package) {
        Write-Error -Message "The Google Drive Omaha manifest does not contain a package."
        return
    }

    # Prefer Google's HTTPS www.google.com codebase.
    $Codebase = @(
        $UpdateCheck.urls.url |
        Where-Object {
            $_.codebase -like "https://www.google.com/*"
        }
    )[0].codebase

    # Fall back to dl.google.com over HTTPS.
    if ([string]::IsNullOrWhiteSpace($Codebase)) {
        $Codebase = @(
            $UpdateCheck.urls.url |
            Where-Object {
                $_.codebase -like "https://dl.google.com/*"
            }
        )[0].codebase
    }

    # Final fallback: use the first HTTPS codebase supplied by Omaha.
    if ([string]::IsNullOrWhiteSpace($Codebase)) {
        $Codebase = @(
            $UpdateCheck.urls.url |
            Where-Object {
                $_.codebase -like "https://*"
            }
        )[0].codebase
    }

    if ([string]::IsNullOrWhiteSpace($Codebase)) {
        Write-Error -Message "The Google Drive Omaha response does not contain an HTTPS package codebase."
        return
    }

    if ([string]::IsNullOrWhiteSpace($Package.name)) {
        Write-Error -Message "The Google Drive Omaha package does not contain a filename."
        return
    }

    $DownloadUri = [System.Uri]::new(
        [System.Uri]$Codebase,
        [string]$Package.name
    ).AbsoluteUri

    [PSCustomObject]@{
        Version      = [string]$Manifest.version
        Architecture = Get-Architecture ([string]$res.Get.Update.Architecture)
        Sha256       = [string]$Package.hash_sha256
        Size         = [long]$Package.size
        Type         = Get-FileType -File $DownloadUri
        URI          = $DownloadUri
    }
}
