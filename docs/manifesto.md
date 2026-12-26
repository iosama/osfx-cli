# Manifesto

These are the principles behind Osfx’s decisions. They explain what the build checks for you and what Osfx won’t do.

**A rule that matters should fail the build.** Wiki pages get skipped and reviews miss things. If forgetting a line can show one user another user’s data, the compiler should stop you and tell you the line.

**One obvious way.** One endpoint, one class, one file. No time spent choosing between five good patterns, and no hunting for which one this project chose.

**The platform first.** Osfx is ASP.NET Core, Entity Framework (EF) Core and Aspire with decisions made. If the platform already does it, Osfx configures and guards it. Everything underneath stays within reach.

**Closed by default.** Opening something up is a decision you can see in the code.

**The contract is the product.** Clients depend on your API, not your classes. The OpenAPI document and the error codes should be complete and true.

**Boring parts, done once.** Sign-in, jobs, files, mail and tenancy are not why your app exists.

**Written for people and agents.** Conventions that are few, written down and checked by the compiler help whoever writes the code, including a coding agent.

**An agent is just another caller.** Letting AI use your API shouldn’t mean writing it twice, or trusting a prompt to keep data apart.

**What we won’t do.** No repositories over EF Core, no mediator, no layered project set to fill in. No hiding the platform.
