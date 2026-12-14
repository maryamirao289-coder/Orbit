# Build a multi-resolution Orbit icon from a single vector drawing.
Add-Type -AssemblyName System.Drawing
$icons = @{48='mdpi';72='hdpi';96='xhdpi';144='xxhdpi';192='xxxhdpi'}
$images = @()
foreach ($size in 16,32,48,64,72,96,128,144,192,256) {
  $bmp=[Drawing.Bitmap]::new($size,$size)
  $g=[Drawing.Graphics]::FromImage($bmp)
  $g.SmoothingMode='AntiAlias'
  $g.ScaleTransform($size/256.0,$size/256.0)
  $g.FillEllipse([Drawing.SolidBrush]::new([Drawing.ColorTranslator]::FromHtml('#182739')),2,2,252,252)
  $g.TranslateTransform(128,128)
  $g.RotateTransform(-32)
  $blue=[Drawing.ColorTranslator]::FromHtml('#8DC9FF')
  $g.DrawEllipse([Drawing.Pen]::new($blue,13),-99,-48,198,96)
  $g.FillEllipse([Drawing.SolidBrush]::new($blue),-26,-26,52,52)
  $g.FillEllipse([Drawing.Brushes]::White,50,-55,36,36)
  if ($icons.Contains($size)) {
    $bmp.Save((Join-Path $PWD "android/app/src/main/res/mipmap-$($icons[$size])/ic_launcher.png"),[Drawing.Imaging.ImageFormat]::Png)
  }
  if($size -eq 192){$bmp.Save((Join-Path $PWD 'assets/orbit.png'),[Drawing.Imaging.ImageFormat]::Png)}
  $stream=[IO.MemoryStream]::new()
  $bmp.Save($stream,[Drawing.Imaging.ImageFormat]::Png)
  $images+=@{width=[byte]($size%256);bytes=$stream.ToArray()}
  $stream.Dispose()
  $g.Dispose()
  $bmp.Dispose()
}
$writer=[IO.BinaryWriter]::new([IO.File]::Create((Join-Path $PWD 'windows/runner/resources/app_icon.ico')))
$writer.Write([int16]0)
$writer.Write([int16]1)
$writer.Write([int16]$images.Count)
$offset=6+16*$images.Count
foreach($img in $images){
  $writer.Write($img.width)
  $writer.Write($img.width)
  $writer.Write([int16]0)
  $writer.Write([int16]1)
  $writer.Write([int16]32)
  $writer.Write([int32]$img.bytes.Length)
  $writer.Write([int32]$offset)
  $offset+=$img.bytes.Length
}
foreach($img in $images){$writer.Write($img.bytes)}
$writer.Dispose()

