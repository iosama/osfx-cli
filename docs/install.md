# Install

<!-- description: Install the osfx command with a script or as a .NET tool, check it, pin or remove it, and see what the script changes. -->

Put the `osfx` command on your machine with an install script or as a .NET tool. Then check that it runs.

## What you need

What you install depends on what you run:

| Tool | Needed for |
|---|---|
| [.NET 11 SDK](https://dotnet.microsoft.com/download) | Everything |
| Docker or OrbStack, and the [Aspire CLI](https://aspire.dev) | `aspire run`: the app with Postgres |
| Node 22.18+ and pnpm | Only with `--frontend react` |

## 1. Run one of these

Pick the command for your system. On macOS and Linux, run:

```bash
curl -fsSL https://raw.githubusercontent.com/iosama/osfx-cli/main/install.sh | bash
```

In Windows PowerShell, run:

```powershell
irm https://raw.githubusercontent.com/iosama/osfx-cli/main/install.ps1 | iex
```

Or install it as a .NET tool on any system:

```bash
dotnet tool install -g Osfx.Cli --prerelease
```

## 2. Add it to your PATH

Do this step on macOS and Linux. The script doesn’t edit your shell profile. It prints the line to add for your shell:

| Shell | Line |
|---|---|
| zsh (macOS default) | `echo 'export PATH="$HOME/.osfx/bin:$PATH"' >> ~/.zshrc` |
| bash on Linux | `echo 'export PATH="$HOME/.osfx/bin:$PATH"' >> ~/.bashrc` |
| bash on macOS | `echo 'export PATH="$HOME/.osfx/bin:$PATH"' >> ~/.bash_profile` |
| fish | `fish_add_path ~/.osfx/bin` |

A .NET tool lives in `~/.dotnet/tools` instead. Add that folder the same way if `dotnet` says it is not on your PATH.

Then open a new terminal. On Windows the script adds the folder to your user PATH, so you only open a new terminal.

## 3. Check it

```bash
osfx --version
```

The command prints the version. Next, follow [Getting started](getting-started.md).

## If it fails

Find your message in the table and follow the fix:

| You see | Do |
|---|---|
| `osfx: command not found` | Do step 2, or run `~/.osfx/bin/osfx` |
| `checksum mismatch` | Nothing was installed. Run the script again |
| `was unpacked but does not run` | On a minimal Linux image, install ICU: `apt-get install libicu-dev` |
| `no binary for musl Linux` | On Alpine, install it as a .NET tool |
| `You must install .NET` from a .NET tool | .NET is not in its default folder. Set `DOTNET_ROOT` to the folder that holds `dotnet` |
| `osfx builds apps with the .NET 11 SDK, which isn't installed` | Install the SDK. `dotnet --list-sdks` should show an 11.x version |

## Update, pin or remove

You can update `osfx` in place, install a specific version or uninstall it. To update to the newest version, run:

```bash
osfx update self
```

To install a specific version, pass it to the script:

```bash
curl -fsSL https://raw.githubusercontent.com/iosama/osfx-cli/main/install.sh | bash -s -- --version 0.6.21-preview
```

To uninstall, run:

```bash
curl -fsSL https://raw.githubusercontent.com/iosama/osfx-cli/main/install.sh | bash -s -- --uninstall
```

On Windows, pass `-Version` or `-Uninstall`. The top of `install.ps1` shows how. Uninstalling removes the `.osfx` folder.

On macOS and Linux, also remove the PATH line you added. To remove a .NET tool, run `dotnet tool uninstall -g Osfx.Cli`.

## What the script does

`install.sh` and `install.ps1` are short, and public: [install.sh](https://github.com/iosama/osfx-cli/blob/main/install.sh), [install.ps1](https://github.com/iosama/osfx-cli/blob/main/install.ps1). Read them before you run them.

`https://osfx.dev/install` and `https://osfx.dev/install.ps1` are copies, made when the site is built. Use the GitHub address if you want to be sure which file you get. The script works in this order:

1. It picks the newest release of [iosama/osfx-cli](https://github.com/iosama/osfx-cli/releases), or the one you name. Every Osfx version is a pre-release, so it reads the release list instead of GitHub’s “latest”.
2. It downloads the archive for your system (`osx`, `linux` or `win`; `x64` or `arm64`) and `SHA256SUMS` from that release.
3. It compares the archive’s SHA-256 with `SHA256SUMS`. If they differ, it stops and installs nothing.
4. It unpacks `osfx` into `~/.osfx/bin` (Windows: `%USERPROFILE%\.osfx\bin`). `OSFX_HOME` changes the folder.
5. It tells you if the .NET 11 SDK is missing. It never installs the SDK.

| It changes | macOS and Linux | Windows |
|---|---|---|
| Files | `~/.osfx/bin/osfx` | `%USERPROFILE%\.osfx\bin\osfx.exe` |
| PATH | Nothing | Adds the folder to your user PATH |
| Needs admin rights | No | No |
| Other software | None | None |

**The checksum** comes from the same release as the archive. It catches a damaged or half-finished download. It doesn’t protect you if someone replaced the release itself. For that, use the .NET tool, which installs from [NuGet.org](https://www.nuget.org/packages/Osfx.Cli).

**Data:** the scripts send nothing besides the downloads from GitHub. The `osfx` command can send anonymous usage statistics, but only after you say yes. See [Telemetry](reference/telemetry.md).
