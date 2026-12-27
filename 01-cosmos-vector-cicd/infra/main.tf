resource "azurerm_cosmosdb_account" "demo" {
  name                = var.account_name
  location            = var.location
  resource_group_name = var.resource_group_name
  offer_type          = "Standard"
  kind                = "GlobalDocumentDB"

  # No account keys. Data access goes through Entra ID only.
  local_authentication_enabled = false

  consistency_policy {
    consistency_level = "Session"
  }

  geo_location {
    location          = var.location
    failover_priority = 0
  }
}

# No throughput at database level. Vector search doesn't support shared throughput.
resource "azurerm_cosmosdb_sql_database" "demo" {
  name                = "vectordemo"
  resource_group_name = var.resource_group_name
  account_name        = azurerm_cosmosdb_account.demo.name
}

locals {
  # Both containers get the same vector policy. Only products_indexed gets a vector index.
  containers = {
    products_indexed = [{ path = "/embedding", type = var.vector_index_type }]
    products_noindex = []
  }
}

# azurerm_cosmosdb_sql_container can't set vector policies or vector indexes yet,
# so the containers use AzAPI against the ARM API. 2026-07-15 is the first
# stable API version with vectorEmbeddingPolicy and vectorIndexes.
resource "azapi_resource" "products" {
  for_each  = local.containers
  type      = "Microsoft.DocumentDB/databaseAccounts/sqlDatabases/containers@2026-07-15"
  name      = each.key
  parent_id = azurerm_cosmosdb_sql_database.demo.id

  body = {
    properties = {
      resource = {
        id = each.key
        partitionKey = {
          paths   = ["/category"]
          kind    = "Hash"
          version = 2
        }
        vectorEmbeddingPolicy = {
          vectorEmbeddings = [{
            path             = "/embedding"
            dataType         = "float32"
            dimensions       = var.embedding_dimensions
            distanceFunction = "cosine"
          }]
        }
        indexingPolicy = {
          indexingMode  = "consistent"
          automatic     = true
          includedPaths = [{ path = "/*" }]
          # The vector isn't added to the regular index, which keeps writes cheaper.
          excludedPaths = [{ path = "/\"_etag\"/?" }, { path = "/embedding/*" }]
          vectorIndexes = each.value
        }
      }
      options = {
        autoscaleSettings = { maxThroughput = 1000 }
      }
    }
  }

  # Vector settings can't be changed on an existing container. Without this,
  # a change plans as an in-place update, the apply succeeds, and Azure keeps
  # the old settings. With it, the plan shows the container being replaced
  # (and its data deleted), so the reviewer can see what will really happen.
  replace_triggers_external_values = {
    vector_indexes    = each.value
    dimensions        = var.embedding_dimensions
    distance_function = "cosine"
  }
}

# Lets your own user read and write data, so the scripts can sign in with Entra ID.
# ...0002 is the built-in Cosmos DB Data Contributor role.
resource "azurerm_cosmosdb_sql_role_assignment" "me" {
  resource_group_name = var.resource_group_name
  account_name        = azurerm_cosmosdb_account.demo.name
  role_definition_id  = "${azurerm_cosmosdb_account.demo.id}/sqlRoleDefinitions/00000000-0000-0000-0000-000000000002"
  principal_id        = var.my_object_id
  scope               = azurerm_cosmosdb_account.demo.id
}

# Azure OpenAI, for the embedding model the scripts call.
# Keys are off here too. Entra ID sign-in needs a custom subdomain, which also
# gives the endpoint https://<name>.openai.azure.com/.
resource "azurerm_cognitive_account" "openai" {
  name                  = "${var.account_name}-aoai"
  location              = var.openai_location
  resource_group_name   = var.resource_group_name
  kind                  = "OpenAI"
  sku_name              = "S0"
  custom_subdomain_name = "${var.account_name}-aoai"
  local_auth_enabled    = false
}

resource "azurerm_cognitive_deployment" "embedding" {
  name                   = var.embedding_model
  cognitive_account_id   = azurerm_cognitive_account.openai.id
  version_upgrade_option = "NoAutoUpgrade"

  model {
    format  = "OpenAI"
    name    = var.embedding_model
    version = var.embedding_model_version
  }

  sku {
    name     = var.embedding_sku
    capacity = 50 # thousand tokens per minute. Loading 2,000 products uses about 20k.
  }
}

# Your user's "Cognitive Services OpenAI User" role comes from bootstrap.sh, not
# from here. The pipeline only has Contributor, which can't assign roles, so it
# can't give itself or anyone else more access.
# cosmos containers for the demo
# cosmos containers for the demo
# cosmos containers for the demo
