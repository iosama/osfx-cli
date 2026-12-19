# File storage

<!-- description: Store and serve files on local disk or S3, with size and type rules, direct uploads and optional virus scanning. -->

Let a user upload a file, keep its key on your row, and hand out a link that expires. Files are private.

**You need:** an app from `osfx new Shop` with an `Order` entity that has an `OwnerId`, and `CreateOrder` (`POST /orders` with `product` and `quantity`) and `DeleteOrder` endpoints. [Build your first feature](../use-cases/first-feature.md) makes them. For the whole job on one page, see [Upload a file](../use-cases/upload-a-file.md).

## 1. Add the battery

```bash
osfx add files
```

It adds the `Osfx.Files` package, an S3 server (SeaweedFS) in the AppHost, and this line in `Program.cs`:

```csharp
builder.AddOsfxFiles();
```

You get an `IFileStore`. Without configuration it writes to `.storage/` under the app; with `ConnectionStrings:files` it uses S3 or a compatible service.

## 2. Keep the key

On `Order`:

```csharp
/// <summary>The file store's key. Never accepted from, or shown to, a client.</summary>
public string? ReceiptKey { get; set; }
```

In `AppDb.OnModelCreating`, inside `model.Entity<Order>(order => ...)`:

```csharp
order.Property(o => o.ReceiptKey).HasMaxLength(512);
```

```bash
osfx make:migration AddOrderReceipt
```

`dotnet run` uses SQLite, which does not apply migrations. Stop the app and delete the database (all local data is lost), or add the column yourself:

```bash
rm -f src/Shop/shop.db src/Shop/shop.db-*
```

To keep the data instead:

```bash
sqlite3 src/Shop/shop.db 'ALTER TABLE "Orders" ADD COLUMN "ReceiptKey" TEXT NULL;'
```

## 3. Upload and link

`src/Shop/Features/Orders/SetOrderReceipt.cs`:

```csharp
using System.Security.Claims;
using Microsoft.AspNetCore.Http.HttpResults;
using Microsoft.EntityFrameworkCore;
using Shop.Data;

namespace Shop.Features.Orders;

[Endpoint("PUT", "/orders/{id:guid}/receipt")]
[Access(Access.Authenticated)]
public static class SetOrderReceipt
{
    [Fails(422, "file_too_large", "file_type_not_allowed", "file_empty", "file_infected")]
    public static async Task<Results<Ok<ShowOrderReceipt.Response>, NotFound, ProblemHttpResult>> Handle(
        Guid id, IFormFile file, AppDb db, IFileStore files, ClaimsPrincipal user, CancellationToken ct)
    {
        // Ownership first: nothing is stored for an order that isn't the caller's.
        var order = await db.Orders.OwnedBy(user).FirstOrDefaultAsync(o => o.Id == id, ct);
        if (order is null)
            return TypedResults.NotFound();

        await using var content = file.OpenReadStream();
        var saved = await files.SaveAsync("receipts", content, file.ContentType, FileRules.Pdf(maxBytes: 1024 * 1024), ct);
        return saved switch
        {
            StoredFile stored => TypedResults.Ok(await ReplaceAsync(order, stored, db, files, ct)),
            FileRefused refused => Problem.Rule(refused.Code, refused.Detail),
        };
    }

    private static async Task<ShowOrderReceipt.Response> ReplaceAsync(
        Order order, StoredFile stored, AppDb db, IFileStore files, CancellationToken ct)
    {
        var old = order.ReceiptKey;
        order.ReceiptKey = stored.Key;
        await db.SaveChangesAsync(ct);
        // Only after the database has the new key, so a failed save leaves the old receipt in place.
        if (old is not null)
            await files.DeleteAsync(old, ct);
        return new(await files.TemporaryUrlAsync(stored.Key, ShowOrderReceipt.LinkLifetime, ct));
    }
}
```

`src/Shop/Features/Orders/ShowOrderReceipt.cs`:

```csharp
using System.Security.Claims;
using Microsoft.AspNetCore.Http.HttpResults;
using Microsoft.EntityFrameworkCore;
using Shop.Data;

namespace Shop.Features.Orders;

[Endpoint("GET", "/orders/{id:guid}/receipt")]
[Access(Access.Authenticated)]
public static class ShowOrderReceipt
{
    public static readonly TimeSpan LinkLifetime = TimeSpan.FromMinutes(5);

    /// <summary>Anyone holding the URL can download the file until it expires.</summary>
    public sealed record Response(Uri Url);

    public static async Task<Results<Ok<Response>, NotFound>> Handle(
        Guid id, AppDb db, IFileStore files, ClaimsPrincipal user, CancellationToken ct)
    {
        var key = await db.Orders.OwnedBy(user).Where(o => o.Id == id).Select(o => o.ReceiptKey).FirstOrDefaultAsync(ct);
        return key is null
            ? TypedResults.NotFound()
            : TypedResults.Ok(new Response(await files.TemporaryUrlAsync(key, LinkLifetime, ct)));
    }
}
```

