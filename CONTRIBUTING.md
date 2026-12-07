# Contributing to Osfx

Thanks for your interest. The source isn't public yet, so what you can do today is:

- **Report a bug or a rough edge** in the tool, the packages, the docs or the agent skills: open an issue. The best reports include `osfx --version`, the command you ran and the output.
- **Suggest a change** to the docs or the skills: open an issue or a pull request against `docs/` or `plugin/` in this repository.

Pull requests that change code can be accepted once the source is public. Until then, an issue that describes the problem is the most useful thing.

## Daily builds

Every change on `main` is published as `0.5.N-daily` to a private feed, so you can try it before it is released. You need access to that feed and the [GitHub CLI](https://cli.github.com), signed in (`gh auth login`).

```bash
curl -fsSL https://raw.githubusercontent.com/iosama/osfx-cli/main/scripts/setup.sh | bash
```

A daily `osfx` is a .NET tool, and the apps it creates restore from the private feed. If you also installed the released version with `install.sh`, whichever comes first on your PATH runs; `osfx --version` says which.

<details>
<summary>Windows, or setting up the daily feed by hand</summary>

Create a classic token at <https://github.com/settings/tokens> with only the `read:packages` permission. Then:

```powershell
dotnet nuget add source https://nuget.pkg.github.com/iosama/index.json --name osfx --username <github-user> --password <token> --store-password-in-clear-text
dotnet tool update -g Osfx.Cli --prerelease
osfx --version
```

Keep the source name `osfx`: the `nuget.config` in an app made by a daily build refers to it by that name and contains no token. The token is stored in your user NuGet config. In CI, add the same source from two secrets.

</details>

To leave the daily channel, run `dotnet tool uninstall -g Osfx.Cli` and [install the release](README.md#get-started). If a restore of a `-daily` version fails with `NU1101` or 401, run the setup script again; it refreshes the login.

## Sign-off (DCO)

Contributions are made under the [Apache-2.0 license](LICENSE). Add a `Signed-off-by` line to each commit (`git commit -s`) to confirm the [Developer Certificate of Origin](https://developercertificate.org/): that you wrote the change or have the right to submit it under this license.

## Ground rules

- Be kind; see the [code of conduct](CODE_OF_CONDUCT.md).
- Docs stay short: one page per topic, examples over prose.
- Error codes, analyzer IDs and route names are public contracts. Fixes never repurpose one.
