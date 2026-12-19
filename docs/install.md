# Install

<!-- description: Install the osfx command with a script or as a .NET tool, check it, pin or remove it, and see what the script changes. -->

Put the `osfx` command on your machine.

## What you need

| | For |
|---|---|
| [.NET 11 SDK](https://dotnet.microsoft.com/download) | Everything |
| Docker or OrbStack, and the [Aspire CLI](https://aspire.dev) | `aspire run`: the app with Postgres |
| Node 22.18+ and pnpm | Only with `--frontend react` |

## 1. Run one of these

macOS and Linux:

```bash
curl -fsSL https://raw.githubusercontent.com/iosama/osfx-cli/main/install.sh | bash
```

Windows PowerShell:

```powershell
irm https://raw.githubusercontent.com/iosama/osfx-cli/main/install.ps1 | iex
```

Or, as a .NET tool on any system:

```bash
dotnet tool install -g Osfx.Cli --prerelease
```

## 2. Add it to your PATH

Only on macOS and Linux, and only with the script. The script does not edit your shell profile. It prints the line to add:

```bash
echo 'export PATH="$HOME/.osfx/bin:$PATH"' >> ~/.zshrc    # or ~/.bashrc
```

Then open a new terminal. On Windows the script adds the folder to your user PATH; open a new terminal too.

## 3. Check it

```bash
osfx --version
```

It prints the version. Next: [Getting started](getting-started.md).

## If it fails

| You see | Do |
|---|---|
| `osfx: command not found` | Do step 2, or run `~/.osfx/bin/osfx` |
| `checksum mismatch` | Nothing was installed. Run the script again |
| `osfx builds apps with the .NET 11 SDK, which isn't installed` | Install the SDK. `dotnet --list-sdks` should show an 11.x version |

## Update, pin or remove

```bash
osfx update self
```

A specific version:

```bash
curl -fsSL https://raw.githubusercontent.com/iosama/osfx-cli/main/install.sh | bash -s -- --version 0.6.21-preview
```

Remove:

```bash
curl -fsSL https://raw.githubusercontent.com/iosama/osfx-cli/main/install.sh | bash -s -- --uninstall
```

On Windows, add `-Version` or `-Uninstall`; see the top of `install.ps1`. Uninstalling removes the `.osfx` folder. On macOS and Linux, remove the PATH line you added. A .NET tool is removed with `dotnet tool uninstall -g Osfx.Cli`.

## What the script does

`install.sh` and `install.ps1` are short, and public: [install.sh](https://github.com/iosama/osfx-cli/blob/main/install.sh), [install.ps1](https://github.com/iosama/osfx-cli/blob/main/install.ps1). Read them before you run them. `https://osfx.dev/install` and `https://osfx.dev/install.ps1` are copies, made when the site is built. Use the GitHub address if you want to be sure which file you get.

1. It picks the newest release of [iosama/osfx-cli](https://github.com/iosama/osfx-cli/releases), or the one you name. Every Osfx version is a pre-release, so it reads the release list instead of GitHub's "latest".
2. It downloads the archive for your system (`osx`, `linux` or `win`; `x64` or `arm64`) and `SHA256SUMS` from that release.
3. It compares the archive's SHA-256 with `SHA256SUMS`. If they differ, it stops and installs nothing.
4. It unpacks `osfx` into `~/.osfx/bin` (Windows: `%USERPROFILE%\.osfx\bin`). `OSFX_HOME` changes the folder.
5. It tells you if the .NET 11 SDK is missing. It never installs the SDK.

| It changes | macOS and Linux | Windows |
|---|---|---|
| Files | `~/.osfx/bin/osfx` | `%USERPROFILE%\.osfx\bin\osfx.exe` |
| PATH | Nothing | Adds the folder to your user PATH |
| Needs admin rights | No | No |
| Other software | None | None |

**The checksum** comes from the same release as the archive. It catches a damaged or half-finished download. It does not protect you if the release itself were replaced. For that, use the .NET tool, which installs from [NuGet.org](https://www.nuget.org/packages/Osfx.Cli).

**Data:** the scripts send nothing besides the downloads from GitHub. The `osfx` command can send anonymous usage statistics, but only after you say yes. See [Telemetry](reference/telemetry.md).