## 4. Delete the file with its row

In `DeleteOrder.Handle`, take `IFileStore files`. Load the row with `OwnedBy(user)`, then:

```csharp
db.Remove(order);
await db.SaveChangesAsync(ct);
if (order.ReceiptKey is not null)
    await files.DeleteAsync(order.ReceiptKey, ct);
```

Removing a row you didn't load through `OwnedBy` doesn't build (OSFX017).

## 5. Check it

Give tests their own folder. In `tests/Shop.Tests/TestApp.cs`:

```csharp
public string Files { get; } = Path.Combine(Path.GetTempPath(), $"shop-tests-files-{Guid.NewGuid():N}");

protected override void ConfigureSettings(IDictionary<string, string?> settings)
{
    settings["ConnectionStrings:Default"] = $"Data Source={_database}";
    settings[OsfxFiles.PathKey] = Files;
}
```

In `Dispose`, also delete the folder:

```csharp
if (Directory.Exists(Files))
    Directory.Delete(Files, recursive: true);
```

`tests/Shop.Tests/Features/Orders/ReceiptTests.cs`:

```csharp
using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Security.Claims;

namespace Shop.Tests.Features.Orders;

public class ReceiptTests(TestApp app) : IClassFixture<TestApp>
{
    private sealed record Order(Guid Id);

    private sealed record Link(Uri Url);

    /// <summary>A multipart form with a part named "file", like the endpoint's parameter.</summary>
    private static MultipartFormDataContent Form(byte[] bytes, string contentType = "application/pdf")
    {
        var part = new ByteArrayContent(bytes);
        part.Headers.ContentType = new MediaTypeHeaderValue(contentType);
        return new MultipartFormDataContent { { part, "file", "receipt.pdf" } };
    }

    private static byte[] Pdf(string text) => System.Text.Encoding.ASCII.GetBytes($"%PDF-1.7\n{text}");

    [Fact]
    public async Task Upload_download_and_refuse_what_is_not_a_PDF()
    {
        var ana = app.ClientAs((ClaimTypes.NameIdentifier, "ana"));
        var created = await ana.PostAsJsonAsync(Routes.CreateOrder(), new { product = "Tea", quantity = 1 });
        var id = (await created.Content.ReadFromJsonAsync<Order>())!.Id;

        var upload = await ana.PutAsync(Routes.SetOrderReceipt(id), Form(Pdf("first")));
        Assert.Equal(HttpStatusCode.OK, upload.StatusCode);
        var link = (await upload.Content.ReadFromJsonAsync<Link>())!.Url;
        Assert.Equal(Pdf("first"), await app.CreateClient().GetByteArrayAsync(link)); // no sign-in

        var refused = await ana.PutAsync(Routes.SetOrderReceipt(id), Form(System.Text.Encoding.ASCII.GetBytes("plain text")));
        Assert.Equal(HttpStatusCode.UnprocessableEntity, refused.StatusCode);
        Assert.Contains("\"file_type_not_allowed\"", await refused.Content.ReadAsStringAsync());

        var bob = app.ClientAs((ClaimTypes.NameIdentifier, "bob"));
        Assert.Equal(HttpStatusCode.NotFound, (await bob.GetAsync(Routes.ShowOrderReceipt(id))).StatusCode);
    }
}
```

```bash
osfx check
```

By hand, against `dotnet run`, with a signed-in cookie jar and an order id in `$ID`:

```bash
printf '%%PDF-1.7\nfirst' > r1.pdf
curl -b jar -X PUT -F 'file=@r1.pdf;type=application/pdf' https://localhost:7080/orders/$ID/receipt
# 200 {"url":"https://localhost:7080/_files/..."}
```

## Common errors

| You see | Cause |
|---|---|
| `400 invalid` | The multipart part is not named like the parameter (`file`) |
| `403 cross_site_request` | The upload came from another site's page. See [security](security.md). Don't add `.DisableAntiforgery()`: it turns that protection off |
| `422 file_type_not_allowed` | The type is not in your rules, or the bytes don't match it |
| `422 file_too_large` | Over the rules' limit |
| `500`, `no such column` in the log | The SQLite file is older than the model (step 2) |

## What the store does for you

