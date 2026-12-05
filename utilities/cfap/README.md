# cfap

A small local reverse proxy for macOS. It maps local ports to any HTTP(S)
upstream and can add [Cloudflare Access service-token][service-tokens] headers,
so clients without custom-header support (desktop apps, CLIs, browsers) can
reach services behind Cloudflare Access.

It is a thin wrapper around nginx: endpoints are listed in a plain text file,
`cfap` generates the nginx config from it, and a launchd agent keeps nginx
running. Responses stream through unbuffered, so SSE and websockets work.

## Requirements

- macOS (launchd and the Keychain)
- nginx: `brew install nginx`

## Setup

```bash
cfap install                                   # create the launchd agent
cfap token set work                            # store a service token (prompts, hidden)
cfap add 8443 https://app.example.com work     # 127.0.0.1:8443 -> app.example.com
cfap test
```

Point the client at `http://127.0.0.1:8443`.

## Endpoints

`~/.config/cfap/endpoints.conf`, one endpoint per line:

```text
# listen          upstream                           token  flags
8443              https://app.example.com            work
9000              http://192.168.1.20:3000           -
0.0.0.0:9443      https://10.0.0.5:8443/api          -      insecure
```

| Field    | Format                                                    |
| -------- | --------------------------------------------------------- |
| listen   | `<port>` (binds `127.0.0.1`) or `<addr>:<port>`           |
| upstream | `[http[s]://]host[:port][/path]`, `https` if no scheme    |
| token    | token name, or `-` for none                               |
| flags    | `insecure`: skip upstream TLS verification                |

Use `cfap add` / `cfap rm`, or edit the file and run `cfap apply`. Every change
is checked with `nginx -t` first and applied with a graceful reload; a broken
config leaves the running proxy untouched.

## Tokens

Each token is a pair of Keychain items, service `cf-access-<name>`, accounts
`client-id` and `client-secret`. `cfap token set` prompts for both, so nothing
lands in shell history. Different endpoints can use different tokens.

The Cloudflare Access application must have a **Service Auth** policy that
includes the token; otherwise Access answers with a login redirect, which
`cfap test` reports.

At start, the values are written to a `0600` include file under the state
directory, because nginx cannot read the Keychain or the environment.

## Commands

```text
cfap list | add | rm | edit
cfap token set | rm | list
cfap install | uninstall | apply | status | test | logs
```

## Files and settings

| Path / variable                    | Default                          |
| ---------------------------------- | -------------------------------- |
| `CFAP_CONFIG`                      | `~/.config/cfap/endpoints.conf`  |
| `CFAP_STATE_DIR`                   | `~/.local/state/cfap`            |
| `CFAP_LABEL` (launchd label)       | `local.cfap`                     |
| `CFAP_KEYCHAIN_PREFIX`             | `cf-access-`                     |
| `CFAP_NGINX`                       | `nginx` on `PATH`, then Homebrew |
| `CFAP_CA_BUNDLE`                   | `/etc/ssl/cert.pem`              |

`cfap install` records these in the launchd agent; run it again after changing
them or moving the script.

Upstream hostnames are resolved when nginx loads its config. If an upstream's
address changes, run `cfap apply`.

[service-tokens]: https://developers.cloudflare.com/cloudflare-one/identity/service-tokens/
