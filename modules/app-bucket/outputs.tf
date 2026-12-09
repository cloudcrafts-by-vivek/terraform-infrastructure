output "bucket_name" {
  description = "Provisioned GCS bucket name"
  value       = google_storage_bucket.this.name
}

output "bucket_url" {
  description = "Provisioned GCS bucket gs:// URI"
  value       = google_storage_bucket.this.url
}
