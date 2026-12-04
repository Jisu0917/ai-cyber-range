# Render command output as a terminal-style PNG with a Korean explanation panel,
# and append an entry to docs\screenshots\README.md (the step-by-step index).
#
# This is NOT a desktop capture: it draws the given text, so no other windows or
# personal data on the laptop end up in the image. The output text is the real log.
#
#   some-command | .\save-evidence.ps1 -Name 05-03-status -Title 'vagrant status' `
#       -Note '무엇을 했는지', '무엇을 봐야 하는지'
#   .\save-evidence.ps1 -Name 03-01-up -Title 'vagrant up rocky' -Path some.log -Note '...'
param(
    [Parameter(Mandatory)][string]$Name,          # file name, e.g. 04-02-rocky-guest-check (sort order = reading order)
    [string]$Title = '',                          # command that was run
    [string[]]$Note = @(),                        # Korean explanation lines (what / why / what to look at)
    [string]$Path,                                # read output from a log file instead of the pipeline
    [Parameter(ValueFromPipeline)][object]$InputObject,
    [int]$MaxLines = 70,
    [string]$Highlight = '',                      # extra regex to paint cyan (key values to look at)
    [switch]$NoIndex                              # do not append to README.md
)
begin { $lines = New-Object System.Collections.Generic.List[string]; $objs = New-Object System.Collections.Generic.List[object] }
process { if ($null -ne $InputObject) { $objs.Add($InputObject) } }
end {
    Add-Type -AssemblyName System.Drawing
    if ($objs.Count) { foreach ($l in ($objs | Out-String -Width 160) -split "`r?`n") { $lines.Add($l) } }
    if ($Path) { foreach ($l in Get-Content $Path -Encoding UTF8) { $lines.Add($l) } }
    $esc = [char]27
    $clean = @($lines | ForEach-Object { ($_ -replace "$esc\[[0-9;]*[A-Za-z]", '' -replace '\[K', '').TrimEnd() } |
               Where-Object { $_ -notmatch '^\s*\w+: $' })
    while ($clean.Count -gt 0 -and $clean[0] -eq '') { $clean = @($clean | Select-Object -Skip 1) }
    while ($clean.Count -gt 0 -and $clean[-1] -eq '') { $clean = @($clean[0..($clean.Count-2)]) }
    if ($clean.Count -gt $MaxLines) { $clean = @("... (앞부분 $($clean.Count - $MaxLines)줄 생략, 전체는 로그 파일 참고)") + $clean[-$MaxLines..-1] }

    $docs   = Join-Path (Split-Path -Parent $PSScriptRoot) 'docs'
    $outDir = Join-Path $docs 'screenshots'
    if (-not (Test-Path $outDir)) { New-Item -ItemType Directory -Path $outDir | Out-Null }
    $stamp  = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'

    $mono  = New-Object System.Drawing.Font('Consolas', 11)
    $kor   = New-Object System.Drawing.Font('Malgun Gothic', 10.5)
    $korB  = New-Object System.Drawing.Font('Malgun Gothic', 12, [System.Drawing.FontStyle]::Bold)
    $tmp = New-Object System.Drawing.Bitmap 1, 1
    $g = [System.Drawing.Graphics]::FromImage($tmp)
    $monoH = [int][Math]::Ceiling($g.MeasureString('Ag', $mono).Height)
    $korH  = [int][Math]::Ceiling($g.MeasureString('가Ag', $kor).Height)
    $titleH = [int][Math]::Ceiling($g.MeasureString('가Ag', $korB).Height)
    $w = 900
    foreach ($l in $clean) { $w = [Math]::Max($w, [int]$g.MeasureString($l, $mono).Width + 40) }
    $w = [Math]::Min($w, 1800)
    # wrap Korean notes to the image width
    $noteLines = New-Object System.Collections.Generic.List[string]
    foreach ($n in $Note) {
        $cur = ''
        foreach ($word in ($n -split ' ')) {
            $try = if ($cur) { "$cur $word" } else { $word }
            if ($g.MeasureString("• $try", $kor).Width -gt ($w - 50) -and $cur) { $noteLines.Add($cur); $cur = $word } else { $cur = $try }
        }
        $noteLines.Add($cur); $noteLines.Add([string][char]0)   # bullet separator marker
    }
    $g.Dispose(); $tmp.Dispose()

    $noteBoxH = if ($noteLines.Count) { ($noteLines | Where-Object { $_ -ne [string][char]0 }).Count * $korH + 24 } else { 0 }
    $h = 12 + $titleH + 8 + $noteBoxH + 14 + $monoH + 6 + $clean.Count * $monoH + 20

    $bmp = New-Object System.Drawing.Bitmap $w, $h
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::ClearTypeGridFit
    $g.Clear([System.Drawing.Color]::FromArgb(12, 12, 12))
    $y = 12
    $g.DrawString("[$Name]  $stamp", $korB, [System.Drawing.Brushes]::Gold, 15, $y); $y += $titleH + 8
    if ($noteBoxH) {
        $box = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(32, 40, 56))
        $g.FillRectangle($box, 10, $y, $w - 20, $noteBoxH)
        $yy = $y + 12; $first = $true
        foreach ($nl in $noteLines) {
            if ($nl -eq [string][char]0) { $first = $true; continue }
            $text = if ($first) { "• $nl" } else { "   $nl" }
            $g.DrawString($text, $kor, [System.Drawing.Brushes]::White, 20, $yy); $yy += $korH; $first = $false
        }
        $y += $noteBoxH + 14
    }
    $g.DrawString("PS> $Title", $mono, [System.Drawing.Brushes]::DeepSkyBlue, 15, $y); $y += $monoH + 6
    foreach ($l in $clean) {
        $brush = if ($l -match '^\s*PASS\b|\b0 failed\b|failed=0') { [System.Drawing.Brushes]::LightGreen }
                 elseif ($l -match '^\s*FAIL\b|(?i)\berror\b|fail|cancel|unreachable|100% packet loss') { [System.Drawing.Brushes]::OrangeRed }
                 elseif ($Highlight -and $l -match $Highlight) { [System.Drawing.Brushes]::Cyan }
                 elseif ($l -match '(?i)success|running|validated|booted and ready|match\s*:\s*true|0% packet loss|\bOK\b') { [System.Drawing.Brushes]::LightGreen }
                 else { [System.Drawing.Brushes]::Gainsboro }
        $g.DrawString($l, $mono, $brush, 15, $y); $y += $monoH
    }
    $file = Join-Path $outDir "$Name.png"
    $bmp.Save($file, [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose()

    if (-not $NoIndex) {
        $idx = Join-Path $outDir 'README.md'
        if (-not (Test-Path $idx)) {
            Set-Content -Path $idx -Encoding UTF8 -Value @(
                '# 단계별 스크린샷 목차', '',
                '파일 이름 순서가 진행 순서입니다 (`단계-순번-내용.png`).',
                '이미지는 실제 명령 출력(로그)을 터미널 모양으로 그린 것이며, 바탕화면 캡처가 아닙니다.', '')
        }
        $existing = Get-Content $idx -Encoding UTF8 -Raw
        $entry = "## $Name`n`n![$Name]($Name.png)`n`n- 명령: ``$Title```n" + (($Note | ForEach-Object { "- $_" }) -join "`n") + "`n"
        if ($existing -notmatch [regex]::Escape("## $Name`n") -and $existing -notmatch [regex]::Escape("## $Name`r`n")) { Add-Content -Path $idx -Encoding UTF8 -Value $entry }
    }
    Write-Host "[evidence] $file"
}
