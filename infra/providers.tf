# providers.tf — provider pins + features.
# Smoke rules honored here: purge Key Vaults on destroy and let resource groups
# delete even if something lingers, so `tofu test` teardown is actually clean.

terraform {
  required_version = ">= 1.6.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}

provider "azurerm" {
  features {
    key_vault {
      # Teardown enablers: without these an "ephemeral" Key Vault survives as a
      # soft-deleted (and possibly purge-protected) resource — a permanent bill.
      purge_soft_delete_on_destroy    = true
      recover_soft_deleted_key_vaults = true
    }
    resource_group {
      prevent_deletion_if_contains_resources = false
    }
  }
}
