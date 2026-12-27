#!/usr/bin/env bash
# One-time setup with the Azure CLI. Sign in first (az login, then az account set)
# to a subscription you can use for a demo. Run it in Git Bash on Windows.
#
# Usage: GITHUB_REPO=<owner>/<repo> LOCATION=uksouth ./01-cosmos-vector-cicd/scripts/bootstrap.sh
# Safe to run again: it reuses what already exists.
set -euo pipefail

# Git Bash on Windows rewrites arguments that start with "/" (like /subscriptions/...)
# into Windows paths, which breaks Azure CLI scopes. This turns that off.
export MSYS_NO_PATHCONV=1

: "${GITHUB_REPO:?set GITHUB_REPO to owner/repo}"
LOCATION="${LOCATION:-uksouth}"
RG="${RG:-rg-cosmos-vector-demo}"
STATE_RG="${STATE_RG:-rg-tfstate}"
STATE_SA="${STATE_SA:-}"
APP_NAME="${APP_NAME:-gh-cosmos-vector-demo}"

# GitHub's OIDC token identifies the repo in its "sub" claim, in one of two forms:
#   repo:<owner>/<repo>:...                            (older repos)
#   repo:<owner>@<owner_id>/<repo>@<repo_id>:...       (repos created since July 2026)
# Azure gets a credential for each form, so either works. The numeric IDs come
# from the GitHub API. For a private repo, sign in the gh CLI or set OWNER_ID and
# REPO_ID yourself. The lookup runs first, so nothing is created if it fails.
OWNER="${GITHUB_REPO%%/*}"
REPO="${GITHUB_REPO##*/}"
if [[ -z "${OWNER_ID:-}" || -z "${REPO_ID:-}" ]]; then
  if command -v gh >/dev/null 2>&1 && IDS=$(gh api "repos/$GITHUB_REPO" --jq '"\(.owner.id) \(.id)"' 2>/dev/null); then
    read -r OWNER_ID REPO_ID <<<"$IDS"
  elif IDS=$(curl -fsS "https://api.github.com/repos/$GITHUB_REPO" 2>/dev/null | python -c 'import json,sys; d=json.load(sys.stdin); print(d["owner"]["id"], d["id"])' 2>/dev/null); then
    read -r OWNER_ID REPO_ID <<<"$IDS"
  fi
fi
if [[ -z "${OWNER_ID:-}" || -z "${REPO_ID:-}" ]]; then
  echo "ERROR: couldn't look up the GitHub owner and repo IDs for $GITHUB_REPO." >&2
  echo "Rerun with them set, for example:" >&2
  echo "  OWNER_ID=12345 REPO_ID=67890 GITHUB_REPO=$GITHUB_REPO ./01-cosmos-vector-cicd/scripts/bootstrap.sh" >&2
  echo "Find them with 'gh api repos/$GITHUB_REPO --jq \"\\(.owner.id) \\(.id)\"'," >&2
  echo "or in a failed pipeline's sign-in error: repo:<owner>@<OWNER_ID>/<repo>@<REPO_ID>:..." >&2
  exit 1
fi
PREFIXES=("repo:${OWNER}/${REPO}" "repo:${OWNER}@${OWNER_ID}/${REPO}@${REPO_ID}")
echo "Pipeline sign-in will trust: ${PREFIXES[*]}"

SUB_ID=$(az account show --query id -o tsv)
TENANT_ID=$(az account show --query tenantId -o tsv)

# Reuse the state storage account from an earlier run, or make a new name.
if [[ -z "$STATE_SA" ]]; then
  if [[ "$(az group exists -n "$STATE_RG")" == "true" ]]; then
    STATE_SA=$(az storage account list -g "$STATE_RG" --query "[?starts_with(name, 'sttfstate')].name | [0]" -o tsv)
  fi
  STATE_SA="${STATE_SA:-sttfstate$RANDOM$RANDOM}"
fi

az group create -n "$RG" -l "$LOCATION" -o none
az group create -n "$STATE_RG" -l "$LOCATION" -o none

# Terraform state storage, with shared keys off (Entra ID only).
az storage account create -n "$STATE_SA" -g "$STATE_RG" -l "$LOCATION" \
  --sku Standard_LRS --allow-shared-key-access false --min-tls-version TLS1_2 -o none
STATE_SA_ID=$(az storage account show -n "$STATE_SA" -g "$STATE_RG" --query id -o tsv)
MY_OBJECT_ID=$(az ad signed-in-user show --query id -o tsv)
az role assignment create --assignee-object-id "$MY_OBJECT_ID" --assignee-principal-type User \
  --role "Storage Blob Data Contributor" --scope "$STATE_SA_ID" -o none
