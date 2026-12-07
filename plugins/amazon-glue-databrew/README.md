# Amazon Glue Databrew SDK Plugin

A plugin whose skills teach a coding agent to install and use the APIMatic-generated **Amazon Glue Databrew SDK**, in C#/.NET, Python, TypeScript. Every SDK fact the skills state is grounded in the SDK's own source and generated documentation, not in what a model remembers about this API.

## What's inside

One skill set per language. The entry point is that language's getting-started skill, which carries what is specific to this SDK; the rest are API-agnostic and describe how to use any SDK the same generator produces.

| Language | Skill prefix | Skills |
| --- | --- | --- |
| C#/.NET | `dotnet-` | `dotnet-authentication`, `dotnet-calling-endpoints`, `dotnet-client-initialization`, `dotnet-configuration-resilience`, `dotnet-error-handling`, `dotnet-getting-started`, `dotnet-integrate-amazon-glue-databrew`, `dotnet-models`, `dotnet-testing`, `dotnet-upgrade-amazon-glue-databrew` |
| Python | `python-` | `python-authentication`, `python-calling-endpoints`, `python-client-initialization`, `python-configuration-resilience`, `python-error-handling`, `python-event-streams`, `python-file-handling`, `python-getting-started`, `python-integrate-amazon-glue-databrew`, `python-models`, `python-testing`, `python-upgrade-amazon-glue-databrew` |
| TypeScript | `typescript-` | `typescript-authentication`, `typescript-calling-endpoints`, `typescript-client-initialization`, `typescript-configuration-resilience`, `typescript-error-handling`, `typescript-event-streams`, `typescript-getting-started`, `typescript-integrate-amazon-glue-databrew`, `typescript-models`, `typescript-testing`, `typescript-upgrade-amazon-glue-databrew` |
