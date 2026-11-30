# Security Center Data Scanners API SDK Plugin

A plugin whose skills teach a coding agent to install and use the APIMatic-generated **Security Center Data Scanners API SDK**, in C#/.NET, Python, TypeScript. Every SDK fact the skills state is grounded in the SDK's own source and generated documentation, not in what a model remembers about this API.

## What's inside

One skill set per language. The entry point is that language's getting-started skill, which carries what is specific to this SDK; the rest are API-agnostic and describe how to use any SDK the same generator produces.

| Language | Skill prefix | Skills |
| --- | --- | --- |
| C#/.NET | `dotnet-` | `dotnet-authentication`, `dotnet-calling-endpoints`, `dotnet-client-initialization`, `dotnet-configuration-resilience`, `dotnet-error-handling`, `dotnet-getting-started`, `dotnet-integrate-security-center-data-scanners-api`, `dotnet-models`, `dotnet-testing` |
| Python | `python-` | `python-authentication`, `python-calling-endpoints`, `python-client-initialization`, `python-configuration-resilience`, `python-error-handling`, `python-event-streams`, `python-file-handling`, `python-getting-started`, `python-integrate-security-center-data-scanners-api`, `python-models`, `python-testing` |
| TypeScript | `typescript-` | `typescript-authentication`, `typescript-calling-endpoints`, `typescript-client-initialization`, `typescript-configuration-resilience`, `typescript-error-handling`, `typescript-event-streams`, `typescript-getting-started`, `typescript-integrate-security-center-data-scanners-api`, `typescript-models`, `typescript-testing` |

## Agents

| Agent | What it does |
| --- | --- |
| `security-center-data-scanners-api-planner` | Writes `security-center-data-scanners-api-plan.md`, the plan and its contract sheet, before any project code is written, and revises it in place. `dotnet-integrate-security-center-data-scanners-api`, `typescript-integrate-security-center-data-scanners-api` and `python-integrate-security-center-data-scanners-api` each start it once the SDK is installed or its source reached, on the main agent's own model. |

How each host gets it:

- **Claude Code** loads it from `scoped/agents/` with the plugin and lists it as `microsoft-defender-for-cloud:security-center-data-scanners-api-planner`. Its file sets `model: inherit`, so it runs on the main agent's model.
- **Where no subagent tool lists it** (a host that doesn't load a plugin's agents, or subagents turned off), the main agent says so in one line and writes the plan itself before any code.

## Install

Install it into every AI coding assistant on your machine with the [`context-plugins`](https://github.com/apimatic/context-plugins-installer) CLI (Node.js 18+):

```bash
npx context-plugins install microsoft-defender-for-cloud
```

Or add the marketplace to Claude Code yourself:

```bash
claude plugin marketplace add context-plugins/plugin-marketplace
claude plugin install microsoft-defender-for-cloud@context-plugins --scope user
```

Or install 1 language's skills with the [`skills`](https://github.com/vercel-labs/skills) CLI, where `<language>` is `dotnet`, `typescript`, `python`:

```bash
npx skills add https://github.com/context-plugins/plugin-marketplace/tree/main/plugins/microsoft-defender-for-cloud/skills/<language>
```

Then ask a usage question (e.g. *"how do I authenticate this SDK with an API key?"*) to trigger the relevant skill.
