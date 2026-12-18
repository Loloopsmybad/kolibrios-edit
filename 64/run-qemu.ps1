$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$img = Join-Path $root 'build\os.img'
if (-not (Test-Path $img)) {
    Push-Location $root
    py build.py
    Pop-Location
}
& 'C:\Program Files\qemu\qemu-system-x86_64.exe' -drive "format=raw,if=ide,file=$img" -m 128 -vga std
