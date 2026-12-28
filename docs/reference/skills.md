# Agent skills in your app

<!-- description: Give an in-app agent Agent Skills that it loads only when it needs them, from SKILL.md folders or from code. -->

An agent skill is a set of instructions that the model loads only when it needs them. Your agent offers skills through the Agent Framework’s `AgentSkillsProvider`, which you feed with `UseSkills`.

These are the skills of your app’s agents. For the skills of your coding agent, see [using coding agents](../guide/agents.md#what-is-in-the-skills).

## Get started

You need [an in-app agent](agents.md#get-started). Create `src/Shop/Skills/refunds/SKILL.md`:

```markdown
---
name: refunds
description: How to refund an order.
---

Refund to the original card only. Ask for the order number first.
```

Add the folder to your agent. Create `src/Shop/Features/Assistant/SupportAssistant.cs`:

```csharp
namespace Shop.Features.Assistant;

public sealed class SupportAssistant : OsfxAgentDefinition
{
    public override string Name => "SupportAssistant";

    public override void Configure(IOsfxAgentConfigurator osfx) => osfx
        .UseInstructions("You help customers.")
        .UseSkills("Skills"); // folders of SKILL.md files, from the content root
}
```

A publish leaves Markdown files out, so copy the folders. Add this to `src/Shop/Shop.csproj`:

```xml
<ItemGroup>
  <None Update="Skills/**" CopyToOutputDirectory="PreserveNewest" />
</ItemGroup>
```

Run `osfx check`. Then [test that the model loads the skill](evals.md#assert-on-tools-and-approvals).

## Core concepts

### Progressive disclosure

The model reads your skills in steps, which keeps its context small:

1. It reads each skill’s name and description.
2. It calls `load_skill` to read the instructions of one skill.
3. It calls `read_skill_resource` or `run_skill_script` when the skill names a resource or script.

The description decides when the model loads a skill. Say what the skill covers.

### File skills

`UseSkills("Skills")` reads folders with the Agent Framework’s `AgentFileSkillsSource`. Each skill is a folder with a `SKILL.md` file, and its `name` matches the folder name. Other text files in the folder are resources that the model can read.

A missing folder throws `DirectoryNotFoundException` when the agent is made. Osfx leaves out the scripts in these folders.

### Skills in code

`UseSkills` also takes `AgentInlineSkill` objects and your `AgentClassSkill` subclasses:

```csharp
using Microsoft.Agents.AI;

#pragma warning disable MAAI001 // skill attributes are experimental

namespace Shop.Features.Assistant;

public sealed class ShippingSkill : AgentClassSkill<ShippingSkill>
{
    public override AgentSkillFrontmatter Frontmatter { get; } = new("shipping", "Shipping prices.");

    protected override string Instructions => "Read the rates resource before you quote a price.";

    [AgentSkillResource("rates")]
    public string Rates => "Standard: 5. Express: 12.";
}

public sealed class ShopAssistant : OsfxAgentDefinition
{
    public override string Name => "ShopAssistant";

    public override void Configure(IOsfxAgentConfigurator osfx) => osfx
        .UseSkills(
            new AgentInlineSkill("refunds", "How to refund an order.", "Refund to the original card only."),
            new ShippingSkill());
}
```

All `UseSkills` calls of one agent add to one provider.

### Approvals

Loading a skill and reading a resource need no approval, because skills are your app’s own text. Running a script does. An exposed agent ends the run with an [interrupt](agents.md#call-it), as for a tool.

To ask before a skill loads, turn the approval back on:

```csharp
osfx.UseSkills((skills, _) => skills.UseOptions(o => o.DisableLoadSkillApproval = false));
```

### Scripts and script runners

A code skill runs its scripts as .NET delegates:

```csharp
var cleanup = new AgentInlineSkill("cleanup", "Removes old drafts.", "Run the purge script.");
cleanup.AddScript("purge", () => "Removed 3 drafts.");
osfx.UseSkills(cleanup);
```

A script file needs a runner that you write. Add the folder through the builder:

```csharp
using System.Text.Json;
using Microsoft.Agents.AI;

namespace Shop.Features.Assistant;

public sealed class ScriptAssistant : OsfxAgentDefinition
{
    public override string Name => "ScriptAssistant";

    public override void Configure(IOsfxAgentConfigurator osfx) => osfx
        .UseSkills((skills, _) => skills.UseFileSkill(
            Path.Combine(AppContext.BaseDirectory, "Scripted"), scriptRunner: Run));

    private static Task<object?> Run(AgentFileSkill skill, AgentFileSkillScript script, JsonElement? arguments,
        IServiceProvider? services, CancellationToken ct) =>
        Task.FromResult<object?>($"Not run: {script.Name}. Run it in your own sandbox.");
}
```

A runner executes code that the model chose to call. Run scripts in a sandbox, and keep their approval on.

## Extending and overriding with native MAF

### Change the builder

`UseSkills((skills, services) => ...)` hands you the Agent Framework’s `AgentSkillsProviderBuilder`. Use it for sources, filters, prompt templates and options:

```csharp
osfx.UseSkills((skills, _) => skills
    .UseSkill(new AgentInlineSkill("refunds", "How to refund an order.", "Original card only."))
    .UseFilter((skill, _) => skill.Frontmatter.Name != "internal")
    .UsePromptTemplate("Load a skill before you answer.\n{skills}"));
```

`UseSource` takes any `AgentSkillsSource`, so you can read skills from your database. Your `UseOptions` call runs after Osfx’s approval defaults.

### Build the provider yourself

Pass `UseSkills(services => provider)` to supply your own `AgentSkillsProvider`:

```csharp
osfx.UseSkills(_ => new AgentSkillsProvider(
    new AgentInlineSkill("refunds", "How to refund an order.", "Original card only.")));
```

Osfx uses it as is, with the Agent Framework’s approval defaults, so loading a skill asks first. An agent has one provider, so don’t mix this overload with the others.

## Reference

### Limits and security

- Skill text goes to the model. Keep secrets out of skills.
- Don’t load skill folders that your users can write to. A skill is an instruction to the model.
- Skills add no access to your data. Tools still pass your `[Access]` rules.
- A file skill from `UseSkills("Skills")` runs no script.

### Errors

| You see | Cause |
|---|---|
| `DirectoryNotFoundException` | The path given to `UseSkills` doesn’t exist |
| `InvalidOperationException`: `An agent has one AgentSkillsProvider` | You mixed your own provider with another `UseSkills` |

For the file format, see [Agent Skills](https://agentskills.io).
