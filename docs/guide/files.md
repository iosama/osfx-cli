# File storage

<!-- description: Store and serve files on S3-compatible storage, with size and type rules, direct uploads and optional virus scanning. -->

Let a user upload a PDF receipt for an order, replace it, and download it with a link that expires. You keep the file’s key on your row, and files stay private. This page also covers direct uploads, virus scanning and S3 settings.

**You need:** an app from `osfx new Shop` with an `Order` entity that has an `OwnerId`, and `CreateOrder` (`POST /orders` with `product` and `quantity`) and `DeleteOrder` endpoints. [Build a whole resource](../getting-started.md#build-a-whole-resource) makes them. If you also did [change the model](domain-and-data.md#change-the-model), keep those fields.

## 1. Add the battery

Add the package and register the file store.

```bash
osfx add files
```

It adds the `Osfx.Files` package and an S3 server (SeaweedFS) in the AppHost. Generated `AddOsfxModules()` registers the store (your `Program.cs` already calls it once):

```csharp
builder.AddOsfxModules(); // includes Files when the package is referenced
```

You get an `IFileStore` backed by `ConnectionStrings:files` (S3 or a compatible service). Without that connection string the app does not start.

## 2. Keep the key

On `Order`:

```csharp
/// <summary>The file store's key. Never accepted from, or shown to, a client.</summary>
public string? ReceiptKey { get; set; }
```

Inside `Configure` of the `Configuration` class in `Order`:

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

Scaffold both endpoints:

```bash
osfx make:feature Orders/SetOrderReceipt --method PUT --route "/orders/{id:guid}/receipt" --project src/Shop
osfx make:feature Orders/ShowOrderReceipt --method GET --route "/orders/{id:guid}/receipt" --project src/Shop
```

`src/Shop/Features/Orders/SetOrderReceipt.cs` saves the file, stores the key, then removes the old file:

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

Use a `switch` expression for the result, as above. A `switch` statement with one `case` per type doesn’t compile (`CS0161`).

`src/Shop/Features/Orders/ShowOrderReceipt.cs` hands out a link that expires:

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

Replace `src/Shop/Features/Orders/DeleteOrder.cs`, so deleting an order deletes its file:

```csharp
using System.Security.Claims;
using Microsoft.AspNetCore.Http.HttpResults;
using Microsoft.EntityFrameworkCore;
using Shop.Data;

namespace Shop.Features.Orders;

[Endpoint("DELETE", "/orders/{id:guid}")]
[Access(Access.Authenticated)]
public static class DeleteOrder
{
    public static async Task<Results<NoContent, NotFound>> Handle(
        Guid id, AppDb db, IFileStore files, ClaimsPrincipal user, CancellationToken ct)
    {
        var order = await db.Orders.OwnedBy(user).FirstOrDefaultAsync(o => o.Id == id, ct);
        if (order is null)
            return TypedResults.NotFound();

        db.Remove(order);
        await db.SaveChangesAsync(ct);
        if (order.ReceiptKey is not null)
            await files.DeleteAsync(order.ReceiptKey, ct);
        return TypedResults.NoContent();
    }
}
```

Removing a row you didn’t load through `OwnedBy` doesn’t build (OSFX038).

## 5. Check it

In tests, replace the S3 store with `MemoryFileStore` from `Osfx.Testing`. In `tests/Shop.Tests/TestApp.cs`:

```csharp
protected override void ConfigureSettings(IDictionary<string, string?> settings)
{
    settings["ConnectionStrings:Default"] = $"Data Source={_database}";
    settings[$"ConnectionStrings:{OsfxFiles.ConnectionName}"] = MemoryFileStore.PlaceholderConnection;
}

protected override void ConfigureServices(IServiceCollection services) => MemoryFileStore.Replace(services);
```

Delete the two generated test files for the receipt endpoints. Add `tests/Shop.Tests/Features/Orders/ReceiptTests.cs`:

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

    private HttpClient As(string userId) => app.ClientAs((ClaimTypes.NameIdentifier, userId));

    private static async Task<Guid> CreateOrderAsync(HttpClient client)
    {
        var response = await client.PostAsJsonAsync(Routes.CreateOrder(), new { product = "Tea", quantity = 1 });
        return (await response.Content.ReadFromJsonAsync<Order>())!.Id;
    }

    /// <summary>A multipart form with a part named "file", like the endpoint's parameter.</summary>
    private static MultipartFormDataContent Form(byte[] bytes, string contentType = "application/pdf")
    {
        var part = new ByteArrayContent(bytes);
        part.Headers.ContentType = new MediaTypeHeaderValue(contentType);
        return new MultipartFormDataContent { { part, "file", "receipt.pdf" } };
    }

    private static byte[] Pdf(string text) => System.Text.Encoding.ASCII.GetBytes($"%PDF-1.7\n{text}");

    [Fact]
    public async Task Upload_replace_download_and_delete()
    {
        var ana = As("ana-receipt");
        var id = await CreateOrderAsync(ana);

        var first = await ana.PutAsync(Routes.SetOrderReceipt(id), Form(Pdf("first")));
        Assert.Equal(HttpStatusCode.OK, first.StatusCode);
        var firstLink = (await first.Content.ReadFromJsonAsync<Link>())!.Url;

        // The link needs no sign-in.
        var anonymous = app.CreateClient();
        Assert.Equal(Pdf("first"), await anonymous.GetByteArrayAsync(firstLink));

        (await ana.PutAsync(Routes.SetOrderReceipt(id), Form(Pdf("second")))).EnsureSuccessStatusCode();
        var link = (await ana.GetFromJsonAsync<Link>(Routes.ShowOrderReceipt(id)))!.Url;
        Assert.Equal(Pdf("second"), await anonymous.GetByteArrayAsync(link));

        // The old file is gone, so its link is dead although it has not expired.
        Assert.Equal(HttpStatusCode.NotFound, (await anonymous.GetAsync(firstLink)).StatusCode);

        (await ana.DeleteAsync(Routes.DeleteOrder(id))).EnsureSuccessStatusCode();
        Assert.Equal(HttpStatusCode.NotFound, (await anonymous.GetAsync(link)).StatusCode);
    }

    [Fact]
    public async Task Another_user_can_neither_upload_nor_get_a_link()
    {
        var ana = As("ana-private");
        var id = await CreateOrderAsync(ana);
        (await ana.PutAsync(Routes.SetOrderReceipt(id), Form(Pdf("mine")))).EnsureSuccessStatusCode();
        var bob = As("bob-private");

        Assert.Equal(HttpStatusCode.NotFound, (await bob.PutAsync(Routes.SetOrderReceipt(id), Form(Pdf("bob's")))).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await bob.GetAsync(Routes.ShowOrderReceipt(id))).StatusCode);
    }

    [Theory]
    [InlineData("application/pdf", "not a PDF at all", "file_type_not_allowed")]
    [InlineData("text/plain", "%PDF-1.7", "file_type_not_allowed")]
    [InlineData("application/pdf", "", "file_empty")]
    public async Task A_refused_file_keeps_the_old_receipt(string contentType, string body, string code)
    {
        var ana = As($"ana-{Guid.NewGuid():N}");
        var id = await CreateOrderAsync(ana);
        (await ana.PutAsync(Routes.SetOrderReceipt(id), Form(Pdf("kept")))).EnsureSuccessStatusCode();

        var response = await ana.PutAsync(Routes.SetOrderReceipt(id), Form(System.Text.Encoding.ASCII.GetBytes(body), contentType));

        Assert.Equal(HttpStatusCode.UnprocessableEntity, response.StatusCode);
        Assert.Contains($"\"{code}\"", await response.Content.ReadAsStringAsync());
        var link = (await ana.GetFromJsonAsync<Link>(Routes.ShowOrderReceipt(id)))!.Url;
        Assert.Equal(Pdf("kept"), await app.CreateClient().GetByteArrayAsync(link));
    }

    [Fact]
    public async Task A_file_over_the_limit_is_refused()
    {
        var ana = As("ana-large");
        var id = await CreateOrderAsync(ana);
        var large = new byte[1024 * 1024 + 1];
        Pdf("").CopyTo(large, 0);

        var response = await ana.PutAsync(Routes.SetOrderReceipt(id), Form(large));

        Assert.Equal(HttpStatusCode.UnprocessableEntity, response.StatusCode);
        Assert.Contains("\"file_too_large\"", await response.Content.ReadAsStringAsync());
        Assert.Equal(HttpStatusCode.NotFound, (await ana.GetAsync(Routes.ShowOrderReceipt(id))).StatusCode);
    }
}
```

```bash
osfx check
```

To try it by hand, delete the old SQLite database or add the column (step 2). Run `aspire run` (needs Docker), so `ConnectionStrings:files` points at SeaweedFS. With a signed-in cookie jar, put an order’s `id` in `ID`:

```bash
ID=...            # the order's id
printf '%%PDF-1.7\nfirst' > r1.pdf
curl --http1.1 -b jar -X PUT -F 'file=@r1.pdf;type=application/pdf' https://localhost:7080/orders/$ID/receipt
# 200 {"url":"http://...presigned S3 URL..."}
curl --http1.1 "<url>"                                                    # the file, no sign-in
curl --http1.1 -b jar https://localhost:7080/orders/$ID/receipt           # a fresh link
```

## Common errors

These are the answers you may see while uploading.

| You see | Cause |
|---|---|
| `400 invalid` | The multipart part is not named like the parameter (`file`) |
| `403 cross_site_request` | The upload came from another site’s page. See [security](security.md). Don’t add `.DisableAntiforgery()`: it turns that protection off |
| `422 file_type_not_allowed` | The type isn’t in your rules, or the bytes don’t match it |
| `422 file_too_large` | Over the rules’ limit (1 MB above) |
| `422 file_empty` | The file has no content |
| `500`, `no such column` in the log | The SQLite file is older than the model (step 2) |
| Startup throws about `ConnectionStrings:files` | Set an S3 connection string, or run under Aspire after `osfx add files` |

## What the store does for you

The store handles naming, checks and links.

- **Names files itself:** `receipts/0192...a1.pdf`. The client’s file name is never used.
- **Applies your rules** while reading: size limit and accepted types (`FileRules.Images()`, `FileRules.Pdf()`, or `new FileRules(maxBytes, "text/csv")`).
- **Checks the bytes** for PNG, JPEG, GIF, WebP and PDF, so a script labelled `image/png` is refused. Other types are taken at the client’s word.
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

Keys come from your database, not from the request: if a caller can name a key, they can read other people’s files.

## Upload straight to storage

Big files don’t have to pass through your app. Your endpoint hands the client a ticket, the client `PUT`s the bytes to the store, then your app checks what arrived:

```csharp
// 1. In your "start" endpoint. input has the client's ContentType and Size.
var start = await files.CreateUploadAsync("receipts", input.ContentType, input.Size, FileRules.Pdf(), ct: ct);
// UploadTicket: Key, Url, Method ("PUT"), Headers ({ "Content-Type": ... }), ExpiresAt. Or FileRefused.
// Save the ticket's Key against the caller. The client then does: PUT Url with Headers

