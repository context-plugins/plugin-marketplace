---
name: "dotnet-authentication"
description: "Load before wiring credentials into the Adobe Campaign .NET SDK client in C#, or when a call throws AuthSchemeException or comes back 401/403. Covers a Bearer token and an API key in a header: the credential each scheme takes, the AdobeCampaignClientOptions property it goes on, the environment variable that fills it when unset, and a startup check that fails fast on a missing secret."
---

# Authenticating the Adobe Campaign .NET SDK client

This API authenticates with a Bearer token and an API key in a header. Each scheme is a **nullable credentials property** on `AdobeCampaignClientOptions`; set the ones below, then construct the client (see `dotnet-client-initialization`).

| Scheme | Property on `AdobeCampaignClientOptions` | Credential |
| --- | --- | --- |
| Bearer token | `BearerAuth` | `string?` |
| API key — `X-Api-Key` header | `ApiKeyAuth` | `string?` |
| API key — `X-Security-Token` header | `SessionToken` | `string?` |

**That table, the provider delegate beside each static credential and the environment variables below are the entire authentication surface of this SDK.** `AdobeCampaign.Core.Authentication` also holds scheme classes this API does not use, so read what is configurable off the properties above rather than off that folder.

## Bearer token

**API Provider Notes:**

> OAuth Server-to-Server access token obtained from Adobe IMS at https://ims-na1.adobelogin.com/ims/token/v3

`options.BearerAuth` is a plain `string` — assign the access token itself, with no `Bearer` prefix, which the SDK adds:

```csharp
options.BearerAuth = "ACCESS_TOKEN";
```

Sends `Authorization: Bearer ACCESS_TOKEN`.

## API key (header) — `ApiKeyAuth`

**API Provider Notes:**

> Your Adobe Developer Console API Key (Client ID).

The key travels in the `X-Api-Key` request header. The header name is fixed — you supply only the value:

```csharp
options.ApiKeyAuth = "API_KEY";
```

## API key (header) — `SessionToken`

**API Provider Notes:**

> Security token obtained from xtk:session#Logon. Must be passed alongside the session token cookie (__sessiontoken) on all authenticated requests. Tokens have a 24-hour lifecycle.

The key travels in the `X-Security-Token` request header. The header name is fixed — you supply only the value:

```csharp
options.SessionToken = "API_KEY";
```

## Credential providers

Every static credential above has a companion **provider** property on `AdobeCampaignClientOptions`: a delegate the SDK asks on every request, for a secret that rotates while the process runs. Set it instead of the credential — a provider wins over both the credential property and its environment variable.

| Credential | Provider | Delegate |
| --- | --- | --- |
| `options.BearerAuth` | `options.BearerAuthProvider` | `CredentialProvider<string>?` |
| `options.ApiKeyAuth` | `options.ApiKeyAuthProvider` | `CredentialProvider<string>?` |
| `options.SessionToken` | `options.SessionTokenProvider` | `CredentialProvider<string>?` |

```csharp
options.BearerAuthProvider = async ct => await vault.ReadAsync("api-token", ct);
```

- The provider runs inside every attempt, before the request is sent, and outside the per-attempt `options.Timeout`, so it is never timed — keep it fast, cache in your own code when the source is slow, and pass a `CancellationToken` to the call if it can hang.
- A provider that returns `null` means the credential is unavailable for that call: the call fails with `AuthSchemeException` naming the scheme, even on an operation that accepts anonymous callers. Under **OR**, the next configured alternative is tried first.
- A provider that throws fails the call with `AuthSchemeException` wrapping the exception; an `OperationCanceledException` for the call's own token passes through unwrapped.

## Combining the schemes

This SDK has more than one credentials property, and its operations compose them; you choose by which properties on `AdobeCampaignClientOptions` you set.

**AND — every scheme in the group is applied to the request.** Leave one of them unconfigured and the call fails before anything is sent with `AuthSchemeException` naming each missing scheme; there is no half-authenticated call.

## Operations that need no credentials

Some operations on this API are public: they send no credential, whatever you set on `AdobeCampaignClientOptions`. You still construct the same client — there is no separate unauthenticated client — and the credentials you configured are simply not applied to those calls.

## Environment variables

A credentials property left `null` is read from an environment variable when the client is constructed — the SDK name in upper snake case, the property name in upper snake case, and for a multi-member credential the member:

