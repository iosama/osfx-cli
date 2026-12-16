# Mail

```bash
osfx add mail       # or: dotnet add src/Shop package Osfx.Mail
```

```csharp
builder.AddOsfxMail();
```

You get an `IMailer`, and ASP.NET Core Identity's confirmation and password reset mail goes through it.

## Send

Send from a [message handler](messaging.md), not from an endpoint: `SendAsync` waits for the mail server and throws when it fails, and a handler is retried.

```csharp
[WolverineHandler]
public static class SendReceipt
{
    public static Task Handle(OrderPaid message, IMailer mail, CancellationToken ct) =>
        mail.SendAsync(new Email(message.Email, "Your receipt", $"You paid {message.Total}.")
        {
            Html = null,     // optional styled version
            ReplyTo = null,
        }, ct);
}
```

Delivery is at least once: a retry can send a message twice.

Osfx has no templates or attachments. Text is a C# string; if you put user input into `Html`, encode it (`HtmlEncoder.Default.Encode`).

## Where it goes

| `ConnectionStrings:mail` | Development, Testing | Anywhere else |
|---|---|---|
| Not set | Written to the log | The app refuses to start |
| `Endpoint=smtp://host:587;Username=u;Password=p` | Sent | Sent; `Osfx:Mail:From` required |
| `Endpoint=smtps://host:465;...` | Sent over TLS from the start | Same |

With a username, STARTTLS is required: a password is never sent unencrypted. Without one, `smtp://` uses TLS only if the server offers it.

```json
{ "Osfx": { "Mail": { "From": "Shop <no-reply@example.com>" } } }
```

Most providers (Amazon SES, Postmark, SendGrid, Resend, Mailgun) accept SMTP. For one that you'd rather call over HTTP, implement `IMailer` and register it before `AddOsfxMail()`. Outside Development and Testing, startup still asks for `ConnectionStrings:mail` (an `smtp://` or `smtps://` endpoint) and `Osfx:Mail:From`.

## Identity's mail

It is sent after the response, so "forgot password" answers the same, and as fast, whether or not the account exists. It is tried three times and held in memory only: a restart loses what hasn't gone, and the user asks again.

For your own wording, register an `IEmailSender<AppUser>`.

## See it locally with Aspire

`dotnet run` writes mail to the log. For an inbox in the browser, add [Mailpit](https://mailpit.axllent.org/) to the AppHost:

```csharp
var mailpit = builder.AddContainer("mail-server", "axllent/mailpit", "v1.34.1")
    .WithEndpoint(targetPort: 1025, name: "smtp", scheme: "smtp")
    .WithHttpEndpoint(targetPort: 8025, name: "http")
    .WithHttpHealthCheck("/readyz", endpointName: "http");
var mail = builder.AddConnectionString("mail", ReferenceExpression.Create($"Endpoint={mailpit.GetEndpoint("smtp")}"));

api.WithReference(mail).WaitFor(mailpit);
```

Open the `mail-server` link in the Aspire dashboard. The same lines work in a file-based `apphost.cs`; no extra package.

## Tests

```csharp
var mail = new RecordingMailer();
var host = app.WithWebHostBuilder(b => b.ConfigureTestServices(s => s.AddSingleton<IMailer>(mail)));
// ...
Assert.Equal("Your receipt", Assert.Single(mail.Sent).Subject);
```

Handlers and Identity's mail run after the response, so wait for `mail.Sent` rather than asserting at once.
