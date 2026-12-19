# Mail

<!-- description: Send mail over SMTP from a message handler, see it locally with Mailpit, and test it with RecordingMailer. -->

Send a mail after a request, with retries, and prove it in a test.

**You need:** an app from `osfx new Shop` (with identity).

## 1. Add mail and messaging

```bash
osfx add mail messaging
```

`Program.cs` gets:

```csharp
builder.AddOsfxMail();
builder.AddOsfxMessaging<AppDb>(Database.ConnectionName);
```

You get an `IMailer`, and ASP.NET Core Identity's confirmation and password reset mail goes through it. `osfx add mail` also turns password reset back on.

## 2. Send from a handler

`SendAsync` waits for the mail server and throws when it fails. So send from a [message handler](messaging.md), which is retried, not from an endpoint.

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

`src/Shop/Features/Notes/MailNote.cs`:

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

The address comes from the signed-in user, never from the request.

## Tests

`RecordingMailer` keeps what would have been sent. Register it in `tests/Shop.Tests/TestApp.cs` (needs `using Microsoft.Extensions.DependencyInjection;`):

```csharp
public RecordingMailer Mail { get; } = new();

protected override void ConfigureServices(IServiceCollection services) =>
    services.AddSingleton<IMailer>(Mail);
```

`tests/Shop.Tests/Features/Notes/MailNoteTests.cs`:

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

`WaitForMessages` returns after the handler ran. Identity's mail is not a message: it goes out after the response, so wait until it shows up in `Mail.Sent`.

```bash
osfx check
```

With `dotnet run` and no mail server, a call to the endpoint logs `No mail server, so not sent. To: ...`.

## Where it goes

| `ConnectionStrings:mail` | Development, Testing | Anywhere else |
|---|---|---|
| Not set | Written to the log | The app refuses to start |
| `Endpoint=smtp://host:587;Username=u;Password=p` | Sent | Sent; `Osfx:Mail:From` required |
| `Endpoint=smtps://host:465;...` | Sent over TLS from the start | Same |

```json
{ "Osfx": { "Mail": { "From": "Shop <no-reply@example.com>" } } }
```

Without a port, `smtp` uses 587 and `smtps` uses 465. With a username, STARTTLS is required: a password is never sent unencrypted. Without one, `smtp://` uses TLS only if the server offers it.

Most providers (Amazon SES, Postmark, SendGrid, Resend, Mailgun) accept SMTP. For one that you'd rather call over HTTP, implement `IMailer` and register it before `builder.AddOsfxMail()`. Outside Development and Testing, startup still asks for `ConnectionStrings:mail` (an `smtp://` or `smtps://` endpoint) and `Osfx:Mail:From`.

## Common errors

| Startup says | Fix |
|---|---|
| `No mail server: set ConnectionStrings:mail.` | Set it outside Development and Testing |
| `Set Osfx:Mail:From, the address mail is sent from.` | Set the sender |
| `ConnectionStrings:mail needs Endpoint=smtp://host:port or smtps://host:port.` | Fix the `Endpoint` part |

## Identity's mail

It is sent after the response, so "forgot password" answers the same, and as fast, whether or not the account exists. It is tried three times and held in memory only: a restart loses what hasn't gone, and the user asks again. The queue holds 1000 messages; when it is full, new ones are dropped.

For your own wording, register an `IEmailSender<AppUser>`. Yours is called inside the request, so don't wait for a mail server there: publish a message.

## See it locally with Aspire

For an inbox in the browser, use [Mailpit](https://mailpit.axllent.org/). `osfx add mail` writes it into the AppHost. By hand:

```csharp
var mailpit = builder.AddContainer("mail-server", "axllent/mailpit", "v1.34.1")
    .WithEndpoint(targetPort: 1025, name: "smtp", scheme: "smtp")
    .WithHttpEndpoint(targetPort: 8025, name: "http")
    .WithHttpHealthCheck("/readyz", endpointName: "http");
var mail = builder.AddConnectionString("mail", Aspire.Hosting.ApplicationModel.ReferenceExpression.Create($"Endpoint={mailpit.GetEndpoint("smtp")}"));

api.WithReference(mail).WaitFor(mailpit);
```

`api` is your API project's resource. Run `aspire run` and open the `mail-server` link in the dashboard.

## Limits

- Delivery is at least once: a retry can send a message twice.
- No templates or attachments. Text is a C# string. If you put user input into `Email.Html`, encode it (`HtmlEncoder.Default.Encode`).
