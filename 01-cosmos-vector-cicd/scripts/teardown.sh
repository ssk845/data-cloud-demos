#!/usr/bin/env bash
# Removes everything this demo created, including what bootstrap.sh set up:
#   - the demo resource group (and anything still in it)
#   - the Terraform state resource group and storage account (the state is lost)
#   - the GitHub Actions app registration, its federated credentials and role assignments
#
# Run the destroy workflow first. After this script, the pipeline can't sign in,
# for this demo or any other demo in the repo that uses the same app registration.
#
# Usage: ./01-cosmos-vector-cicd/scripts/teardown.sh            (asks before deleting)
#        RG=... STATE_RG=... APP_NAME=... ./01-cosmos-vector-cicd/scripts/teardown.sh   if you changed the names
set -euo pipefail
export MSYS_NO_PATHCONV=1   # stop Git Bash on Windows rewriting /subscriptions/... into a file path

RG="${RG:-rg-cosmos-vector-demo}"
STATE_RG="${STATE_RG:-rg-tfstate}"
APP_NAME="${APP_NAME:-gh-cosmos-vector-demo}"
PURGE_ROLE="${PURGE_ROLE:-Purge deleted Azure OpenAI (cosmos vector demo)}"
SUB_ID=$(az account show --query id -o tsv)

echo "Subscription: $(az account show --query name -o tsv)"
echo "This deletes resource groups '$RG' and '$STATE_RG' and app registration '$APP_NAME'."
read -r -p "Type DELETE to continue: " answer
[[ "$answer" == "DELETE" ]] || { echo "Cancelled."; exit 1; }

# Role assignments on a resource group go away with the group.
for g in "$RG" "$STATE_RG"; do
  if [[ "$(az group exists -n "$g")" == "true" ]]; then
    echo "Deleting resource group $g (this can take a few minutes)..."
    az group delete -n "$g" --yes
  else
    echo "Resource group $g not found, skipping."
  fi
done

# Deleting an app registration also removes its service principal and federated
# credentials. Every app with this name is deleted, in case a rerun left extras.
APP_IDS=$(az ad app list --display-name "$APP_NAME" --query "[].appId" -o tsv)
if [[ -n "$APP_IDS" ]]; then
  for id in $APP_IDS; do
    # The purge role is assigned at subscription level, so it doesn't go away with
    # the resource groups. Remove it before the app, or it's left orphaned.
    sp=$(az ad sp show --id "$id" --query id -o tsv 2>/dev/null || true)
    if [[ -n "$sp" ]]; then
      az role assignment delete --assignee "$sp" --role "$PURGE_ROLE" --scope "/subscriptions/$SUB_ID" 2>/dev/null || true
    fi
    echo "Deleting app registration $APP_NAME ($id)..."
    az ad app delete --id "$id"
  done
else
  echo "App registration $APP_NAME not found, skipping."
fi

# Azure keeps a deleted Azure OpenAI resource for 48 hours. Terraform purges it on
# destroy; this catches one that was deleted some other way.
for name in $(az cognitiveservices account list-deleted --query "[?contains(id, '/resourceGroups/$RG/')].name" -o tsv 2>/dev/null); do
  loc=$(az cognitiveservices account list-deleted --query "[?name=='$name'].location | [0]" -o tsv)
  echo "Purging soft-deleted Azure OpenAI resource $name..."
  az cognitiveservices account purge -n "$name" -g "$RG" -l "$loc"
done

if [[ -n "$(az role definition list --custom-role-only true --name "$PURGE_ROLE" --query "[].name" -o tsv)" ]]; then
  echo "Deleting custom role $PURGE_ROLE..."
  az role definition delete --name "$PURGE_ROLE" --scope "/subscriptions/$SUB_ID"
fi

echo
echo "Done. Left for you to do by hand, if you want:"
echo "  - Delete the GitHub repository variables (Settings > Secrets and variables > Actions)."
