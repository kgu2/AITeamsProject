# AgentOps

AgentOps turns a plain-language request into a tested Salesforce change. Five AI agents analyze, design, build, test and review it. A person approves each important step. The result is a GitHub pull request, and merging it deploys the change to Salesforce.

It runs inside a Salesforce org, written in Apex and Lightning Web Components.

```text
You describe what you want
  → Business Analyst writes the requirements    → you approve
  → Solution Architect designs the change       → you approve
  → Developer writes it, QA and Code Reviewer check it → you approve the exact code
  → AgentOps opens a pull request and waits for the tests on GitHub
  → you merge                                   → GitHub deploys it to Salesforce
```

**AgentOps never merges and never deploys.** It cannot write to `main`, and no agent can approve anything.

## Documentation

| You want to                            | Read                                 |
| -------------------------------------- | ------------------------------------ |
| Use it: ask, approve, fix problems     | [User guide](docs/GUIDE.md)          |
| Show it to somebody                    | [Demo script](docs/DEMO.md)          |
| Install it, connect GitHub, deploy     | [Setup](docs/SETUP.md)               |
| Understand how it is built             | [Architecture](docs/ARCHITECTURE.md) |
| Look up a setting, limit, tool or code | [Reference](docs/REFERENCE.md)       |
| Know how well and how fast it works    | [Quality and speed](docs/QUALITY.md) |
| Know what is protected and what is not | [Security](docs/SECURITY.md)         |
| See what was done and what is open     | [History](docs/HISTORY.md)           |
| See what is planned next               | [Roadmap](docs/ROADMAP.md)           |

## What is in this repository

| Folder                                                           | Content                                            |
| ---------------------------------------------------------------- | -------------------------------------------------- |
| [force-app/main/default/classes](force-app/main/default/classes) | The workflow engine, agents, tools and their tests |
| [force-app/main/default/lwc](force-app/main/default/lwc)         | The screens                                        |
| [force-app/main/default/objects](force-app/main/default/objects) | Seven objects and the tool settings                |
| [scripts/apex](scripts/apex)                                     | Setup and check scripts                            |
| [scripts/benchmark](scripts/benchmark)                           | Ten fixed requests that measure quality            |
| [docs/examples](docs/examples)                                   | Two complete workflows and a sample `AGENTS.md`    |

The agents do not change this repository. They work in a second one, [agentops-sandbox](https://github.com/kgu2/agentops-sandbox), which holds the code they build and the GitHub workflows that test and deploy it.

## Quick start

```bash
npm ci
npm run lint
npm run test:unit
sf project deploy start --target-org my-org
```

Then follow [Setup](docs/SETUP.md) for access, keys, the project and the workflow. Never use a production org.

## Status

A working prototype in one Developer Edition org, used by one person. It is not a packaged product. See the [accepted limits](docs/HISTORY.md#accepted-limits) and the [remaining risks](docs/SECURITY.md#remaining-risks).
