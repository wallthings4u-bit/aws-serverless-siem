env                     = "dev"
# alert_email は GitHub Secrets (TF_VAR_alert_email) から注入するためここでは指定しない
#alert_email             = ""
log_generator_schedule  = "rate(1 hour)"
datalake_retention_days = 30
detector_image_tag      = "latest"
