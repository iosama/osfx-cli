# Mail

<!-- description: Send mail over SMTP from a message handler, see it locally with Mailpit, and test it with RecordingMailer. -->

Send a mail after a request, with retries, and prove it in a test with Osfx’s mail module.

**You need:** an app from `osfx new Shop` (with identity).

## 1. Add mail and messaging

One command adds both modules:

```bash
osfx add mail messaging
```

`Program.cs` gets the messaging line, and generated `AddOsfxModules()` wires up mail:

```csharp
builder.AddOsfxModules(); // includes Mail when the package is referenced
builder.AddOsfxMessaging<AppDb>(Database.ConnectionName);
```

You get an `IMailer`, and ASP.NET Core Identity sends its confirmation and password reset mail through it. `osfx add mail` also turns password reset back on.

## 2. Send from a handler

`SendAsync` waits for the mail server and throws when it fails. So send from a [message handler](messaging.md), which Osfx retries, not from an endpoint.

`src/Shop/Features/Notes/SendNoteMail.cs`:

```csharp
using Wolverine.Attributes;

namespace Shop.Features.Notes;

public sealed record NoteMailRequested(string Email, string Title);

[WolverineHandler]
public static class SendNoteMail
{
    public static Task Handle(NoteMailRequested message, IMailer mail, CancellationToken ct) =>
        mail.SendAsync(new Email(message.Email, "Your note", message.Title), ct);
}
```

## 3. Publish from an endpoint

The endpoint publishes the message through the outbox, in `src/Shop/Features/Notes/MailNote.cs`:

```csharp
using System.Security.Claims;
using Microsoft.AspNetCore.Http.HttpResults;
using Microsoft.EntityFrameworkCore;
using Shop.Data;
using Wolverine.EntityFrameworkCore;

namespace Shop.Features.Notes;

[Endpoint("POST", "/notes/{id:guid}/mail")]
[Access(Access.Authenticated)]
public static class MailNote
{
    public static async Task<Results<Accepted, NotFound>> Handle(
        Guid id, IDbContextOutbox<AppDb> outbox, ClaimsPrincipal user, CancellationToken ct)
    {
        var title = await outbox.DbContext.Notes.OwnedBy(user).Where(n => n.Id == id)
            .Select(n => n.Title).FirstOrDefaultAsync(ct);
        var email = user.FindFirstValue(ClaimTypes.Email);
        if (title is null || email is null)
            return TypedResults.NotFound();

        await outbox.PublishAsync(new NoteMailRequested(email, title));
        await outbox.SaveChangesAndFlushMessagesAsync(ct);
        return TypedResults.Accepted((string?)null);
    }
}
```

The address comes from the signed-in user, never from the request body or URL.

## Tests

`RecordingMailer` keeps the mail your app would’ve sent. Register it in `tests/Shop.Tests/TestApp.cs` (needs `using Microsoft.Extensions.DependencyInjection;`):

```csharp
public RecordingMailer Mail { get; } = new();

protected override void ConfigureServices(IServiceCollection services) =>
    services.AddSingleton<IMailer>(Mail);
```

Then add `tests/Shop.Tests/Features/Notes/MailNoteTests.cs`:

```csharp
using System.Security.Claims;

namespace Shop.Tests.Features.Notes;

public class MailNoteTests(TestApp app) : IClassFixture<TestApp>
{
    private sealed record Note(Guid Id);

    [Fact]
    public async Task A_note_is_mailed_to_its_owner()
    {
        var client = app.ClientAs((ClaimTypes.NameIdentifier, "ana"), (ClaimTypes.Email, "ana@example.com"));
        var created = await client.PostAsJsonAsync(Routes.CreateNote(), new { title = "Hi" });
        var id = (await created.Content.ReadFromJsonAsync<Note>())!.Id;

        await app.Services.WaitForMessages(() => client.PostAsync(Routes.MailNote(id), null));

        var sent = Assert.Single(app.Mail.Sent, m => m.To == "ana@example.com");
        Assert.Equal("Your note", sent.Subject);
    }
}
```

`WaitForMessages` returns after the handler ran. Identity’s mail isn’t a message: it goes out after the response, so wait until it shows up in `Mail.Sent`.

Run the check:

```bash
osfx check
```

With `dotnet run` and no mail server, a call to the endpoint logs `No mail server, so not sent. To: ...`.

## Where it goes

`ConnectionStrings:mail` and the environment decide what happens to each mail:

| `ConnectionStrings:mail` | Development, Testing | Anywhere else |
|---|---|---|
| Not set | Written to the log | The app refuses to start |
| `Endpoint=smtp://host:587;Username=u;Password=p` | Sent | Sent; `Osfx:Mail:From` required |
| `Endpoint=smtps://host:465;...` | Sent over TLS from the start | Same |

```json
{ "Osfx": { "Mail": { "From": "Shop <no-reply@example.com>" } } }
```

Without a port, `smtp` uses 587 and `smtps` uses 465. With a username, Osfx requires STARTTLS, so it never sends a password unencrypted. Without one, `smtp://` uses TLS only if the server offers it.

Amazon SES, Postmark, SendGrid, Resend and Mailgun accept SMTP. For a provider you’d rather call over HTTP, implement `IMailer` and register it before `builder.AddOsfxMail()`. Outside Development and Testing, startup still asks for `ConnectionStrings:mail` (an `smtp://` or `smtps://` endpoint) and `Osfx:Mail:From`.

## Common errors

The app stops at startup when mail settings are missing or wrong:

| Startup says | Fix |
|---|---|
| `No mail server: set ConnectionStrings:mail.` | Set it outside Development and Testing |
| `Set Osfx:Mail:From, the address mail is sent from.` | Set the sender |
| `ConnectionStrings:mail needs Endpoint=smtp://host:port or smtps://host:port.` | Fix the `Endpoint` part |

## Identity’s mail

Osfx sends Identity’s mail after the response. So “forgot password” answers the same, and as fast, whether or not the account exists.

Osfx tries each mail three times and holds it in memory only. A restart loses unsent mail, and the user has to ask again. The queue holds 1000 messages and drops new ones when it’s full.

For your own wording, register an `IEmailSender<AppUser>`. Identity calls yours inside the request, so publish a message instead of waiting for a mail server there.

## See it locally with Aspire

For an inbox in the browser, use [Mailpit](https://mailpit.axllent.org/) through `Osfx.Mail.Hosting`. `osfx add mail` wires it up:

```csharp
var mail = builder.AddOsfxMail();
api.WithOsfxMail(mail);
```

`api` is your API project’s resource. In a file-based AppHost add `#:package Osfx.Mail.Hosting`. Run `aspire run` and open the `mail-server` link in the dashboard.

## Limits

Plan around these limits:

- Delivery is at least once: a retry can send a message twice.
- There are no templates or attachments. Text is a C# string. If you put user input into `Email.Html`, encode it (`HtmlEncoder.Default.Encode`).
