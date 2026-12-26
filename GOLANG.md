# 1F91D · Recommended Go version and upgrade policy

I recommend **Go 1.27.5** for 1F91D.

It's the latest stable release, published December 8, 2026, with security fixes for `net/http` and `encoding/json`, both particularly relevant to our API and payment infrastructure. [Official release history](https://go.dev/doc/devel/release)

Since we're starting a new project with no existing dependency constraints, I'd standardize on the following.

| Environment | Version |
|---|---|
| `go.mod` minimum | `1.27.5` |
| Local development | `1.27.5` |
| Docker build image | `golang:1.27.5` |
| CI/CD | `1.27.5` |

## Upgrade policy

- Apply security patches promptly.
- Keep development, CI and production builds aligned.
- Adopt new major releases after compatibility and regression testing.
- Avoid beta and release candidate versions in production.

Go supports each major release until two newer major releases are available. [Go release policy](https://go.dev/doc/devel/release#policy)