// 2. In your "finish" endpoint. pendingKey is the key you saved, not one from the request.
var saved = await files.CompleteUploadAsync(pendingKey, FileRules.Pdf(), ct); // StoredFile or FileRefused
```

`CompleteUploadAsync` checks the real size, the type against the bytes, and scans. A file that fails is **deleted** and refused; `file_not_uploaded` means nothing arrived. Tickets last 15 minutes unless you say otherwise.

The ticket is a pre-signed `PUT` to the bucket. S3 can’t cap its size, so an oversized object is accepted and removed at completion. Add a lifecycle rule that deletes objects never completed, and a CORS rule allowing `PUT` from your site. Never trust a key from the client: complete only keys you issued to that caller.

## Scan for viruses

Set the address of a [ClamAV](https://www.clamav.net) daemon and every file is scanned before it is stored, through `SaveAsync` and `CompleteUploadAsync` alike:

```json
{ "ConnectionStrings": { "clamav": "clamd.internal:3310" } }
```

Or register your own `IFileScanner` (`ScanAsync(Stream, ct)` returns `ScanResult.Clean` or `new ScanResult("threat name")`). An infected file is refused with `file_infected`.

**A scan that cannot finish** (the daemon is down, or it refuses the size) throws, so the request fails with `500` and the file is not stored. clamd’s `StreamMaxLength` (25 MB by default) caps what it takes: raise it, or keep your `FileRules` below it.

## S3

Point the store at an S3 bucket with settings.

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

`aspire run` uses the [SeaweedFS](https://github.com/seaweedfs/seaweedfs) (Apache-2.0) container from `Osfx.Files.Hosting`. `osfx add files` wires it:

```csharp
var files = builder.AddOsfxFiles("shop");
api.WithOsfxFiles(files);
```

`api` is your API project’s resource. The same lines work in a file-based `apphost.cs` with `#:package Osfx.Files.Hosting`.

The volume name comes from the access key (the app’s lower-case name), so two apps named `Shop` on one machine share it. Pass `persistData: false` for throwaway runs (for example end-to-end tests).

## Limits

Know these before you rely on the store.

- A link works for anyone who has it until it expires. Keep it short.
- Link expiry uses real time, not the test clock.
- If the database save fails after the upload, the new file stays in storage with no row pointing to it.
- The receipt walkthrough wasn’t run against link expiry, virus scanning, direct uploads or real Amazon S3.
- Tests use `MemoryFileStore` from `Osfx.Testing`; production always uses S3 via `ConnectionStrings:files`.
