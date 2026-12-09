# Context Plugins Marketplace

**SDK-native API context, delivered directly into your AI coding agent.**

[![Product Page](https://img.shields.io/badge/Product-Context%20Plugins-blue)](https://www.apimatic.io/product/context-plugins)
[![Claude Code](https://img.shields.io/badge/Claude%20Code-supported-purple?logo=anthropic&logoColor=white)](#install-a-plugin)
[![Cursor](https://img.shields.io/badge/Cursor-supported-orange?logo=cursor&logoColor=white)](#install-a-plugin)
[![VS Code](https://img.shields.io/badge/VS%20Code-supported-007ACC?logo=visualstudiocode&logoColor=white)](#install-a-plugin)

---

## What this is

Coding agents hallucinate APIs. They are trained on public code and documentation — much of it
outdated — and have no awareness of the API version you are actually on, the current SDK, or the
integration workflow the SDK author recommends.

This repository is the **`context-plugins` marketplace**: a collection of **<!-- BEGIN:PLUGIN_COUNT -->160<!-- END:PLUGIN_COUNT --> plugins**, one per
API, that give your agent authoritative, version-aware, SDK-native context at the moment it's
needed. Every plugin is generated from the API's definition and its APIMatic-generated SDKs, so the
agent is grounded in the real SDK contract instead of guessing from memory.

Each plugin works in **Claude Code**, **Cursor**, and **VS Code (Copilot)**.

## Install a plugin

The plugins here are installed with the [`context-plugins`](https://github.com/apimatic/context-plugins-installer)
CLI, which installs into every AI coding assistant on your machine with one command:

```bash
npx context-plugins install paypal
```

To see everything this marketplace offers:

```bash
npx context-plugins list
```

Node.js 18+ is all you need — the CLI is not installed globally, `npx` runs it from a cache.
See the [installer README](https://github.com/apimatic/context-plugins-installer#readme) for
options, uninstalling, and troubleshooting.

### From skills.sh

The skills here are also installable with the [`skills`](https://github.com/vercel-labs/skills)
CLI, which covers Claude Code, Cursor, Copilot, Codex, Windsurf, Zed and
[70+ other agents](https://skills.sh). Install one API for one language:

```bash
npx skills add https://github.com/context-plugins/plugin-marketplace/tree/main/plugins/paypal/skills/python
```

That installs the whole language pack — the `python-integrate-paypal` entry skill, the SDK map it
reads, and the shared SDK-pattern skills. Swap `python` for `dotnet` or `typescript`, and `paypal`
for any plugin id in [`.claude-plugin/marketplace.json`](.claude-plugin/marketplace.json).

To see what a pack contains without installing it, add `--list`.

<details>
<summary><strong>Adding the marketplace to Claude Code directly</strong></summary>

The CLI does this for you, but if you would rather drive Claude Code yourself:

```bash
claude plugin marketplace add context-plugins/plugin-marketplace
claude plugin install paypal@context-plugins --scope user
```

Then run `/reload-plugins`, or start a new `claude` session.

</details>

## Available plugins

<!-- BEGIN:PLUGIN_COUNT -->160<!-- END:PLUGIN_COUNT --> plugins, listed in [`.claude-plugin/marketplace.json`](.claude-plugin/marketplace.json).
The **Languages** column is the set of SDK languages that plugin ships skills for.

<!-- This table is generated from plugins/ by .github/scripts/sync_marketplace.py. Do not edit by
     hand — edits between the markers are overwritten on the next sync. To change a row, change
     the plugin's own .claude-plugin/plugin.json (displayName) or its skills/ directories. -->
<!-- BEGIN:PLUGIN_TABLE -->
| Plugin | API | Languages |
| --- | --- | --- |
| [`0xarchive`](plugins/0xarchive/) | 0xarchive | .NET, TS, Python |
| [`0xinsider-com`](plugins/0xinsider-com/) | 0xinsider Com | .NET, TS, Python |
| [`1password`](plugins/1password/) | 1password | .NET, TS, Python |
| [`6sense`](plugins/6sense/) | 6sense | .NET, TS, Python |
| [`act`](plugins/act/) | Act | .NET, TS, Python |
| [`act-on`](plugins/act-on/) | Act On | .NET, TS, Python |
| [`activecampaign`](plugins/activecampaign/) | Activecampaign | .NET, TS, Python |
| [`adanos-market-sentiment-api`](plugins/adanos-market-sentiment-api/) | Adanos Market Sentiment Api | .NET, TS, Python |
| [`addevent`](plugins/addevent/) | Addevent | .NET, TS, Python |
| [`adobe-campaign`](plugins/adobe-campaign/) | Adobe Campaign | .NET, TS, Python |
| [`aembit`](plugins/aembit/) | Aembit | .NET, TS, Python |
| [`affiliaterail-com`](plugins/affiliaterail-com/) | Affiliaterail Com | .NET, TS, Python |
| [`agendaforge-app`](plugins/agendaforge-app/) | Agendaforge App | .NET, TS, Python |
| [`ahasend`](plugins/ahasend/) | Ahasend | .NET, TS, Python |
| [`aicontentdrop-com`](plugins/aicontentdrop-com/) | Aicontentdrop Com | .NET, TS, Python |
| [`aidelly-ai`](plugins/aidelly-ai/) | Aidelly Ai | .NET, TS, Python |
| [`airtable`](plugins/airtable/) | Airtable | .NET, TS, Python |
| [`airwallex`](plugins/airwallex/) | Airwallex | .NET, TS, Python |
| [`akta-pro`](plugins/akta-pro/) | Akta Pro | .NET, TS, Python |
| [`alpaca`](plugins/alpaca/) | Alpaca | .NET, TS, Python |
| [`alphai`](plugins/alphai/) | Alphai | .NET, TS, Python |
| [`alphaloops`](plugins/alphaloops/) | Alphaloops | .NET, TS, Python |
| [`amazon-amplify`](plugins/amazon-amplify/) | Amazon Amplify | .NET, TS, Python |
| [`amazon-appflow`](plugins/amazon-appflow/) | Amazon Appflow | .NET, TS, Python |
| [`amazon-application-migration-service`](plugins/amazon-application-migration-service/) | Amazon Application Migration Service | .NET, TS, Python |
| [`amazon-appsync`](plugins/amazon-appsync/) | Amazon Appsync | .NET, TS, Python |
| [`amazon-athena`](plugins/amazon-athena/) | Amazon Athena | .NET, TS, Python |
| [`amazon-audit-manager`](plugins/amazon-audit-manager/) | Amazon Audit Manager | .NET, TS, Python |
| [`amazon-aurora`](plugins/amazon-aurora/) | Amazon Aurora | .NET, TS, Python |
| [`amazon-aurora-dsql`](plugins/amazon-aurora-dsql/) | Amazon Aurora Dsql | .NET, TS, Python |
| [`amazon-b2b-data-interchange`](plugins/amazon-b2b-data-interchange/) | Amazon B2b Data Interchange | .NET, TS, Python |
| [`amazon-billing-and-cost-management`](plugins/amazon-billing-and-cost-management/) | Amazon Billing And Cost Management | .NET, TS, Python |
| [`amazon-certificate-manager`](plugins/amazon-certificate-manager/) | Amazon Certificate Manager | .NET, TS, Python |
| [`amazon-clean-rooms`](plugins/amazon-clean-rooms/) | Amazon Clean Rooms | .NET, TS, Python |
| [`amazon-cloud-map`](plugins/amazon-cloud-map/) | Amazon Cloud Map | .NET, TS, Python |
| [`amazon-cloud-wan`](plugins/amazon-cloud-wan/) | Amazon Cloud Wan | .NET, TS, Python |
| [`amazon-cloud9`](plugins/amazon-cloud9/) | Amazon Cloud9 | .NET, TS, Python |
| [`amazon-cloudformation`](plugins/amazon-cloudformation/) | Amazon Cloudformation | .NET, TS, Python |
| [`amazon-cloudhsm`](plugins/amazon-cloudhsm/) | Amazon Cloudhsm | .NET, TS, Python |
| [`amazon-cloudsearch`](plugins/amazon-cloudsearch/) | Amazon Cloudsearch | .NET, TS, Python |
| [`amazon-cloudtrail`](plugins/amazon-cloudtrail/) | Amazon Cloudtrail | .NET, TS, Python |
| [`amazon-cloudwatch`](plugins/amazon-cloudwatch/) | Amazon Cloudwatch | .NET, TS, Python |
| [`amazon-codeartifact`](plugins/amazon-codeartifact/) | Amazon Codeartifact | .NET, TS, Python |
| [`amazon-codecatalyst`](plugins/amazon-codecatalyst/) | Amazon Codecatalyst | .NET, TS, Python |
| [`amazon-codecommit`](plugins/amazon-codecommit/) | Amazon Codecommit | .NET, TS, Python |
| [`amazon-codedeploy`](plugins/amazon-codedeploy/) | Amazon Codedeploy | .NET, TS, Python |
| [`amazon-codeguru-profiler`](plugins/amazon-codeguru-profiler/) | Amazon Codeguru Profiler | .NET, TS, Python |
| [`amazon-codepipeline`](plugins/amazon-codepipeline/) | Amazon Codepipeline | .NET, TS, Python |
| [`amazon-cognito`](plugins/amazon-cognito/) | Amazon Cognito | .NET, TS, Python |
| [`amazon-comprehend`](plugins/amazon-comprehend/) | Amazon Comprehend | .NET, TS, Python |
| [`amazon-compute-optimizer`](plugins/amazon-compute-optimizer/) | Amazon Compute Optimizer | .NET, TS, Python |
| [`amazon-config`](plugins/amazon-config/) | Amazon Config | .NET, TS, Python |
| [`amazon-connect`](plugins/amazon-connect/) | Amazon Connect | .NET, TS, Python |
| [`amazon-control-tower`](plugins/amazon-control-tower/) | Amazon Control Tower | .NET, TS, Python |
| [`amazon-data-exchange`](plugins/amazon-data-exchange/) | Amazon Data Exchange | .NET, TS, Python |
| [`amazon-data-lifecycle-manager`](plugins/amazon-data-lifecycle-manager/) | Amazon Data Lifecycle Manager | .NET, TS, Python |
| [`amazon-data-pipeline`](plugins/amazon-data-pipeline/) | Amazon Data Pipeline | .NET, TS, Python |
| [`amazon-datasync`](plugins/amazon-datasync/) | Amazon Datasync | .NET, TS, Python |
| [`amazon-datazone`](plugins/amazon-datazone/) | Amazon Datazone | .NET, TS, Python |
| [`amazon-deadline-cloud`](plugins/amazon-deadline-cloud/) | Amazon Deadline Cloud | .NET, TS, Python |
| [`amazon-detective`](plugins/amazon-detective/) | Amazon Detective | .NET, TS, Python |
| [`amazon-device-farm`](plugins/amazon-device-farm/) | Amazon Device Farm | .NET, TS, Python |
| [`amazon-devops-guru`](plugins/amazon-devops-guru/) | Amazon Devops Guru | .NET, TS, Python |
| [`amazon-direct-connect`](plugins/amazon-direct-connect/) | Amazon Direct Connect | .NET, TS, Python |
| [`amazon-directory-service`](plugins/amazon-directory-service/) | Amazon Directory Service | .NET, TS, Python |
| [`amazon-dms`](plugins/amazon-dms/) | Amazon Dms | .NET, TS, Python |
| [`amazon-documentdb`](plugins/amazon-documentdb/) | Amazon Documentdb | .NET, TS, Python |
| [`amazon-dynamodb`](plugins/amazon-dynamodb/) | Amazon Dynamodb | .NET, TS, Python |
| [`amazon-ebs`](plugins/amazon-ebs/) | Amazon Ebs | .NET, TS, Python |
| [`amazon-ec2`](plugins/amazon-ec2/) | Amazon Ec2 | .NET, TS, Python |
| [`amazon-ec2-auto-scaling`](plugins/amazon-ec2-auto-scaling/) | Amazon Ec2 Auto Scaling | .NET, TS, Python |
| [`amazon-ec2-image-builder`](plugins/amazon-ec2-image-builder/) | Amazon Ec2 Image Builder | .NET, TS, Python |
| [`amazon-ecr`](plugins/amazon-ecr/) | Amazon Ecr | .NET, TS, Python |
| [`amazon-ecs`](plugins/amazon-ecs/) | Amazon Ecs | .NET, TS, Python |
| [`amazon-efs`](plugins/amazon-efs/) | Amazon Efs | .NET, TS, Python |
| [`amazon-eks`](plugins/amazon-eks/) | Amazon Eks | .NET, TS, Python |
| [`amazon-elastic-load-balancing`](plugins/amazon-elastic-load-balancing/) | Amazon Elastic Load Balancing | .NET, TS, Python |
| [`amazon-elasticache`](plugins/amazon-elasticache/) | Amazon Elasticache | .NET, TS, Python |
| [`amazon-emr`](plugins/amazon-emr/) | Amazon Emr | .NET, TS, Python |
| [`amazon-entity-resolution`](plugins/amazon-entity-resolution/) | Amazon Entity Resolution | .NET, TS, Python |
| [`amazon-eventbridge`](plugins/amazon-eventbridge/) | Amazon Eventbridge | .NET, TS, Python |
| [`amazon-eventbridge-pipes`](plugins/amazon-eventbridge-pipes/) | Amazon Eventbridge Pipes | .NET, TS, Python |
| [`amazon-eventbridge-scheduler`](plugins/amazon-eventbridge-scheduler/) | Amazon Eventbridge Scheduler | .NET, TS, Python |
| [`amazon-fault-injection-simulator`](plugins/amazon-fault-injection-simulator/) | Amazon Fault Injection Simulator | .NET, TS, Python |
| [`amazon-firewall-manager`](plugins/amazon-firewall-manager/) | Amazon Firewall Manager | .NET, TS, Python |
| [`amazon-forecast`](plugins/amazon-forecast/) | Amazon Forecast | .NET, TS, Python |
| [`amazon-fraud-detector`](plugins/amazon-fraud-detector/) | Amazon Fraud Detector | .NET, TS, Python |
| [`amazon-freertos`](plugins/amazon-freertos/) | Amazon Freertos | .NET, TS, Python |
| [`amazon-gamelift`](plugins/amazon-gamelift/) | Amazon Gamelift | .NET, TS, Python |
| [`amazon-global-accelerator`](plugins/amazon-global-accelerator/) | Amazon Global Accelerator | .NET, TS, Python |
| [`amazon-glue-databrew`](plugins/amazon-glue-databrew/) | Amazon Glue Databrew | .NET, TS, Python |
| [`amazon-ground-station`](plugins/amazon-ground-station/) | Amazon Ground Station | .NET, TS, Python |
| [`amazon-guardduty`](plugins/amazon-guardduty/) | Amazon Guardduty | .NET, TS, Python |
| [`amazon-health-dashboard`](plugins/amazon-health-dashboard/) | Amazon Health Dashboard | .NET, TS, Python |
| [`amazon-healthimaging`](plugins/amazon-healthimaging/) | Amazon Healthimaging | .NET, TS, Python |
| [`amazon-healthomics`](plugins/amazon-healthomics/) | Amazon Healthomics | .NET, TS, Python |
| [`amazon-iam`](plugins/amazon-iam/) | Amazon Iam | .NET, TS, Python |
| [`amazon-iam-access-analyzer`](plugins/amazon-iam-access-analyzer/) | Amazon Iam Access Analyzer | .NET, TS, Python |
| [`amazon-iam-identity-center`](plugins/amazon-iam-identity-center/) | Amazon Iam Identity Center | .NET, TS, Python |
| [`amazon-incident-manager`](plugins/amazon-incident-manager/) | Amazon Incident Manager | .NET, TS, Python |
| [`amazon-inspector`](plugins/amazon-inspector/) | Amazon Inspector | .NET, TS, Python |
| [`amazon-interactive-video-service`](plugins/amazon-interactive-video-service/) | Amazon Interactive Video Service | .NET, TS, Python |
| [`amazon-iot-core`](plugins/amazon-iot-core/) | Amazon Iot Core | .NET, TS, Python |
| [`amazon-iot-device-defender`](plugins/amazon-iot-device-defender/) | Amazon Iot Device Defender | .NET, TS, Python |
| [`amazon-iot-device-management`](plugins/amazon-iot-device-management/) | Amazon Iot Device Management | .NET, TS, Python |
| [`amazon-iot-fleetwise`](plugins/amazon-iot-fleetwise/) | Amazon Iot Fleetwise | .NET, TS, Python |
| [`amazon-iot-greengrass`](plugins/amazon-iot-greengrass/) | Amazon Iot Greengrass | .NET, TS, Python |
| [`amazon-iot-sitewise`](plugins/amazon-iot-sitewise/) | Amazon Iot Sitewise | .NET, TS, Python |
| [`amazon-iot-twinmaker`](plugins/amazon-iot-twinmaker/) | Amazon Iot Twinmaker | .NET, TS, Python |
| [`amazon-kendra`](plugins/amazon-kendra/) | Amazon Kendra | .NET, TS, Python |
| [`amazon-keyspaces`](plugins/amazon-keyspaces/) | Amazon Keyspaces | .NET, TS, Python |
| [`amazon-kinesis-firehose`](plugins/amazon-kinesis-firehose/) | Amazon Kinesis Firehose | .NET, TS, Python |
| [`amazon-kinesis-video-streams`](plugins/amazon-kinesis-video-streams/) | Amazon Kinesis Video Streams | .NET, TS, Python |
| [`amazon-kms`](plugins/amazon-kms/) | Amazon Kms | .NET, TS, Python |
| [`amazon-lake-formation`](plugins/amazon-lake-formation/) | Amazon Lake Formation | .NET, TS, Python |
| [`amazon-lex`](plugins/amazon-lex/) | Amazon Lex | .NET, TS, Python |
| [`amazon-license-manager`](plugins/amazon-license-manager/) | Amazon License Manager | .NET, TS, Python |
| [`amazon-lightsail`](plugins/amazon-lightsail/) | Amazon Lightsail | .NET, TS, Python |
| [`amazon-location-service`](plugins/amazon-location-service/) | Amazon Location Service | .NET, TS, Python |
| [`amazon-macie`](plugins/amazon-macie/) | Amazon Macie | .NET, TS, Python |
| [`amazon-mainframe-modernization`](plugins/amazon-mainframe-modernization/) | Amazon Mainframe Modernization | .NET, TS, Python |
| [`amazon-managed-apache-flink`](plugins/amazon-managed-apache-flink/) | Amazon Managed Apache Flink | .NET, TS, Python |
| [`amazon-managed-blockchain`](plugins/amazon-managed-blockchain/) | Amazon Managed Blockchain | .NET, TS, Python |
| [`amazon-managed-grafana`](plugins/amazon-managed-grafana/) | Amazon Managed Grafana | .NET, TS, Python |
| [`amazon-managed-prometheus`](plugins/amazon-managed-prometheus/) | Amazon Managed Prometheus | .NET, TS, Python |
| [`amazon-mediaconnect`](plugins/amazon-mediaconnect/) | Amazon Mediaconnect | .NET, TS, Python |
| [`amazon-mediaconvert`](plugins/amazon-mediaconvert/) | Amazon Mediaconvert | .NET, TS, Python |
| [`amazon-medialive`](plugins/amazon-medialive/) | Amazon Medialive | .NET, TS, Python |
| [`amazon-mediapackage`](plugins/amazon-mediapackage/) | Amazon Mediapackage | .NET, TS, Python |
| [`amazon-mediatailor`](plugins/amazon-mediatailor/) | Amazon Mediatailor | .NET, TS, Python |
| [`amazon-msk`](plugins/amazon-msk/) | Amazon Msk | .NET, TS, Python |
| [`amazon-neptune`](plugins/amazon-neptune/) | Amazon Neptune | .NET, TS, Python |
| [`amazon-network-firewall`](plugins/amazon-network-firewall/) | Amazon Network Firewall | .NET, TS, Python |
| [`amazon-opensearch`](plugins/amazon-opensearch/) | Amazon Opensearch | .NET, TS, Python |
| [`amazon-organizations`](plugins/amazon-organizations/) | Amazon Organizations | .NET, TS, Python |
| [`amazon-outposts`](plugins/amazon-outposts/) | Amazon Outposts | .NET, TS, Python |
| [`amazon-parallel-computing-service`](plugins/amazon-parallel-computing-service/) | Amazon Parallel Computing Service | .NET, TS, Python |
| [`aws-api-gateway`](plugins/aws-api-gateway/) | Aws Api Gateway | .NET, TS, Python |
| [`binance`](plugins/binance/) | Binance | .NET, TS, Python |
| [`browser-use`](plugins/browser-use/) | Browser Use | .NET, TS, Python |
| [`browserstack`](plugins/browserstack/) | Browserstack | .NET, TS, Python |
| [`carsxe`](plugins/carsxe/) | Carsxe | .NET, TS, Python |
| [`cloro`](plugins/cloro/) | Cloro | .NET, TS, Python |
| [`coingecko`](plugins/coingecko/) | Coin Gecko | .NET, TS, Python |
| [`compabase`](plugins/compabase/) | Compabase | .NET, TS, Python |
| [`cosmic`](plugins/cosmic/) | Cosmic | .NET, TS, Python |
| [`finnhub`](plugins/finnhub/) | Finnhub API | .NET, TS, Python |
| [`firecrawl`](plugins/firecrawl/) | Firecrawl API | .NET, TS, Python |
| [`frankfurter`](plugins/frankfurter/) | Frankfurter API | .NET, TS, Python |
| [`notion`](plugins/notion/) | Notion API | .NET, TS, Python |
| [`oddsrelay`](plugins/oddsrelay/) | Oddsrelay | .NET, TS, Python |
| [`paypal`](plugins/paypal/) | PayPal | .NET, TS, Python |
| [`sapling`](plugins/sapling/) | Sapling | .NET, TS, Python |
| [`serpapi`](plugins/serpapi/) | Serpapi | .NET, TS, Python |
| [`shortcut`](plugins/shortcut/) | Shortcut | .NET, TS, Python |
| [`slack`](plugins/slack/) | Slack Web API | .NET, TS, Python |
| [`sportsdata`](plugins/sportsdata/) | SportsDataIO | .NET, TS, Python |
| [`square`](plugins/square/) | Square | .NET, TS, Python |
| [`twilio`](plugins/twilio/) | Twilio | .NET, TS, Python |
| [`workfront`](plugins/workfront/) | Workfront | .NET, TS, Python |
<!-- END:PLUGIN_TABLE -->

> Plugin ids change occasionally. `npx context-plugins list` is always the live source of truth.

## What's inside a plugin

Every plugin is a set of **skills** — Markdown files your agent loads on demand, by description.
Each supported language ships the same eight:

| Skill | Covers |
| --- | --- |
| `{lang}-getting-started` | SDK identity, install, and how to navigate the generated source |
| `{lang}-client-initialization` | Constructing and configuring the client |
| `{lang}-authentication` | Every auth scheme the API supports |
| `{lang}-calling-endpoints` | Method signatures, request models, reading responses |
| `{lang}-models` | Unions, enums, collections, dates, unknown fields |
| `{lang}-error-handling` | Which exception is thrown, and what it carries |
| `{lang}-configuration-resilience` | Retries, timeouts, pagination, logging |
| `{lang}-testing` | The test seam, and how to stub it |

The `getting-started` skill is the entry point: it directs the agent to clone and grep the real SDK
source, so every fact is grounded in the actual contract rather than model knowledge.

Across the marketplace that's **<!-- BEGIN:LANGUAGE_PACK_COUNT -->480<!-- END:LANGUAGE_PACK_COUNT --> language packs and <!-- BEGIN:SKILL_COUNT -->5,233<!-- END:SKILL_COUNT --> skills**. See
[`plugins/paypal/README.md`](plugins/paypal/README.md) for a worked example.

## Repository structure

```
.claude-plugin/marketplace.json    the registry Claude Code reads
.cursor-plugin/marketplace.json    the same registry, Cursor format
skills.sh.json                     groups the skills by API on the skills.sh repo page
plugins/<plugin-id>/
  plugin.json                      manifest (VS Code / Copilot format)
  .claude-plugin/plugin.json       Claude Code manifest
  .cursor-plugin/plugin.json       Cursor manifest
  README.md                        what this plugin covers
  assets/logo.svg
  skills/<language>/<skill>/SKILL.md
docs/cross-platform-agents.md      authoring agents that work across all three IDEs
```

Each plugin carries one manifest per IDE so the same folder installs cleanly into Claude Code,
Cursor, and VS Code.

## Contributing

To add a plugin:

1. Create `plugins/<plugin-id>/` following the structure above. Use a kebab-case id — it's what
   users type after `install`, and it must match the `name` in every manifest.
2. Add all three manifests, plus a `README.md` describing the API and the languages covered.
3. Register it in **both** `.claude-plugin/marketplace.json` and `.cursor-plugin/marketplace.json`.
4. Verify with `npx context-plugins list` and a real install.

Writing agents that work across all three assistants is covered in
[`docs/cross-platform-agents.md`](docs/cross-platform-agents.md).

Renaming a plugin breaks the id users have already installed, so treat ids as a public contract.

## Learn more

- [APIMatic Context Plugins](https://www.apimatic.io/product/context-plugins) — the product
- [`context-plugins` CLI](https://github.com/apimatic/context-plugins-installer) — the installer

## License

MIT — see [LICENSE.txt](LICENSE.txt).
