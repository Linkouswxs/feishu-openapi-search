param(
    [Parameter(Mandatory = $true)]
    [string]$Query,
    [string]$Url = "https://open.feishu.cn/document/server-docs/api-call-guide/calling-process/overview",
    [int]$TopN = 10,
    [ValidateSet("markdown", "json")]
    [string]$OutputFormat = "markdown",
    [string]$OutputPath = "",
    [switch]$Headed,
    [int]$TimeoutSec = 60
)

$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

function Invoke-PwCli {
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$Args,
        [int]$StepTimeoutSec = 60
    )

    $argList = @("--yes", "--package", "@playwright/cli", "playwright-cli") + $Args

    # NOTE: Avoid Start-Process here because some environments block child-process policies.
    # Timeout is currently best-effort and delegated to the outer caller/session.
    $output = & npx @argList 2>&1
    $exitCode = $LASTEXITCODE
    $stdout = ($output | Out-String)

    if ($exitCode -ne 0) {
        throw "playwright-cli failed ($exitCode). Args: $($Args -join ' ')`nOUTPUT:`n$stdout"
    }

    return [PSCustomObject]@{
        stdout = $stdout
        stderr = ""
    }
}

function Get-SnapshotPath {
    param([string]$Text)
    $m = [regex]::Match($Text, '\[Snapshot\]\(([^)]+)\)')
    if ($m.Success) {
        return $m.Groups[1].Value
    }
    return $null
}

function Get-SearchTextboxRef {
    param([string]$SnapshotPath)
    $content = Get-Content -Path $SnapshotPath -Raw -Encoding UTF8

    $prefer = [regex]::Match(
        $content,
        'textbox[^\r\n]*\[ref=(e\d+)\][\s\S]{0,220}?placeholder:\s*你可以输入文档关键词',
        [Text.RegularExpressions.RegexOptions]::IgnoreCase
    )
    if ($prefer.Success) {
        return $prefer.Groups[1].Value
    }

    $fallback = [regex]::Match(
        $content,
        'textbox[^\r\n]*\[ref=(e\d+)\]',
        [Text.RegularExpressions.RegexOptions]::IgnoreCase
    )
    if ($fallback.Success) {
        return $fallback.Groups[1].Value
    }

    return $null
}

function Clean-Text {
    param([string]$Value)
    if (-not $Value) { return "" }
    $text = $Value -replace "<[^>]+>", ""
    $text = $text -replace "\s+", " "
    return $text.Trim()
}

function Get-QueryTokens {
    param([string]$InputText)
    return ($InputText -split "\s+") | Where-Object { $_ -and $_.Trim().Length -gt 0 } | Select-Object -Unique
}

function Get-Relevance {
    param(
        [string]$Text,
        [string[]]$Tokens
    )
    if (-not $Tokens -or $Tokens.Count -eq 0) { return "low" }

    $hit = 0
    foreach ($t in $Tokens) {
        if ($Text -like "*$t*") { $hit++ }
    }

    if ($hit -ge [Math]::Min($Tokens.Count, 2)) { return "high" }
    if ($hit -ge 1) { return "medium" }
    return "low"
}

function Normalize-Url {
    param([string]$UrlText)
    if (-not $UrlText) { return "" }
    $u = $UrlText.Trim()
    if ($u -match '^https?://') { return $u }
    if ($u.StartsWith("/")) { return "https://open.feishu.cn$u" }
    return "https://open.feishu.cn/$u"
}

function Parse-ResultsFromSnapshot {
    param(
        [string]$SnapshotPath,
        [string]$SearchQuery,
        [int]$Limit
    )

    $lines = Get-Content -Path $SnapshotPath -Encoding UTF8
    $tokens = Get-QueryTokens -InputText $SearchQuery
    $results = New-Object System.Collections.Generic.List[object]
    $seen = New-Object System.Collections.Generic.HashSet[string]

    for ($i = 0; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        $linkMatch = [regex]::Match($line, '^\s*-\s+link\s+"(.+)"\s+\[ref=e\d+\]')
        if (-not $linkMatch.Success) { continue }

        $url = ""
        for ($j = $i + 1; $j -lt [Math]::Min($i + 7, $lines.Count); $j++) {
            $urlMatch = [regex]::Match($lines[$j], '^\s*-\s+/url:\s+(.+)$')
            if ($urlMatch.Success) {
                $url = Normalize-Url -UrlText $urlMatch.Groups[1].Value
                break
            }
        }
        if (-not $url) { continue }
        if ($url -notmatch '^https://open\.feishu\.cn/document') { continue }
        if ($url -match '/document/?(\?lang=.*)?$') { continue }
        if ($seen.Contains($url)) { continue }

        $raw = Clean-Text -Value $linkMatch.Groups[1].Value
        if (-not $raw) { continue }
        if ($raw.Length -lt 10) { continue }

        $title = ($raw -split '\s{2,}')[0]
        if (-not $title) { $title = $raw }
        if ($title.Length -gt 72) { $title = $title.Substring(0, 72) + "..." }

        $snippet = $raw
        if ($snippet.Length -gt 180) { $snippet = $snippet.Substring(0, 180) + "..." }

        $item = [PSCustomObject]@{
            title     = $title
            url       = $url
            snippet   = $snippet
            relevance = Get-Relevance -Text $raw -Tokens $tokens
        }

        $results.Add($item)
        $seen.Add($url) | Out-Null
        if ($results.Count -ge $Limit) { break }
    }

    return $results
}