- **Names files itself:** `receipts/0192...a1.pdf`. The client's file name is never used.
- **Applies your rules** while reading: size limit and accepted types (`FileRules.Images()`, `FileRules.Pdf()`, or `new FileRules(maxBytes, "text/csv")`).
- **Checks the bytes** for PNG, JPEG, GIF, WebP and PDF, so a script labelled `image/png` is refused. Other types are taken at the client's word.
- **Leaves out SVG** from images: it can carry script.
- **Keeps tenants apart** when you give each its own folder: `TenantScope.Folder("logos")` ([tenancy](tenancy.md#files)).
- **Scans for malware** when there is a scanner ([below](#scan-for-viruses)).

It does not resize images or check that a file is complete.

## Give a file back

Stream it from an endpoint that checks the caller, or hand out a link that expires:

```csharp
var file = await files.OpenAsync(key, ct);   // null when there is none; file.Content is the stream. Dispose it
var url = await files.TemporaryUrlAsync(key, TimeSpan.FromMinutes(5), ct);
```

Anyone holding the link can download until it expires, so keep it short. Links download; they never render in the browser.

Keys come from your database, not from the request: if a caller can name a key, they can read other people's files.

## Upload straight to storage

Big files don't have to pass through your app. Your endpoint hands the client a ticket, the client `PUT`s the bytes to the store, then your app checks what arrived:

```csharp
// 1. In your "start" endpoint. input has the client's ContentType and Size.
var start = await files.CreateUploadAsync("receipts", input.ContentType, input.Size, FileRules.Pdf(), ct: ct);
// UploadTicket: Key, Url, Method ("PUT"), Headers ({ "Content-Type": ... }), ExpiresAt. Or FileRefused.
// Save the ticket's Key against the caller. The client then does: PUT Url with Headers

// 2. In your "finish" endpoint. pendingKey is the key you saved, not one from the request.
var saved = await files.CompleteUploadAsync(pendingKey, FileRules.Pdf(), ct); // StoredFile or FileRefused
```

`CompleteUploadAsync` checks the real size, the type against the bytes, and scans. A file that fails is **deleted** and refused; `file_not_uploaded` means nothing arrived. Tickets last 15 minutes unless you say otherwise.

- **S3:** the ticket is a pre-signed `PUT` to the bucket. S3 can't cap its size, so an oversized object is accepted and removed at completion. Add a lifecycle rule that deletes objects never completed, and a CORS rule allowing `PUT` from your site.
- **Local disk:** the ticket points back at your app (`/_files/upload/...`). It holds the size while the file streams in, accepts one upload per ticket, and answers any origin (the signed address is the permission).
- **Local disk knows these types only:** PNG, JPEG, GIF, WebP, PDF, `text/plain`, `text/csv`, JSON, ZIP, MP4 and MP3. A direct upload of another type is refused and deleted. S3 has no such list.
- Never trust a key from the client: complete only keys you issued to that caller.

## Scan for viruses

Set the address of a [ClamAV](https://www.clamav.net) daemon and every file is scanned before it is stored, through `SaveAsync` and `CompleteUploadAsync` alike:

```json
{ "ConnectionStrings": { "clamav": "clamd.internal:3310" } }
```

Or register your own `IFileScanner` (`ScanAsync(Stream, ct)` returns `ScanResult.Clean` or `new ScanResult("threat name")`). An infected file is refused with `file_infected`.

**A scan that cannot finish** (the daemon is down, or it refuses the size) throws, so the request fails with `500` and the file is not stored. clamd's `StreamMaxLength` (25 MB by default) caps what it takes: raise it, or keep your `FileRules` below it.

## S3

```json
{ "ConnectionStrings": { "files": "Bucket=shop;Region=eu-central-1" } }
```

| Part | Meaning |
|---|---|
| `Bucket` | Default `files` |
| `Region` | For Amazon S3 |
| `Endpoint`, `AccessKey`, `SecretKey` | For a compatible service. Without keys, the usual AWS credential chain |
| `CreateBucket` | Create the bucket when first needed. Default: only with an `Endpoint` |

A temporary link points at the endpoint in this setting, so clients must be able to reach that address.

## Local development with Aspire

`dotnet run` needs nothing. `aspire run` uses the [SeaweedFS](https://github.com/seaweedfs/seaweedfs) (Apache-2.0) container that `osfx add files` wrote. By hand:

```csharp
var storage = builder.AddContainer("storage", "chrislusf/seaweedfs", "4.56")
    .WithArgs("server", "-s3", "-dir=/data")
    .WithEnvironment("AWS_ACCESS_KEY_ID", "shop")
    .WithEnvironment("AWS_SECRET_ACCESS_KEY", "local-development-only")
    .WithHttpEndpoint(targetPort: 8333, name: "s3")
    .WithHttpHealthCheck("/healthz", endpointName: "s3")
    .WithVolume("shop-storage-data", "/data");
var files = builder.AddConnectionString("files", Aspire.Hosting.ApplicationModel.ReferenceExpression.Create(
    $"Endpoint={storage.GetEndpoint("s3")};AccessKey=shop;SecretKey=local-development-only;Bucket=shop"));

api.WithReference(files).WaitFor(storage);
```

`api` is your API project's resource. The same lines work in a file-based `apphost.cs`.

The volume name comes from the app's name, so two apps named `Shop` on one machine share it.

## Limits

- Local storage is for one instance.
- Local temporary links are signed with ASP.NET Core Data Protection: they survive a restart only if its keys persist.
- Link expiry uses real time, not the test clock.
