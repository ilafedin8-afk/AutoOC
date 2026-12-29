# AutoOC 1.0

[Русская документация](README-RU.md)

AutoOC is a macOS utility for building and checking copies of an OpenCore EFI, identifying hardware, finding suitable kernel extensions and diagnosing Hackintosh issues. It is not a GPU driver or a guarantee that a configuration will boot.

## Downloads

Choose the package for your operating system from [Releases](https://github.com/ilafedin8-afk/AutoOC/releases). Each release asset includes a SHA-256 checksum in `SHA256SUMS`.

| macOS | Minimum OS | Architecture | Interface |
|---|---|---|---|
| High Sierra | 10.13 | Intel | Legacy WebKit / AppKit |
| Mojave | 10.14 | Intel | Legacy WebKit / AppKit |
| Catalina | 10.15 | Intel | Native SwiftUI |
| Big Sur | 11 | Intel, ARM64 | Native SwiftUI |
| Monterey | 12 | Intel, ARM64 | Native SwiftUI |
| Ventura | 13 | Intel, ARM64 | Native SwiftUI |
| Sonoma | 14 | Intel, ARM64 | Native SwiftUI |
| Sequoia | 15 | Intel, ARM64 | Native SwiftUI |
| Tahoe | 26 | Intel, ARM64 | Native SwiftUI / Liquid Glass |

Python 3.9+ is required for the EFI and hardware Python backend. Use a compatible Python from its official source or Command Line Tools. The apps are signed ad hoc; the PKGs are not Developer ID signed or notarized. Do not disable system security to install them.

## What it can do
- Select and validate kexts, SSDT and DeviceProperties; create a separate EFI copy.
- Inspect PCIe, USB, ACPI, and available graphics APIs; suggest alternative kexts.
- Download tools from official sources, save hashes, and display instructions.
- Advanced plist editor, ocvalidate, reports in TXT / Markdown / RTF, disk scans.
- Sleep Doctor: diagnose sleep and prepare reversible scripts; nothing changes automatically.
- Optional bounded CPU, RAM (64 MiB) and Metal tests (5–30 s), thermal-state cutoff.
- Search and automatic language selection; 100 locale resources, most partial.

Back up your EFI and use a test USB. Only run stress tests after saving work. The Intel sleep workaround disables deep sleep/hibernation and may increase battery drain; do not use it unless appropriate for the problem. Apple Silicon is useful for diagnostics and editing an EFI intended for an Intel PC, not for injecting x86 kexts into an M Mac.

## Build and verification
The full source archive (including language files) is also attached to the release. The build script regenerates the language folder if needed.
Run `bash build_matrix.sh all` with Xcode and Python 3.9+. All nine deployment targets and signatures were checked. EFI unit tests and the legacy bridge fixture passed; Intel Metal compute was tested on a Dell running Tahoe. Three interface variants launched there. Actual High Sierra–Sonoma and Apple Silicon runtime verification is still pending. Treat 1.0 as an experimental release.

## Roadmap
A separate Windows edition is planned, using Visual Studio, with Windows-specific system diagnostics and EFI tools. No Windows binaries are included yet.

[Version history](CHANGELOG.md)

