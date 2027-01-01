# Error messages

When a request fails, Reqly shows a title, one sentence about what happened, a hint about what to try, and a **Details** section with the raw error from the operating system. The tests in `packages/reqly_core/test/errors_test.dart` cover each kind. They also check that no message or detail includes a password from the URL or the proxy settings.

| Kind | Title | Message, for example | Hint |
| --- | --- | --- | --- |
| `invalidUrl` | Invalid URL | The URL has no host name. / The host name "api dev.com" is not valid: … | URLs start with http:// or https://. Use {{variables}} for values from an environment. |
| `undefinedVariable` | Undefined variable | The URL uses {{host}}, which is not defined in the active environment or any other scope. | Put the caret in it in the URL and press ⌥↵ to add it, or pick an environment that defines it. |
| `dnsFailure` | Host not found | Could not resolve host api.example.com. | Check the host name and your network connection. |
| `connectionRefused` | Connection refused | Nothing is listening at localhost:8080. | Is the server running, and on this port? |
| `connectionFailed` | Connection failed | Could not connect to api.example.com. | Check your network connection, VPN and firewall. |
| `timeout` | Timed out | No complete response within 30 s. | Raise the timeout in the request Settings tab or for every request in Settings, or check the server. |
| `tlsError` | TLS error | The TLS handshake with api.example.com failed. The certificate may be self-signed or expired. | For a local server with a self-signed certificate, turn off TLS checks in the Settings tab. |
| `proxy` | Proxy error | Could not connect to the proxy proxy.corp:3128 on the way to api.example.com. / The proxy proxy.corp:3128 refused the user name or password. | Check the proxy host, port, user name and password in Settings, Proxy. |
| `tooLarge` | Response too large | The response is larger than the 500 MB limit. | Raise the response size limit in Settings, or ask the server for less. |
| `tooManyRedirects` | Too many redirects | Stopped after 10 redirects. | The server may redirect in a loop. Raise Maximum redirects in Settings, or turn off Follow redirects. |
| `fileNotFound` | File not found | Could not read /path/file.bin for the request body. | Pick the file again in the Body tab: it was moved or deleted. |
| `cancelled` | Cancelled | The request was cancelled. | None. Nothing is wrong. |
| `unknown` | Request failed | The request failed: … | None. Details has the raw error. |

## Rules

- Messages name the host and port, never the full URL: the URL can hold a password or a token in its query string.
- A `{{variable}}` no scope defines is sent as written in the path, query, headers and body, with a warning. In the
  host it stops the send with **Undefined variable**, naming it, before anything is sent.
- When a request goes through a proxy, a failed connection is reported as the proxy's, and the message names the proxy.
- A proxy that answers 407 after Reqly sent the credentials is reported as a proxy error, not as a response. Reqly does not retry: a wrong password fails at once and does not wait for the timeout.
- Errors other than **Cancelled** go to history, so a failed request can be found and sent again.

## Proxy credentials

Reqly passes the proxy user name and password to `HttpClient` in its proxy string, so they are sent with the first request.

The other way is `HttpClient.authenticateProxy`. With it, Dart retries rejected Basic credentials over and over until the request times out. In Dart 3.14 the retry is internal to `HttpClient`, so Reqly cannot stop it.

Reqly still uses `authenticateProxy` when the proxy string cannot carry the credentials, which is when:

- the user name contains `:`;
- either the user name or the password contains `;`;
- either one starts or ends with a space.

With such credentials, a wrong password shows the **Timed out** error instead of **Proxy error**.
