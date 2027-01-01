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

## Start here

| You want to                            | Read                                               |
| -------------------------------------- | -------------------------------------------------- |
| See it work                            | [Demo script](docs/DEMO.md)                        |
| Understand how it is built             | [Architecture](docs/ARCHITECTURE.md)               |
| Know how well it works                 | [Quality measurement](docs/quality-measurement.md) |
| Know what is protected and what is not | [Security tests and risks](docs/security-tests.md) |
| See what is done and what is open      | [Roadmap](docs/roadmap-sprint-8-9.md)              |

## What is in this repository

| Folder                                                           | Content                                            |
| ---------------------------------------------------------------- | -------------------------------------------------- |
| [force-app/main/default/classes](force-app/main/default/classes) | The workflow engine, agents, tools and their tests |
| [force-app/main/default/lwc](force-app/main/default/lwc)         | The screens                                        |
| [force-app/main/default/objects](force-app/main/default/objects) | Seven objects and the tool settings                |
| [scripts/apex](scripts/apex)                                     | Setup and check scripts                            |
| [scripts/benchmark](scripts/benchmark)                           | Ten fixed requirements that measure quality        |
| [docs](docs)                                                     | Guides, decisions and sprint reviews               |

The agents do not change this repository. They work in a second one, [agentops-sandbox](https://github.com/kgu2/agentops-sandbox), which holds the code they build and the GitHub workflows that test and deploy it.

## Set up in a new org

You need the Salesforce CLI, Node 22, a Developer Edition org or sandbox, an OpenAI API key and a GitHub repository for the agents to work in. Never use a production org.

1. Install and check the project.

   ```bash
   npm ci
   npm run lint
   npm run test:unit
   ```

2. Deploy it, then give yourself access.

   ```bash
   sf project deploy start --target-org my-org
   sf org assign permset --target-org my-org --name AgentOps_Access --name AgentOps_Workflow_Manager
   ```

3. In Setup → **Named Credentials** → **External Credentials**, enter the OpenAI key and the [GitHub token](docs/github-connectivity.md). Keys are stored only there.
4. Run the setup scripts.

   ```bash
   sf apex run --target-org my-org --file scripts/apex/seedCoreAgents.apex
   sf apex run --target-org my-org --file scripts/apex/setupRecovery.apex
   sf apex run --target-org my-org --file scripts/apex/setupCleanup.apex
   ```

5. In **AgentOps → AI Projects**, create a project, connect the repository and [choose its tests](docs/github-actions.md).
6. In **Workflow Configuration**, create and publish a workflow. Enter its key in **Build Tab Workflow Key** on the project. The **Build** tab is then ready.

Deployment from GitHub to Salesforce is set up separately. See the [auto-deploy plan](docs/auto-deploy-plan.md).

## Work on this project

| Command                                | What it does                                                   |
| -------------------------------------- | -------------------------------------------------------------- |
| `npm run lint`                         | Checks the Lightning code                                      |
| `npm run test:unit`                    | Runs the Lightning tests                                       |
| `npm run scan`                         | Scans for security and quality problems                        |
| `node scripts/related-tests.mjs --run` | Runs the Apex tests related to your changes, in `agentops-dev` |

GitHub runs the first three on every push. Apex tests need an org, so GitHub does not run them.

A full Apex run saves about 450 Files, and a Developer Edition org allows 2,500 a day, shared with the agents. Run only the related tests during the day and the full set before a release.

## Status

A working prototype in one Developer Edition org, used by one person. It is not a packaged product. Known limits are listed in the [roadmap](docs/roadmap-sprint-8-9.md) and in [security tests and risks](docs/security-tests.md).
