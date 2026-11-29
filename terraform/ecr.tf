# Dockerイメージを保管する専用倉庫（ECRリポジトリ）の作成
resource "aws_ecr_repository" "threat_scanner" {
  name                 = "${local.name_prefix}-threat-scanner"
  # 同じバージョン名での上書きを禁止する（セキュリティ対策）
  image_tag_mutability = "IMMUTABLE"
  # dev環境のみ、イメージが残っていてもterraform destroyで一括削除できるようにする
  force_delete         = var.env == "dev" ? true : false

  # イメージのプッシュ時に脆弱性スキャンを自動実行
  image_scanning_configuration {
    scan_on_push = true
  }

  # イメージデータの暗号化設定
  encryption_configuration {
    encryption_type = "AES256"
  }
}

# 古いコンテナイメージを自動削除するライフサイクルポリシー（ストレージ課金防止）
resource "aws_ecr_lifecycle_policy" "threat_scanner" {
  repository = aws_ecr_repository.threat_scanner.name

  # 具体的なお掃除ルール（JSON形式で記述）
  policy = jsonencode({
    rules = [
      {
        # ルールの優先順位（1番目）
        rulePriority = 1
        description  = "最新5世代のイメージのみ保持"
        selection = {
          # タグの有無に関わらずすべてのイメージを対象にする
          tagStatus   = "any"
          countType   = "imageCountMoreThan"
          countNumber = 5
        }
        action = {
          # 条件を超えた古いイメージを削除
          type = "expire"
        }
      }
    ]
  })
}
