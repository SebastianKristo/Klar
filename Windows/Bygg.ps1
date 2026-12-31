$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
rustc --edition 2021 ../Core/portable.rs --crate-type cdylib --target x86_64-pc-windows-msvc -C linker=rust-lld -C link-arg=/NOENTRY -C panic=abort -C opt-level=3 -C lto -C link-arg=/NODEFAULTLIB -C strip=symbols -o klar_core.dll
if ($LASTEXITCODE -ne 0) { throw 'Rust-bygging mislyktes.' }
rustc --edition 2021 ../Core/cache_windows.rs --target x86_64-pc-windows-msvc -C linker=rust-lld -C link-arg=/ENTRY:klar_start -C link-arg=/SUBSYSTEM:WINDOWS -C panic=abort -C opt-level=3 -C lto -C link-arg=/NODEFAULTLIB -C strip=symbols -o KlarMemory.exe
if ($LASTEXITCODE -ne 0) { throw 'Bygging av KlarMemory mislyktes.' }
dotnet publish Klar.csproj -c Release -r win-x64 --self-contained true -o publish
if ($LASTEXITCODE -ne 0) { throw 'Bygging mislyktes.' }
Copy-Item LES-MEG.txt publish/
Compress-Archive -Path publish/Klar.exe,publish/klar_core.dll,publish/Klar.version,publish/LES-MEG.txt -DestinationPath ../../Klar-Windows-x64.zip -Force
