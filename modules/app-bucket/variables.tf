variable "project_id" {
  description = "GCP project ID where the bucket will be created"
  type        = string
}

variable "bucket_name" {
  description = "Globally unique GCS bucket name"
  type        = string
}

variable "location" {
  description = "GCS bucket location (region or multi-region)"
  type        = string
  default     = "US"
}

variable "storage_class" {
  description = "Default GCS storage class"
  type        = string
  default     = "STANDARD"
}

variable "force_destroy" {
  description = "Allow Terraform to delete objects when destroying the bucket"
  type        = bool
  default     = false
}

variable "retained_versions" {
  description = "Number of noncurrent object versions retained by lifecycle policy"
  type        = number
  default     = 3
}

variable "labels" {
  description = "Labels attached to the GCS bucket"
  type        = map(string)
  default     = {}
}
