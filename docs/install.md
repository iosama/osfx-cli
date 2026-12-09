# What the install script does

`install.sh` (macOS, Linux) and `install.ps1` (Windows) put the `osfx` command on your machine. They are short, and the source is public: [install.sh](https://github.com/iosama/osfx-cli/blob/main/install.sh) and [install.ps1](https://github.com/iosama/osfx-cli/blob/main/install.ps1). Read them before you run them.

`https://osfx.dev/install` and `https://osfx.dev/install.ps1` are copies of the same two files, made when the site is built. Use the GitHub address if you want to be sure which file you get.

## Steps

1. It picks the newest release of [iosama/osfx-cli](https://github.com/iosama/osfx-cli/releases) (or the one you name with `--version`). Every Osfx version is a pre-release, so it looks at the release list instead of GitHub's "latest".
2. It downloads the archive for your system (`osx`, `linux` or `win`; `x64` or `arm64`) and the `SHA256SUMS` file from that release.
3. It compares the archive's SHA-256 with the one in `SHA256SUMS`. If they differ, it stops and installs nothing.
4. It unpacks `osfx` into `~/.osfx/bin` (Windows: `%USERPROFILE%\.osfx\bin`). `OSFX_HOME` changes the folder.
5. It tells you if the .NET 11 SDK is missing. It never installs the SDK.

## What it changes

| | macOS and Linux | Windows |
|---|---|---|
| Files | `~/.osfx/bin/osfx` | `%USERPROFILE%\.osfx\bin\osfx.exe` |
| PATH | Nothing. It prints the line to add to your shell profile | Adds the folder to your user PATH |
| Needs admin rights | No | No |
| Other software | None | None |

## What the checksum does and doesn't prove

`SHA256SUMS` comes from the same release as the archive. The check catches a damaged or half-finished download. It does not protect you if the release itself were replaced. For that, use the .NET tool below, or read the script and download the archive yourself.

## Without a script

```bash
dotnet tool install -g Osfx.Cli --prerelease
```

This installs from [NuGet.org](https://www.nuget.org/packages/Osfx.Cli). It needs the .NET 11 SDK.

## Pin a version, or remove it

```bash
curl -fsSL https://raw.githubusercontent.com/iosama/osfx-cli/main/install.sh | bash -s -- --version 0.5.11-preview
curl -fsSL https://raw.githubusercontent.com/iosama/osfx-cli/main/install.sh | bash -s -- --uninstall
```

On Windows, add `-Version` or `-Uninstall`; see the top of `install.ps1`. Uninstalling removes the `osfx` folder. Remove the PATH line you added yourself.

## Does it send anything?

The scripts send nothing besides the downloads from GitHub. The `osfx` command can send anonymous usage statistics, but only after you say yes. See [Telemetry](reference/telemetry.md).
