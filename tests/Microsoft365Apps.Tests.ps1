BeforeDiscovery {
    $env:EVERGREEN_APPS_PATH = Split-Path -Path $PSScriptRoot -Parent
    Import-Module -Name Evergreen -ErrorAction Stop
}

Describe "Microsoft 365 Apps deployed channel versions" {
    InModuleScope Evergreen {
        BeforeAll {
            $RepositoryRoot = Split-Path -Path $PSScriptRoot -Parent
            . (Join-Path -Path $RepositoryRoot -ChildPath "Apps/Get-Microsoft365Apps.ps1")
        }

        BeforeEach {
            $script:OfficeResource = Get-Content -Path (Join-Path -Path $RepositoryRoot -ChildPath "Manifests/Microsoft365Apps.json") -Raw |
                ConvertFrom-Json -ErrorAction Stop
            $script:OfficeChannels = @(
                [PSCustomObject] @{
                    name = "MonthlyEnterprise"
                    displayName = "Monthly Enterprise Channel"
                    baseUrl = "http://officecdn.microsoft.com/pr/55336b82-a18d-4dd6-b5f6-9e5095c314a6"
                }
            )
            $script:OfficeUpdates = @(
                [PSCustomObject] @{
                    channelId = "MonthlyEnterprise"
                    latestVersion = "16.0.20625.20262"
                    officeVersions = @(
                        [PSCustomObject] @{
                            legacyVersion = "16.0.20625.20262"
                            releaseVersion = "2611"
                            availabilityDate = "2026-12-21T00:00:00Z"
                            endOfSupportDate = "2027-03-09T00:00:00Z"
                        }
                        [PSCustomObject] @{
                            legacyVersion = "16.0.20625.20254"
                            releaseVersion = "2611"
                            availabilityDate = "2026-12-18T00:00:00Z"
                            endOfSupportDate = "2027-03-09T00:00:00Z"
                        }
                    )
                }
            )
            # Synthetic minimal XML reproducing the observed CDN attribute distinction.
            $script:OfficeDescriptor = '<Version><Available Build="16.0.12527.22286" I320Version="16.0.20625.20254" I640Version="16.0.20625.20254" /></Version>'
            Mock Invoke-EvergreenRestMethod {
                param($Uri)
                if ($Uri -eq $script:OfficeResource.Get.Update.Channels) { return $script:OfficeChannels }
                if ($Uri -eq $script:OfficeResource.Get.Update.Uri) { return $script:OfficeUpdates }
                return [xml]$script:OfficeDescriptor
            }
        }

        It "uses deployed payload versions, ignoring latestVersion and Available.Build" {
            $result = @(Get-Microsoft365Apps -res $script:OfficeResource)
            $result.Count | Should -Be 1
            $result[0].Version | Should -BeExactly "16.0.20625.20254"
            $result[0].ReleaseVersion | Should -BeExactly "2611"
            $result[0].Date | Should -Be "2026-12-18"
            $result[0].EOSDate | Should -Be "2027-03-09"
            $result[0].Name | Should -BeExactly "Monthly Enterprise Channel"
            $result[0].Channel | Should -BeExactly "MonthlyEnterprise"
            $result[0].URI | Should -BeExactly $script:OfficeResource.Get.Download.Uri
            @($result[0].PSObject.Properties.Name) | Should -Be @(
                "Version", "ReleaseVersion", "Channel", "Name", "Date", "EOSDate", "URI"
            )
            Should -Invoke Invoke-EvergreenRestMethod -Times 1 -Exactly -ParameterFilter {
                $Uri -eq "https://officecdn.microsoft.com/pr/55336b82-a18d-4dd6-b5f6-9e5095c314a6/Office/Data/VersionDescriptor.xml" -and
                $ContentType -eq "application/xml" -and $ErrorAction -eq "Stop"
            }
        }

        It "handles subsequent deployed versions without an incident-specific override" {
            $script:OfficeDescriptor = $script:OfficeDescriptor.Replace("16.0.20625.20254", "16.0.21000.20001")
            $script:OfficeUpdates[0].officeVersions[1].legacyVersion = "16.0.21000.20001"
            $script:OfficeUpdates[0].officeVersions[1].releaseVersion = "2701"
            $result = @(Get-Microsoft365Apps -res $script:OfficeResource)
            $result[0].Version | Should -Be "16.0.21000.20001"
            $result[0].ReleaseVersion | Should -Be "2701"
        }

        It "selects each existing channel independently through the local app definition" {
            $names = @("CurrentPreview", "SemiAnnualPreview", "SemiAnnual", "Current",
                "PerpetualVL2019", "PerpetualVL2021", "PerpetualVL2024", "MonthlyEnterprise")
            $script:OfficeChannels = @(
                for ($i = 0; $i -lt $names.Count; $i++) {
                    [PSCustomObject] @{
                        name = $names[$i]
                        displayName = $names[$i]
                        baseUrl = "http://officecdn.microsoft.com/pr/00000000-0000-0000-0000-00000000000$i"
                    }
                }
            )
            $script:OfficeUpdates = @(
                for ($i = 0; $i -lt $names.Count; $i++) {
                    [PSCustomObject] @{
                        channelId = $names[$i]
                        latestVersion = "16.0.99999.99999"
                        officeVersions = @(
                            [PSCustomObject] @{
                                legacyVersion = "16.0.21000.2000$i"
                                releaseVersion = "270$i"
                                availabilityDate = "2026-12-18T00:00:00Z"
                                endOfSupportDate = "2027-03-09T00:00:00Z"
                            }
                        )
                    }
                }
            )
            Mock Invoke-EvergreenRestMethod {
                param($Uri)
                if ($Uri -eq $script:OfficeResource.Get.Update.Channels) { return $script:OfficeChannels }
                if ($Uri -eq $script:OfficeResource.Get.Update.Uri) { return $script:OfficeUpdates }
                $index = [int]([regex]::Match($Uri, '00000000000(\d)/').Groups[1].Value)
                return [xml]"<Version><Available Build='16.0.12527.22286' I320Version='16.0.21000.2000$index' I640Version='16.0.21000.2000$index' /></Version>"
            }
            $result = @(Get-EvergreenApp -Name Microsoft365Apps -ErrorAction Stop)
            $result.Count | Should -Be 8
            @($result.Channel) | Should -Be $names
            for ($i = 0; $i -lt $names.Count; $i++) {
                $result[$i].Version | Should -Be "16.0.21000.2000$i"
                $result[$i].ReleaseVersion | Should -Be "270$i"
                $result[$i].URI | Should -BeExactly $script:OfficeResource.Get.Download.Uri
                $downloadUri = $null
                [uri]::TryCreate($result[$i].URI, [System.UriKind]::Absolute, [ref]$downloadUri) | Should -BeTrue
                $downloadUri.Scheme | Should -Be "https"
            }
            Should -Invoke Invoke-EvergreenRestMethod -Times 10 -Exactly
        }

        It "retains null metadata rather than another build's dates when no matching release exists" {
            $script:OfficeUpdates[0].officeVersions = @($script:OfficeUpdates[0].officeVersions[0])
            $result = @(Get-Microsoft365Apps -res $script:OfficeResource -WarningAction SilentlyContinue)
            $result[0].Version | Should -Be "16.0.20625.20254"
            $result[0].ReleaseVersion | Should -BeNullOrEmpty
            $result[0].Date | Should -BeNullOrEmpty
            $result[0].EOSDate | Should -BeNullOrEmpty
        }

        It "does not borrow metadata from another channel" {
            $script:OfficeUpdates[0].channelId = "Current"
            Set-StrictMode -Version Latest
            $result = @(Get-Microsoft365Apps -res $script:OfficeResource -WarningAction SilentlyContinue)
            $result[0].Version | Should -Be "16.0.20625.20254"
            $result[0].ReleaseVersion | Should -BeNullOrEmpty
            $result[0].Date | Should -BeNullOrEmpty
            $result[0].EOSDate | Should -BeNullOrEmpty
        }

        It "accepts parsed JSON timestamps and unknown end-of-support dates" {
            $script:OfficeUpdates[0].officeVersions[1].availabilityDate = [datetime]"2026-12-18T00:00:00Z"
            $script:OfficeUpdates[0].officeVersions[1].endOfSupportDate = "0001-01-01T00:00:00Z"
            $result = @(Get-Microsoft365Apps -res $script:OfficeResource)
            $result[0].Date | Should -Be "2026-12-18"
            $result[0].EOSDate | Should -Be "0001-01-01"
        }

        It "leaves individually missing date fields null" {
            $script:OfficeUpdates[0].officeVersions[1].availabilityDate = $null
            $script:OfficeUpdates[0].officeVersions[1].endOfSupportDate = $null
            $result = @(Get-Microsoft365Apps -res $script:OfficeResource)
            $result[0].ReleaseVersion | Should -Be "2611"
            $result[0].Date | Should -BeNullOrEmpty
            $result[0].EOSDate | Should -BeNullOrEmpty
        }

        It "preserves the deployed version when the release feed is empty" {
            $script:OfficeUpdates = @()
            $result = @(Get-Microsoft365Apps -res $script:OfficeResource -WarningAction SilentlyContinue)
            $result[0].Version | Should -Be "16.0.20625.20254"
            $result[0].ReleaseVersion | Should -BeNullOrEmpty
            $result[0].Date | Should -BeNullOrEmpty
            $result[0].EOSDate | Should -BeNullOrEmpty
        }

        It "accepts uppercase HTTPS channel URLs with a trailing slash" {
            $script:OfficeChannels[0].baseUrl = "https://OFFICECDN.MICROSOFT.COM/pr/55336B82-A18D-4DD6-B5F6-9E5095C314A6/"
            $result = @(Get-Microsoft365Apps -res $script:OfficeResource)
            $result[0].Version | Should -Be "16.0.20625.20254"
            Should -Invoke Invoke-EvergreenRestMethod -Times 1 -Exactly -ParameterFilter {
                $Uri -eq "https://officecdn.microsoft.com/pr/55336B82-A18D-4DD6-B5F6-9E5095C314A6/Office/Data/VersionDescriptor.xml"
            }
        }

        It "rejects untrusted CDN base URLs before requesting a descriptor" -ForEach @(
            @{ Url = "https://example.com/pr/55336b82-a18d-4dd6-b5f6-9e5095c314a6" }
            @{ Url = "https://officecdn.microsoft.com.evil.example/pr/55336b82-a18d-4dd6-b5f6-9e5095c314a6" }
            @{ Url = "https://user@officecdn.microsoft.com/pr/55336b82-a18d-4dd6-b5f6-9e5095c314a6" }
            @{ Url = "https://officecdn.microsoft.com:444/pr/55336b82-a18d-4dd6-b5f6-9e5095c314a6" }
            @{ Url = "https://officecdn.microsoft.com/pr/not-a-guid" }
            @{ Url = "https://officecdn.microsoft.com/pr/55336b82-a18d-4dd6-b5f6-9e5095c314a6?other=1" }
            @{ Url = "https://officecdn.microsoft.com/pr/55336b82-a18d-4dd6-b5f6-9e5095c314a6#fragment" }
            @{ Url = "file:///pr/55336b82-a18d-4dd6-b5f6-9e5095c314a6" }
            @{ Url = "" }
        ) {
            $script:OfficeChannels[0].baseUrl = $Url
            { Get-Microsoft365Apps -res $script:OfficeResource } | Should -Throw "*Invalid Office CDN base URL*"
            Should -Invoke Invoke-EvergreenRestMethod -Times 2 -Exactly
        }

        It "rejects missing, malformed or divergent payload versions" -ForEach @(
            @{ Xml = "<Version />" }
            @{ Xml = '<Version><Available Build="16.0.12527.22286" /></Version>' }
            @{ Xml = '<Version><Available I320Version="16.0.20625.20254" I640Version="invalid" /></Version>' }
            @{ Xml = '<Version><Available I320Version="16.0.20625.20254" I640Version="16.0.20625.20262" /></Version>' }
            @{ Xml = '<Version><Available I640Version="16.0.20625.20254" /></Version>' }
            @{ Xml = "<Version>" }
        ) {
            $script:OfficeDescriptor = $Xml
            { Get-Microsoft365Apps -res $script:OfficeResource } | Should -Throw
        }

        It "rejects duplicate matching release records" {
            $script:OfficeUpdates[0].officeVersions += $script:OfficeUpdates[0].officeVersions[1]
            { Get-Microsoft365Apps -res $script:OfficeResource } | Should -Throw "*Ambiguous release metadata*"
        }

        It "fails explicitly on an empty channel response" {
            $script:OfficeChannels = @()
            { Get-Microsoft365Apps -res $script:OfficeResource } | Should -Throw "*No Office channels*"
        }

        It "propagates CDN failures without falling back to latestVersion" {
            Mock Invoke-EvergreenRestMethod { throw "CDN unavailable" } -ParameterFilter {
                $Uri -like "https://officecdn.microsoft.com/*"
            }
            { Get-Microsoft365Apps -res $script:OfficeResource } | Should -Throw "*CDN unavailable*"
        }
    }
}
