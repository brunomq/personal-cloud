terraform {
  required_version = "~> 1.9"

  required_providers {
    oci = {
      source  = "oracle/oci"
      version = "~> 6.0"
    }
  }

  # S3-compatible OCI Object Storage backend.
  # Auth via AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY = OCI Customer Secret Keys.
  # <namespace> = your tenancy object-storage namespace (see docs/secrets.md).
  backend "s3" {
    bucket                      = "personal-cloud-tfstate"
    key                         = "personal-cloud/terraform.tfstate"
    region                      = "sa-saopaulo-1" # home region (already set — do not change)
    endpoint                    = "https://gri2hvacbjwt.compat.objectstorage.sa-saopaulo-1.oraclecloud.com"
    skip_region_validation      = true
    skip_credentials_validation = true
    skip_requesting_account_id  = true
    skip_metadata_api_check     = true
    use_path_style              = true
  }
}

provider "oci" {
  region = var.region
}
