output "cosmos_endpoint" {
  value = azurerm_cosmosdb_account.demo.endpoint
}

output "openai_endpoint" {
  value = "https://${azurerm_cognitive_account.openai.custom_subdomain_name}.openai.azure.com/"
}

output "embedding_deployment" {
  value = azurerm_cognitive_deployment.embedding.name
}
