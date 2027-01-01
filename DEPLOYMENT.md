# Deploying 1F91D and BitGo Express on Fly.io

**You could deploy both 1F91D and BitGo Express on a single Fly.io VM.** Fly.io supports two approaches, both of which would work for us.

Fly.io accepts Docker images and runs them inside lightweight virtual machines called Fly Machines.

## 1. Option A — One container, two processes

We could build a single Docker image containing our compiled Go application, Node.js and BitGo Express.

```text
Fly Machine
└── Container
    ├── Process Manager
    ├── 1F91D Go Application
    │   └── 0.0.0.0:8080
    └── BitGo Express
        └── localhost:3080
```

A process manager such as `supervisord` would start and monitor both applications.

Our Go service would communicate with BitGo Express through ordinary HTTP requests to `localhost:3080`.

Fly explicitly documents this deployment pattern in [Multiple processes inside a Fly.io app](https://docs.fly.io/app-guides/multiple-processes).

## 2. Option B — One VM, two containers

**This would be my preference for our prototype.**

Fly.io supports multiple containers running inside a single Fly Machine, including deployments through Docker Compose.

```text
Fly Machine
┌────────────────────────────────────┐
│                                    │
│  ┌──────────────────────────────┐  │
│  │ 1F91D Go Container           │  │
│  │ Port 8080                    │  │
│  └──────────────┬───────────────┘  │
│                 │                  │
│           localhost:3080           │
│                 │                  │
│  ┌──────────────▼───────────────┐  │
│  │ BitGo Express Container      │  │
│  │ Official BitGo Docker image  │  │
│  └──────────────────────────────┘  │
│                                    │
└────────────────────────────────────┘
```

Both containers share the VM's network namespace, allowing communication through localhost.

See the [Fly.io multi-container Machines documentation](https://docs.fly.io/machines/guides-examples/multi-container-machines).

## 3. Example deployment configuration

For a testnet deployment, we could use something like the following.

### `compose.yaml`

```yaml
services:
  platform:
    build: .
    ports:
      - "8080:8080"
    environment:
      BITGO_EXPRESS_URL: http://127.0.0.1:3080

  bitgo-express:
    image: bitgo/express:latest
    command: ["--bind", "127.0.0.1", "--env", "test"]
```

### `fly.toml`

```toml
app = "1f91d"
primary_region = "sjc"
kill_signal = "SIGTERM"
kill_timeout = 30

[build.compose]

[http_service]
  internal_port = 8080
  force_https = true
  auto_stop_machines = "off"
  auto_start_machines = true

[[vm]]
  size = "shared-cpu-1x"
  memory = "1gb"
```

Only our Go application would receive public traffic. BitGo Express would remain accessible locally.

Forward `SIGTERM` and `SIGINT` to the Go binary. The [shutdown sequence](SHUTDOWN.md) gives HTTP and workers a shared 25-second drain by default. The example gives Fly 30 seconds. Its [termination allowance](https://docs.fly.io/reference/configuration#kill_timeout-option) is best effort. Test early termination and a lost response from Express using the [crash recovery checklist](CRASH_RECOVERY.md).

We could deploy a single Machine using the following command.

```bash
fly deploy --ha=false
```

Fly supports Compose deployments beginning with `flyctl` v0.3.152. The memory allocation above is an initial estimate that would require load testing. This configuration is illustrative and hasn't been deployed.

## 4. Comparing deployment options

| Consideration | One container | Two containers, one VM | Separate VMs |
|---|---|---|---|
| Fly Machines required | 1 | 1 | 2 |
| Localhost communication | Yes | Yes | No |
| Custom process manager | Yes, recommended | No | No |
| Official BitGo image directly | No | Yes | Yes |
| Independent image updates | Difficult | Easy | Easy |
| Independent scaling | No | No | Yes |
| Security isolation | Low | Moderate | Stronger |
| Infrastructure cost | Low | Low | Higher |

## 5. Production considerations

There are three considerations particularly relevant to our platform.

### Secret isolation

Fly's Compose implementation currently makes secrets configured through `fly secrets` available to every container within the Machine.

For production Bitcoin self-custody, I would prefer separating the signing service into its own private Fly application with independently managed credentials. See [Fly Compose limitations](https://docs.fly.io/machines/guides-examples/multi-container-machines).

### Static outbound IP addresses

BitGo requires IP restrictions for production long-lived access tokens by default. Fly supports allocating static outbound IP addresses for this purpose.

[BitGo access tokens](https://developers.bitgo.com/docs/get-started-access-tokens) · [Fly static egress IPs](https://docs.fly.io/networking/egress-ips)

### Continuous operation

I'd disable automatic VM shutdown for our payment workers. We need to continue monitoring deposits, enforcing deadlines, processing refunds and settling rounds even when nobody is making HTTP requests.

## My recommendation

I'd initially deploy the following architecture.

```text
Fly.io
├── Single Fly Machine
│   ├── 1F91D Go container
│   └── BitGo Express container
│
└── PostgreSQL (separate database service)

External Services
├── Circle
├── BitGo
└── CoinGecko
```

This would keep deployment simple and infrastructure costs low while allowing us to use BitGo's officially maintained Docker image.

Before accepting real Bitcoin deposits, I would move the signing service and BitGo Express into a dedicated private Fly application, consistent with our existing isolated signing architecture.
