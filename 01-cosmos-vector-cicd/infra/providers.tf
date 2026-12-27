terraform {
  required_version = ">= 1.9"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.16"
    }
    azapi = {
      source  = "Azure/azapi"
      version = "~> 2.14"
    }
  }

  # Values come from backend.hcl (see backend.hcl.example).
  backend "azurerm" {}
}

# With ARM_USE_OIDC=true, both providers sign in with OpenID Connect,
# so the pipeline never needs a client secret.
provider "azurerm" {
  features {}
}

provider "azapi" {}
