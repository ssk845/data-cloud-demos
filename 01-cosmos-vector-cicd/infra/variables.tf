variable "resource_group_name" {
  type        = string
  description = "Existing resource group the demo deploys into."
}

variable "location" {
  type        = string
  description = "Azure region for Cosmos DB, for example uksouth."
}

variable "account_name" {
  type        = string
  description = "Globally unique Cosmos DB account name (lowercase, 3 to 44 characters)."
}

variable "my_object_id" {
  type        = string
  description = "Entra ID object ID of the person running the load and compare scripts."
}

variable "openai_location" {
  type        = string
  default     = "eastus2"
  description = "Region for Azure OpenAI. Pick one where the embedding model and SKU are offered."
}

variable "embedding_model" {
  type        = string
  default     = "text-embedding-3-small"
  description = "Azure OpenAI embedding model. The deployment gets the same name."
}

variable "embedding_model_version" {
  type        = string
  default     = "1"
  description = "Model version. text-embedding-3-small version 1 retires on 2028-02-09."
}

variable "embedding_sku" {
  type        = string
  default     = "GlobalStandard"
  description = "GlobalStandard can process requests in any region. Use Standard or DataZoneStandard to keep processing in one region or geography."
}

variable "embedding_dimensions" {
  type        = number
  default     = 1536
  description = "Must match the embedding model. text-embedding-3-small returns 1536."
}

variable "vector_index_type" {
  type        = string
  default     = "diskANN"
  description = "Index type for the indexed container: flat, quantizedFlat or diskANN."

  validation {
    condition     = contains(["flat", "quantizedFlat", "diskANN"], var.vector_index_type)
    error_message = "vector_index_type must be flat, quantizedFlat or diskANN."
  }

  validation {
    condition     = var.vector_index_type != "flat" || var.embedding_dimensions <= 505
    error_message = "A flat vector index holds at most 505 dimensions."
  }
}
