# AthenaでログをSQL検索するためのデータカタログ用データベース
resource "aws_glue_catalog_database" "siem" {
  name        = replace("${local.name_prefix}_db", "-", "_")
  description = "AWS Serverless SIEM 分析用データカタログデータベース"
}

# Data Lake内のParquetファイルをSQLのテーブルとして扱うためのテーブル定義
resource "aws_glue_catalog_table" "security_logs" {
  name          = "security_logs"
  database_name = aws_glue_catalog_database.siem.name
  table_type    = "EXTERNAL_TABLE"

  parameters = {
    "classification"            = "parquet"
    "parquet.compression"       = "SNAPPY"
    "projection.enabled"        = "true"
    "projection.year.type"      = "integer"
    "projection.year.range"     = "2024,2030"
    "projection.month.type"     = "integer"
    "projection.month.range"    = "1,12"
    "projection.month.digits"   = "2"
    "projection.day.type"       = "integer"
    "projection.day.range"      = "1,31"
    "projection.day.digits"     = "2"
    "storage.location.template" = "s3://${aws_s3_bucket.datalake.id}/logs/year=$${year}/month=$${month}/day=$${day}/"
  }

  # 日付パーティションのキー定義（Athenaでのスキャン量＝課金額を劇的に削減）
  partition_keys {
    name = "year"
    type = "string"
  }
  partition_keys {
    name = "month"
    type = "string"
  }
  partition_keys {
    name = "day"
    type = "string"
  }

  storage_descriptor {
    location      = "s3://${aws_s3_bucket.datalake.id}/logs/"
    input_format  = "org.apache.hadoop.hive.ql.io.parquet.MapredParquetInputFormat"
    output_format = "org.apache.hadoop.hive.ql.io.parquet.MapredParquetOutputFormat"

    ser_de_info {
      serialization_library = "org.apache.hadoop.hive.ql.io.parquet.serde.ParquetHiveSerDe"
      parameters = {
        "serialization.format" = 1
      }
    }

   # Parquetファイル内のカラム定義（dummy_log_maker の出力項目 + 分析列）
    columns {
      name = "event_time"
      type = "string"
    }
    columns {
      name = "source_ip"
      type = "string"
    }
    columns {
      name = "country"
      type = "string"
    }
    columns {
      name = "user_name"
      type = "string"
    }
    columns {
      name = "event_name"
      type = "string"
    }
    columns {
      name = "status_code"
      type = "bigint"
    }
    columns {
      name = "user_agent"
      type = "string"
    }
    columns {
      name = "analyzed_at"
      type = "string"
    }
    columns {
      name = "threat_detected"
      type = "boolean"
    }
  }
}