function Render-Markdown {
    param(
        [string]$SearchQuery,
        [string]$FinalPage,
        [System.Collections.Generic.List[object]]$Items,
        [string]$Conclusion,
        [string]$SnapshotPath
    )

    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add("# Feishu OpenAPI Search Result")
    $lines.Add("")
    $lines.Add("- Query: $SearchQuery")
    $lines.Add("- Result page: $FinalPage")
    $lines.Add("- Item count: $($Items.Count)")
    $lines.Add("")
    $lines.Add("| # | Title | Link | Snippet | Relevance |")
    $lines.Add("|---|---|---|---|---|")

    if ($Items.Count -eq 0) {
        $lines.Add("| 1 | (none) | - | No matching document items extracted | low |")
    }
    else {
        $idx = 1
        foreach ($it in $Items) {
            $safeTitle = $it.title -replace '\|', '\|'
            $safeSnippet = $it.snippet -replace '\|', '\|'
            $lines.Add("| $idx | $safeTitle | $($it.url) | $safeSnippet | $($it.relevance) |")
            $idx++
        }
    }

    $lines.Add("")
    $lines.Add("Conclusion: $Conclusion")
    $lines.Add("")
    $lines.Add("Artifacts: $SnapshotPath")
    return ($lines -join [Environment]::NewLine)
}

if (-not (Get-Command npx -ErrorAction SilentlyContinue)) {
    throw "npx not found. Install Node.js/npm first."
}

if ($TopN -lt 1) { $TopN = 1 }

$openArgs = @("open", $Url)
if ($Headed) { $openArgs += "--headed" }

$null = Invoke-PwCli -Args $openArgs -StepTimeoutSec $TimeoutSec
$snap1Result = Invoke-PwCli -Args @("snapshot") -StepTimeoutSec $TimeoutSec
$snapshot1 = Get-SnapshotPath -Text $snap1Result.stdout
if (-not $snapshot1) {
    throw "Failed to find initial snapshot path in playwright output."
}

$textboxRef = Get-SearchTextboxRef -SnapshotPath $snapshot1
if (-not $textboxRef) {
    throw "Failed to detect search textbox ref from snapshot: $snapshot1"
}

$null = Invoke-PwCli -Args @("fill", $textboxRef, $Query) -StepTimeoutSec $TimeoutSec
$null = Invoke-PwCli -Args @("press", "Enter") -StepTimeoutSec $TimeoutSec
$snap2Result = Invoke-PwCli -Args @("snapshot") -StepTimeoutSec $TimeoutSec
$snapshot2 = Get-SnapshotPath -Text $snap2Result.stdout
if (-not $snapshot2) {
    throw "Failed to find final snapshot path in playwright output."
}

$pageUrl = ""
$pageMatch = [regex]::Match($snap2Result.stdout, 'Page URL:\s*(.+)')
if ($pageMatch.Success) { $pageUrl = $pageMatch.Groups[1].Value.Trim() }
if (-not $pageUrl) { $pageUrl = $Url }

if ($pageUrl -notmatch '/search\?') {
    $encoded = [Uri]::EscapeDataString($Query)
    $searchUrl = "https://open.feishu.cn/search?keyword=$encoded"
    $openSearchArgs = @("open", $searchUrl)
    if ($Headed) { $openSearchArgs += "--headed" }
    $null = Invoke-PwCli -Args $openSearchArgs -StepTimeoutSec $TimeoutSec

    $snapSearch1 = Invoke-PwCli -Args @("snapshot") -StepTimeoutSec $TimeoutSec
    $searchSnapPath = Get-SnapshotPath -Text $snapSearch1.stdout
    if ($searchSnapPath) {
        $searchRef = Get-SearchTextboxRef -SnapshotPath $searchSnapPath
        if ($searchRef) {
            $null = Invoke-PwCli -Args @("fill", $searchRef, $Query) -StepTimeoutSec $TimeoutSec
            $null = Invoke-PwCli -Args @("press", "Enter") -StepTimeoutSec $TimeoutSec
        }
    }

    $snapSearch2 = Invoke-PwCli -Args @("snapshot") -StepTimeoutSec $TimeoutSec
    $searchSnapPath2 = Get-SnapshotPath -Text $snapSearch2.stdout
    if ($searchSnapPath2) {
        $snapshot2 = $searchSnapPath2
    }
    $searchPageMatch = [regex]::Match($snapSearch2.stdout, 'Page URL:\s*(.+)')
    if ($searchPageMatch.Success) {
        $pageUrl = $searchPageMatch.Groups[1].Value.Trim()
    }
    else {
        $pageUrl = $searchUrl
    }
}

$items = Parse-ResultsFromSnapshot -SnapshotPath $snapshot2 -SearchQuery $Query -Limit $TopN
$highCount = ($items | Where-Object { $_.relevance -eq "high" }).Count
$conclusion = if ($items.Count -gt 0) {
    "Search succeeded. Extracted $($items.Count) document items, with $highCount high-relevance items."
}
else {
    "Search flow executed, but no result item was extracted. Try a more specific query or run with -Headed."
}

$response = [PSCustomObject]@{
    success    = $true
    query      = $Query
    page_url   = $pageUrl
    count      = $items.Count
    results    = $items
    conclusion = $conclusion
    artifacts  = [PSCustomObject]@{
        snapshot = $snapshot2
    }
}

if ($OutputFormat -eq "json") {
    $finalOutput = $response | ConvertTo-Json -Depth 8
}
else {
    $finalOutput = Render-Markdown -SearchQuery $Query -FinalPage $pageUrl -Items $items -Conclusion $conclusion -SnapshotPath $snapshot2
}

if ($OutputPath) {
    Set-Content -Path $OutputPath -Value $finalOutput -Encoding UTF8
}

Write-Output $finalOutput
