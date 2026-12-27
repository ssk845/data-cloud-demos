# NN: <Video title>

The code from the Data Cloud video on <topic>. [Watch the video](<link>)

<Two or three sentences: what gets built, and what the demo measures or shows.>

> **A learning demo, not production guidance.** It uses made-up data and is meant
> for a subscription you use for experiments.

## What's in this folder

| Path | What it does |
|---|---|
| `infra/` | <Terraform, if any> |
| `app/` | <scripts> |
| `scripts/` | <setup and teardown> |
| `../.github/workflows/NN-<name>-deploy.yml` | <pipeline, if any> |

## What you need

- <tools and accounts>

## Run it

1. <setup>
2. <deploy>
3. <run the demo>
4. <clean up>

## Troubleshooting

- <errors you hit while building it, and the fix>

## Before you use this anywhere real

- <what a production version would add>

---

### Checklist for a new demo folder (delete this section)

- Copy `_template/` to `NN-<short-name>/`, using the next number.
- Pipelines go in the root `.github/workflows/`, named `NN-<name>-deploy.yml` and
  `NN-<name>-destroy.yml`. Give each a `paths:` filter for its own folder,
  `working-directory: NN-<short-name>/infra`, its own `concurrency` group, and its own
  Terraform state `key`.
- Repository variables are shared by every demo. Reuse `AZURE_CLIENT_ID`,
  `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID` and the `TFSTATE_` ones. Prefix anything
  specific to the demo, like `NN_RESOURCE_GROUP_NAME`.
- If the demo needs a new resource group, give the pipeline's identity a role on it.
- Pin actions to a commit SHA and Python packages to exact versions.
- Add a row for it to the table in the root README.
- Videos without a demo don't need a folder.
