Add-Type -AssemblyName System.Drawing

$bitmap = [System.Drawing.Bitmap]::new(1240, 400)
$graphics = [System.Drawing.Graphics]::FromImage($bitmap)
$graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
$graphics.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAliasGridFit
$graphics.ScaleTransform(2, 2)

function New-PreviewBrush([string]$color) {
    return [System.Drawing.SolidBrush]::new([System.Drawing.ColorTranslator]::FromHtml($color))
}
function Draw-PreviewText([string]$text, [float]$x, [float]$y, [float]$size, [string]$color, [bool]$bold) {
    $style = if ($bold) { [System.Drawing.FontStyle]::Bold } else { [System.Drawing.FontStyle]::Regular }
    $font = [System.Drawing.Font]::new('Microsoft YaHei', $size, $style, [System.Drawing.GraphicsUnit]::Pixel)
    $brush = New-PreviewBrush $color
    $graphics.DrawString($text, $font, $brush, $x, $y)
    $brush.Dispose()
    $font.Dispose()
}
function Draw-PreviewPill([float]$x, [float]$y, [bool]$active) {
    $fill = if ($active) { '#B31B27' } else { '#FFDAD8' }
    $ink = if ($active) { '#FFFFFF' } else { '#B31B27' }
    $brush = New-PreviewBrush $fill
    $path = [System.Drawing.Drawing2D.GraphicsPath]::new()
    $path.AddArc($x, $y, 36, 36, 90, 180)
    $path.AddArc(($x + 68), $y, 36, 36, 270, 180)
    $path.CloseFigure()
    $graphics.FillPath($brush, $path)
    $pen = [System.Drawing.Pen]::new([System.Drawing.ColorTranslator]::FromHtml($ink), 2)
    $inkBrush = New-PreviewBrush $ink
    if ($active) {
        $graphics.FillRectangle($inkBrush, ($x + 13), ($y + 11), 3, 14)
        $graphics.FillRectangle($inkBrush, ($x + 19), ($y + 11), 3, 14)
    } else {
        $graphics.DrawArc($pen, ($x + 10), ($y + 10), 16, 9, 180, 165)
        $graphics.DrawArc($pen, ($x + 10), ($y + 17), 16, 9, 0, 165)
        $graphics.DrawLine($pen, ($x + 23), ($y + 10), ($x + 26), ($y + 14))
        $graphics.DrawLine($pen, ($x + 12), ($y + 26), ($x + 9), ($y + 22))
    }
    $label = if ($active) { '自动中' } else { '自动学习' }
    Draw-PreviewText $label ($x + 33) ($y + 8) 13 $ink $true
    $inkBrush.Dispose(); $pen.Dispose(); $path.Dispose(); $brush.Dispose()
}

$background = New-PreviewBrush '#FFFBFF'
$graphics.FillRectangle($background, 0, 0, 620, 200)
$background.Dispose()
Draw-PreviewText '自动学习按钮样式' 24 18 22 '#24191A' $true
Draw-PreviewText '未开启' 24 80 15 '#65595A' $false
Draw-PreviewPill 88 72 $false
Draw-PreviewText '播放中' 304 80 15 '#65595A' $false
Draw-PreviewPill 368 72 $true
Draw-PreviewText '颜色随应用主题变化' 24 145 13 '#65595A' $false
$destination = Join-Path (Get-Location) 'output/automatic_study_preview.png'
$bitmap.Save($destination, [System.Drawing.Imaging.ImageFormat]::Png)
$graphics.Dispose(); $bitmap.Dispose()