| Property on `AdobeCampaignClientOptions` | Environment variables |
| --- | --- |
| `BearerAuth` | `ADOBE_CAMPAIGN_BEARER_AUTH` |
| `ApiKeyAuth` | `ADOBE_CAMPAIGN_API_KEY_AUTH` |
| `SessionToken` | `ADOBE_CAMPAIGN_SESSION_TOKEN` |

- A value set in code always wins over the environment.
- A variable that is unset, empty or whitespace counts as not configured.
- Variables are read once, when the client is constructed. Changing them afterwards has no effect on an existing client.

Binding `AdobeCampaignClientOptions` from `IConfiguration` keeps both paths: a property the binding leaves `null` still falls back to its variable. The README's **Credentials from environment variables** section shows the binding.

## ⚠ Missing credentials must stop the app from starting

⚠ **Configure nothing and the first call that needs the credential throws.** A credentials property on `AdobeCampaignClientOptions` that nothing fills — code, a provider or an environment variable — fails the call with `AuthSchemeException` before anything is sent, naming the scheme. That is a request-time failure for a deployment fault: catch it at startup instead.

**Validate at startup and refuse to boot.** Bind the credentials into your own options type and make the host check it before the app serves anything:

```csharp
builder.Services
    .AddOptions<AdobeCampaignClientSettings>()
    .Bind(builder.Configuration.GetSection("AdobeCampaignClient"))
    .ValidateDataAnnotations()      // [Required] on each credential property
    .ValidateOnStart();             // throws during startup, not on first request
```

`ValidateOnStart()` is the load-bearing call — without it, `IOptions<T>` validation is lazy and fires on first resolution, which is a request, which is exactly the late failure you are trying to avoid. For a console app, an explicit guard is equally acceptable as long as it runs **before** the app is ready:

```csharp
if (string.IsNullOrWhiteSpace(settings.BearerAuth))
    throw new InvalidOperationException(
        "AdobeCampaignClient:BearerAuth is not configured. Set it via environment variable, " +
        "user-secrets, or your secret store before starting the app.");
```

**If the SDK's environment variables supply the credential**, `ValidateOnStart()` sees nothing: the SDK reads the variable itself, and a settings type bound from `IConfiguration` would refuse to boot a host the SDK authenticates. Check the variable instead, with the same guard before the host is ready — the **Or environment variable** column below names it.

**If a provider supplies the credential**, there is nothing to check at startup: the delegate is asked on every request, so the check belongs where the provider reads the secret, and a provider that returns `null` fails the call with `AuthSchemeException`.

Three rules for the message it fails with:

- **Name the missing config key or variable**, so the operator knows what to set — `"AdobeCampaignClient:BearerAuth is not configured"`, not `"authentication failed"`.
- **Never echo the value**, present or absent — no length, no prefix, no masked form. A "configured: AC1234…" line is a secret in a log.
- **Do not fall back to a default, a placeholder, or an unauthenticated client.** Booting degraded hides the fault and pushes it to the first caller.

Check every value the schemes actually need. For this SDK that is:

| Value to validate | Feeds `AdobeCampaignClientOptions` property | Or environment variable |
| --- | --- | --- |
| `BearerAuth` | `BearerAuth` | `ADOBE_CAMPAIGN_BEARER_AUTH` |
| `ApiKeyAuth` | `ApiKeyAuth` | `ADOBE_CAMPAIGN_API_KEY_AUTH` |
| `SessionToken` | `SessionToken` | `ADOBE_CAMPAIGN_SESSION_TOKEN` |

## Notes

- Set credentials **before** constructing the client, or inside the `AddAdobeCampaignClient(options => ...)` callback when registering via DI. `AdobeCampaignClientOptions` is read at construction; mutating it afterwards does not re-wire an existing client. A provider is the one way to change a credential without a new client: the delegate you set before construction is asked on every request, so a rotated secret reaches the next call; assigning a different delegate afterwards has no effect (see **Credential providers**).
- Keep secrets out of source — load them from configuration (environment variables, a secret store, or any other `IConfiguration` source) instead of hardcoding, either inside the `AddAdobeCampaignClient(options => ...)` callback for a host or via a `ConfigurationBuilder()...Build()` chain for a console app — or leave the property unset and let the SDK read its environment variable (see **Environment variables**).

