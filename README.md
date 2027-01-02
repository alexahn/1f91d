# 1f91d

The [Go shutdown example](work/shutdown/) exposes `GET /readyz` and demonstrates the HTTP and worker lifecycle. The business API, PostgreSQL jobs and provider adapters are described in the [implementation reference](ARCHITECTURE5.md).

- [Run the service, handle signals and drain active work](SHUTDOWN.md)
- [Recover a lost Circle response and review all API and database crash risks](CRASH_RECOVERY.md)

See the [coding standards](CODING.md) for Go conventions, transaction and payment rules, and the checks to run before review.

## Project maxims

<a id="project-maxim"></a>

**Whenever possible, design for the worst case. Price the work to cover that case and leave room for profit.**

Before committing funds, identify the most expensive outcome the system permits. Use verified prices and enforceable usage limits to bound the cost. Treat savings from favorable conditions as additional margin. Where a hard maximum is unavailable, state the uncertainty and decide how much risk the platform can afford.

See [how this applies to LLM pricing and spending limits](LLM.md#applying-the-project-maxim-to-llm-spending).

**Correctness must survive an abrupt process termination.**

Design each operation so another process can determine what happened and resume safely, even if shutdown handlers never run. See [fault tolerance, graceful shutdown and crash recovery](FAULT_TOLERANCE.md).