echo "Waiting 60s for the storage role to apply..."
sleep 60
az storage container create -n tfstate --account-name "$STATE_SA" --auth-mode login -o none

# Lets you call the Azure OpenAI deployment that Terraform creates. Granted here
# because the pipeline's identity isn't allowed to assign roles.
az role assignment create --assignee-object-id "$MY_OBJECT_ID" --assignee-principal-type User \
  --role "Cognitive Services OpenAI User" --scope "/subscriptions/$SUB_ID/resourceGroups/$RG" -o none

# The app registration the pipeline signs in as. It has no client secret.
APP_ID=$(az ad app list --display-name "$APP_NAME" --query "[0].appId" -o tsv)
if [[ -z "$APP_ID" ]]; then
  APP_ID=$(az ad app create --display-name "$APP_NAME" --query appId -o tsv)
else
  echo "Reusing existing app registration $APP_NAME ($APP_ID)."
fi
SP_ID=$(az ad sp show --id "$APP_ID" --query id -o tsv 2>/dev/null || az ad sp create --id "$APP_ID" --query id -o tsv)
EXISTING_SUBJECTS=$(az ad app federated-credential list --id "$APP_ID" --query "[].subject" -o tsv)

# For each form: one credential for pull requests (plan) and one for main (apply).
i=0
for prefix in "${PREFIXES[@]}"; do
  for suffix in "pull_request" "ref:refs/heads/main"; do
    i=$((i + 1))
    case "$suffix" in pull_request) kind=pr ;; *) kind=main ;; esac
    if grep -qxF "${prefix}:${suffix}" <<<"$EXISTING_SUBJECTS"; then
      echo "Federated credential already there for ${prefix}:${suffix}"
      continue
    fi
    az ad app federated-credential create --id "$APP_ID" --parameters "{
      \"name\": \"github-${kind}-${i}-$(date +%s)\",
      \"issuer\": \"https://token.actions.githubusercontent.com\",
      \"subject\": \"${prefix}:${suffix}\",
      \"audiences\": [\"api://AzureADTokenExchange\"]
    }" -o none
    echo "Federated credential added for ${prefix}:${suffix}"
  done
done

az role assignment create --assignee-object-id "$SP_ID" --assignee-principal-type ServicePrincipal \
  --role Contributor --scope "/subscriptions/$SUB_ID/resourceGroups/$RG" -o none
az role assignment create --assignee-object-id "$SP_ID" --assignee-principal-type ServicePrincipal \
  --role "Storage Blob Data Contributor" \
  --scope "$STATE_SA_ID" -o none

# On destroy, Terraform purges the soft-deleted Azure OpenAI resource so the name
# can be reused straight away. Purging happens at subscription level, so the
# pipeline gets a custom role that allows only that.
PURGE_ROLE="${PURGE_ROLE:-Purge deleted Azure OpenAI (cosmos vector demo)}"
if [[ -z "$(az role definition list --custom-role-only true --name "$PURGE_ROLE" --query "[].name" -o tsv)" ]]; then
  az role definition create -o none --role-definition "{
    \"Name\": \"${PURGE_ROLE}\",
    \"Description\": \"Lets the demo pipeline purge soft-deleted Azure OpenAI resources.\",
    \"Actions\": [
      \"Microsoft.CognitiveServices/locations/resourceGroups/deletedAccounts/read\",
      \"Microsoft.CognitiveServices/locations/resourceGroups/deletedAccounts/delete\"
    ],
    \"AssignableScopes\": [\"/subscriptions/${SUB_ID}\"]
  }"
  echo "Waiting 30s for the new role to be available..."
  sleep 30
fi
az role assignment create --assignee-object-id "$SP_ID" --assignee-principal-type ServicePrincipal \
  --role "$PURGE_ROLE" --scope "/subscriptions/$SUB_ID" -o none

cat <<OUT

Add these as GitHub repository VARIABLES (Settings > Secrets and variables > Actions > Variables).
None of them is a secret, but keep them off camera.

AZURE_CLIENT_ID=$APP_ID
AZURE_TENANT_ID=$TENANT_ID
AZURE_SUBSCRIPTION_ID=$SUB_ID
RESOURCE_GROUP_NAME=$RG
LOCATION=$LOCATION
COSMOS_ACCOUNT_NAME=<pick a globally unique name>
MY_OBJECT_ID=$MY_OBJECT_ID
TFSTATE_RESOURCE_GROUP=$STATE_RG
TFSTATE_STORAGE_ACCOUNT=$STATE_SA
OUT
