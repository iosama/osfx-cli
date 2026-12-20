# Upload a file

<!-- description: Let users upload a PDF receipt for an order, replace it, and download it with a temporary link, with tests. -->

Goal: an order has a PDF receipt that its owner can upload, replace and download.

## Before you start

- The app from [your first feature](first-feature.md). If you also did [change the model](change-the-model.md), keep those fields.
- Nothing else to install: files go to local disk under `dotnet run` and in tests.

## 1. Add file storage

```bash
osfx add files
```

This adds the `Osfx.Files` package, `builder.AddOsfxFiles();` in `Program.cs`, and an S3 server (SeaweedFS) in the AppHost for `aspire run`.

## 2. Store the key on the order

In `src/Shop/Data/Order.cs`:

```csharp
/// <summary>The file store's key. Never accepted from, or shown to, a client.</summary>
public string? ReceiptKey { get; set; }
```

In the same file, inside `Configure` of its `Configuration` class:

```csharp
order.Property(o => o.ReceiptKey).HasMaxLength(512);
```

```bash
osfx make:migration AddOrderReceipt --project src/Shop
```

## 3. Write the endpoints

```bash
osfx make:feature Orders/SetOrderReceipt --method PUT --route "/orders/{id:guid}/receipt" --project src/Shop
osfx make:feature Orders/ShowOrderReceipt --method GET --route "/orders/{id:guid}/receipt" --project src/Shop
```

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

Use a `switch` expression for the result, as above. A `switch` statement with one `case` per type does not compile (`CS0161`).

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

## 4. Test it

Give tests their own storage folder. `tests/Shop.Tests/TestApp.cs`:

```csharp
using Microsoft.Data.Sqlite;
using Osfx.Testing;

namespace Shop.Tests;

/// <summary>The whole app in memory with a private SQLite file per fixture. No server needed.</summary>
public sealed class TestApp : OsfxTestApp<Program>
{
    private readonly string _database = Path.Combine(Path.GetTempPath(), $"shop-tests-{Guid.NewGuid():N}.db");

    /// <summary>Local file storage goes to a folder of its own, not to src/Shop/.storage.</summary>
    public string Files { get; } = Path.Combine(Path.GetTempPath(), $"shop-tests-files-{Guid.NewGuid():N}");

    protected override void ConfigureSettings(IDictionary<string, string?> settings)
    {
        settings["ConnectionStrings:Default"] = $"Data Source={_database}";
        settings[OsfxFiles.PathKey] = Files;
    }

    protected override void Dispose(bool disposing)
    {
        base.Dispose(disposing);
        if (!disposing)
            return;
        SqliteConnection.ClearAllPools();
        File.Delete(_database);
        if (Directory.Exists(Files))
            Directory.Delete(Files, recursive: true);
    }
}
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

    private string[] StoredFiles() => Directory.Exists(app.Files)
        ? Directory.GetFiles(app.Files, "*", SearchOption.AllDirectories)
        : [];

    [Fact]
    public async Task Upload_replace_download_and_delete()
    {
        var ana = As("ana-receipt");
        var id = await CreateOrderAsync(ana);
        var before = StoredFiles().Length; // other tests in this class share the folder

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
        Assert.Equal(before + 1, StoredFiles().Length);

        (await ana.DeleteAsync(Routes.DeleteOrder(id))).EnsureSuccessStatusCode();
        Assert.Equal(HttpStatusCode.NotFound, (await anonymous.GetAsync(link)).StatusCode);
        Assert.Equal(before, StoredFiles().Length);
    }

    [Fact]
    public async Task Another_user_can_neither_upload_nor_get_a_link()
    {
        var ana = As("ana-private");
        var id = await CreateOrderAsync(ana);
        (await ana.PutAsync(Routes.SetOrderReceipt(id), Form(Pdf("mine")))).EnsureSuccessStatusCode();
        var before = StoredFiles();
        var bob = As("bob-private");

        Assert.Equal(HttpStatusCode.NotFound, (await bob.PutAsync(Routes.SetOrderReceipt(id), Form(Pdf("bob's")))).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await bob.GetAsync(Routes.ShowOrderReceipt(id))).StatusCode);
        Assert.Equal(before, StoredFiles());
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
osfx check        # ok: 15 tests if you started from the first feature
```

## 5. Try it

SQLite does not apply the new migration. Delete the database (loses local data), or add the column:

```bash
sqlite3 src/Shop/shop.db 'ALTER TABLE "Orders" ADD COLUMN "ReceiptKey" TEXT NULL;'
dotnet run --project src/Shop
```

In another terminal. [Register and create an order](first-feature.md#6-check-it), then put its `id` in `ID`:

```bash
ID=...            # the order's id
printf '%%PDF-1.7\nfirst' > r1.pdf
curl --http1.1 -b jar -X PUT -F 'file=@r1.pdf;type=application/pdf' https://localhost:7080/orders/$ID/receipt
# 200 {"url":"https://localhost:7080/_files/..."}
curl --http1.1 "<url>"                                                    # the file, no sign-in
curl --http1.1 -b jar https://localhost:7080/orders/$ID/receipt           # a fresh link
```

Under `aspire run` (needs Docker) the same calls work, and the link points at the S3 server.

## Common errors

| Answer | Why |
|---|---|
| `422 file_type_not_allowed` | Not a PDF: wrong content type, or the bytes don't match |
| `422 file_too_large`, `file_empty` | Over 1 MB, or no content |
| `400 invalid` | The multipart part is not named `file` |
| `403 cross_site_request` | The request came from another site's page. Don't switch this off |
| `500`, log says `no such column` | The SQLite file has the old schema |

## Limits

- A link works for anyone who has it until it expires. Keep it short.
- If the database save fails after the upload, the new file stays in storage with no order pointing to it.
- Not covered or tried here: link expiry, virus scanning, direct uploads, real Amazon S3. See [file storage](../guide/files.md).

## Next

- [File storage](../guide/files.md): direct uploads, scanning, S3 settings.
- [An API for your customers](customer-api.md)
