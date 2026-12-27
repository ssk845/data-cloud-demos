# 01: Vector search in Azure Cosmos DB, deployed with a pipeline

▶ **Watch the video:** [One Setting Cut My Vector Query Cost 20x](https://youtu.be/E2MkFgrCHPM)

The code from the Data Cloud video on vector search in Azure Cosmos DB for NoSQL.
All paths below are relative to this folder, and all commands run from the repo root
unless they say otherwise.

A GitHub Actions pipeline uses Terraform to deploy a Cosmos DB account with two
containers. Both have the same vector policy, but only one has a vector index.
A Python script loads the same 2,000 products into both and runs the same
similarity search on each, so you can compare the cost.

> **A learning demo, not production guidance.** It uses made-up data and is meant
> for a subscription you use for experiments. Review it against your own security,
> network and change-control standards before you reuse any of it.

## What's in the repo

| Path | What it does |
|---|---|
| `infra/` | Terraform for the Cosmos DB account (keys off, Entra ID only), the database, the two containers (through AzAPI), your data role, and Azure OpenAI with a `text-embedding-3-small` deployment |
| `../.github/workflows/01-cosmos-deploy.yml` | Runs `terraform plan` on pull requests and `terraform apply` on merge to main, signing in with OIDC |
| `../.github/workflows/01-cosmos-destroy.yml` | Manual destroy. You confirm by typing the account name |
| `scripts/bootstrap.sh` | One-time setup: resource groups, state storage, the app registration the pipeline signs in as, and its federated credentials |
| `scripts/teardown.sh` | Removes everything, including what bootstrap created |
| `app/load.py` | Builds 2,000 products, embeds them with Azure OpenAI, and writes them to both containers |
| `app/compare.py` | Runs the same `VectorDistance` query on both containers and prints the RU cost and time |

### Why AzAPI for the containers

`azurerm_cosmosdb_sql_container` (azurerm 5.16) can't set a vector embedding policy
or vector indexes yet. AzAPI calls the ARM API directly, using the stable
`2026-07-15` version, which supports both.

## What you need

- An Azure subscription where you can create resources and assign roles
- [Azure CLI](https://learn.microsoft.com/cli/azure/install-azure-cli), [Git](https://git-scm.com/) (on Windows, run the scripts in Git Bash), Python 3.10 or newer
- A GitHub account, and your own copy of this repo (fork it)

## Run it

**1. Set up Azure once.** Sign in, pick your subscription, then run the setup script
from the repo root in Git Bash:

```bash
az login
az account set --subscription "<your subscription>"
GITHUB_REPO=<you>/data-cloud-demos LOCATION=canadaest ./01-cosmos-vector-cicd/scripts/bootstrap.sh
```

If your repo is private, either sign in the `gh` CLI first or add
`OWNER_ID=<id> REPO_ID=<id>` to the command. The script explains how to find them.

**2. Add the repository variables.** The script prints nine values. Add each one under
**Settings > Secrets and variables > Actions > Variables**, and pick a globally
unique `COSMOS_ACCOUNT_NAME`. None of them is a secret: the pipeline signs in with
OpenID Connect, so no password is stored anywhere.

**3. Deploy through a pull request.** Create a branch, change something under
`01-cosmos-vector-cicd/infra/`,
and open a pull request. The pipeline runs `terraform plan`, so you can read
exactly what will be created. Merge it, and `terraform apply` runs on main.

**4. Load the data and compare.** Set up Python, then point the scripts at what the
pipeline created.

Git Bash:
```bash
cd 01-cosmos-vector-cicd/app
python -m venv .venv && source .venv/Scripts/activate   # macOS/Linux: .venv/bin/activate
pip install -r requirements.txt
export COSMOS_ENDPOINT=$(az cosmosdb show -g rg-cosmos-vector-demo -n <account> --query documentEndpoint -o tsv)
export AOAI_ENDPOINT=https://<account>-aoai.openai.azure.com/
export AOAI_EMBED_DEPLOYMENT=text-embedding-3-small
```

PowerShell:
```powershell
cd 01-cosmos-vector-cicd/app
python -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -r requirements.txt
$env:COSMOS_ENDPOINT = az cosmosdb show -g rg-cosmos-vector-demo -n <account> --query documentEndpoint -o tsv
$env:AOAI_ENDPOINT = "https://<account>-aoai.openai.azure.com/"
$env:AOAI_EMBED_DEPLOYMENT = "text-embedding-3-small"
```

Then:
```bash
python load.py
python compare.py "something light to carry on a hiking trip" --runs 7
```

`load.py` takes a few minutes, because it writes 2,000 items to each container one
at a time. Embeddings are cached in `app/embeddings_cache.jsonl`, so reruns don't
call Azure OpenAI again.

After loading, the DiskANN index keeps building in the background for a while. If
the indexed container costs about as much as the other one, wait 15 to 30 minutes
and run `compare.py` again.

**5. Clean up.** Run the **01 Cosmos vector search: destroy** workflow from the Actions
tab to remove the Azure resources. When you're finished with the demo, also run
`./01-cosmos-vector-cicd/scripts/teardown.sh`, which removes the resource groups,
state storage, app registration and custom role. Then delete the repository variables.
The app registration is shared by every demo in this repo, so only run teardown when
you're done with all of them.

## Troubleshooting

- **The pipeline can't sign in** (`AADSTS700213`, no matching federated identity):
  the subject in the error must match one of the app's federated credentials. Run
  bootstrap again with the right `GITHUB_REPO`. It adds what's missing.
- **`AADSTS700016`, application not found:** the `AZURE_CLIENT_ID` variable still
  points to an app that was deleted. Copy the new value from bootstrap's output.
- **401 or 403 from the scripts right after a deploy:** new role assignments can take
  a few minutes to apply. Wait and try again.
- **Data Explorer shows a much higher RU cost than `compare.py`:** Data Explorer
  can't take parameters, so the 1,536 numbers of the vector end up in the query
  text, and that costs more. Try `compare.py --literal` to see the same effect.
  In an app, always pass the vector as a parameter.

## Before you use this anywhere real

This demo keeps things simple on purpose. For production you'd also want to:

- Protect the main branch (require a pull request and a review), because every push
  to main runs `terraform apply`.
- Give the plan job its own read-only identity, so a pull request can't change Azure.
- Use private endpoints for Cosmos DB and Azure OpenAI instead of public access.
- Pick an Azure OpenAI deployment type that keeps processing in your region if your
  data requires it.
