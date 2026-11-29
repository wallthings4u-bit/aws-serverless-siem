# aws-serverless-siem

AWS のマネージドサービスを活用した、イベント駆動型サーバーレス SIEM（Security Information and Event Management）基盤です。擬似セキュリティログの定期生成からリアルタイムの脅威判定・アラート通知、データレイクへの列指向フォーマット変換、Athena による SQL 分析までをフルサーバーレス＆低コストで自動化しています。

## アーキテクチャ概要

```mermaid
flowchart LR
    subgraph Ingestion ["1. ログ生成・収集"]
        direction TB
        EB["EventBridge Scheduler<br/>(1時間ごと定期実行)"] -->|起動| L1["Lambda: dummy_log_maker<br/>(コンテナ / 27件のJSONL)"]
        L1 -->|PUT| S3Raw[("S3: Raw Bucket<br/>(7日自動削除)")]
    end

    subgraph Detection ["2. 脅威検知・データ変換"]
        direction TB
        L2["Lambda: threat_scanner<br/>(コンテナ / 脅威判定・Parquet変換)"]
        S3DL[("S3: Data Lake Bucket<br/>(Snappy Parquet / 30-90日保持)")]
        L2 -->|変換出力| S3DL
    end

    subgraph Alerting ["3. アラート通知・監視"]
        direction TB
        SNS["Amazon SNS<br/>(メール即時通知)"]
        CW["CloudWatch Alarm<br/>(Lambdaエラー監視)"] -.->|異常時| SNS
    end

    subgraph Analytics ["4. サーバーレス分析"]
        direction TB
        Glue["AWS Glue Data Catalog<br/>(Partition Projection)"]
        Athena["Amazon Athena<br/>(SQL分析)"]
        Glue --> Athena
    end

    S3Raw -->|S3 Event<br/>ObjectCreated| L2
    L2 -->|脅威検知時| SNS
    S3DL --- Glue

    classDef compute fill:#FF9900,stroke:#232F3E,color:#fff,font-weight:bold
    classDef storage fill:#3F8624,stroke:#232F3E,color:#fff,font-weight:bold
    classDef messaging fill:#E7157B,stroke:#232F3E,color:#fff,font-weight:bold
    classDef analytics fill:#8C4FFF,stroke:#232F3E,color:#fff,font-weight:bold

    class EB,L1,L2 compute
    class S3Raw,S3DL storage
    class SNS,CW messaging
    class Glue,Athena analytics
```

## 主な特徴・設計ポイント

### 1. イベント駆動型サーバーレス・パイプライン
* **疎結合な処理フロー**: S3 へのログ格納（`ObjectCreated` イベント）をトリガーに分析用 Lambda を自動起動し、スケーラブルにログ処理を実行します。
* **コンテナ Lambda の採用**: Python の依存ライブラリ（Parquet 変換用ライブラリなど）を効率的にパッケージングするため、ECR を利用したコンテナイメージ形式で Lambda をデプロイしています。

### 2. DevSecOps（セキュリティ設計・自動検査）
* **キーレス CI/CD 認証**: GitHub Actions から AWS へのデプロイには **GitHub OIDC（OpenID Connect）** を採用し、長期的な IAM アクセスキーを排除しています。
* **最小権限の原則（Least Privilege）**: 各 Lambda 関数（ログ生成用・脅威検知用）および GitHub Actions ロールに対し、必要最小限の IAM ポリシーのみを付与しています。
* **静的セキュリティ解析ゲート**: CI/CD パイプラインに `tfsec`（`--minimum-severity HIGH`）を組み込み、マージ・デプロイ前にインフラコードの脆弱性を自動チェックしています。FinOps や AWS 仕様に基づく意図的な設計判断については、`#tfsec:ignore` とともに理由をコード内に明記しています。
* **コンテナイメージの改ざん防止**: ECR リポジトリに `IMMUTABLE` タグ設定を適用し、コミット SHA（`github.sha`）タグによる一意なイメージ管理を行っています。
* **データ保護**: すべての S3 バケットでパブリックアクセスを完全ブロックし、SSE-S3 による保存時暗号化を有効化しています。

### 3. FinOps（徹底したコスト最適化）
24時間365日稼働させても**月額数十円レベル**に収まるよう、以下のコスト最適化を施しています。
* **クエリコスト＆ストレージ削減**: ログを **Snappy 圧縮の Parquet 形式**に変換してデータレイクに保存することで、ストレージ容量と Athena のスキャンデータ量を大幅に削減しています。
* **Glue Crawler の排除**: Glue テーブルに **Partition Projection** を設定することで、定期的な Glue Crawler の実行コスト（DPU課金）をゼロに抑えつつ、最新パーティションへの即時クエリを可能にしています。
* **ライフサイクル管理による自動削除**: Raw バケットは 7日、Data Lake バケットは環境に応じて 30日（`dev`）/ 90日（`prod`）で自動削除されるライフサイクルルールを設定しています。
* **KMS 固定費の回避**: CMK（カスタマーマネージドキー）の月額固定費を避け、追加料金なしの SSE-S3（AWS マネージド暗号化）を採用しています。

## ディレクトリ構成

```text
.
├── .github/
│   └── workflows/
│       └── deploy.yml              # CI/CD パイプライン (tfsec / ECR Build / Terraform Apply)
├── envs/
│   ├── dev.tfvars                  # 開発環境用パラメータ
│   └── prod.tfvars                 # 本番環境用パラメータ
├── src/
│   ├── dummy_log_maker/
│   │   ├── Dockerfile
│   │   └── handler.py              # 擬似セキュリティログ生成 (JSON Lines)
│   └── threat_scanner/
│       ├── Dockerfile
│       └── handler.py              # 脅威検知・SNS通知・Parquet変換
└── terraform/
    ├── versions.tf                 # Terraform >= 1.10.0 / S3ネイティブロック / 共通タグ
    ├── variables.tf                # 変数定義
    ├── iam.tf                      # GitHub OIDC / Lambda 実行ロール
    ├── s3.tf                       # Raw / Data Lake バケット・ライフサイクル設定
    ├── ecr.tf                      # コンテナリポジトリ (IMMUTABLE設定)
    ├── lambda_dummy_log_maker.tf   # ログ生成 Lambda 定義
    ├── lambda_threat_scanner.tf    # 脅威検知 Lambda 定義・S3イベント通知
    ├── eventbridge.tf              # 定期実行スケジュール (rate(1 hour))
    ├── sns.tf                      # アラート通知トピック・CloudWatch Alarm
    ├── glue.tf                     # Glue Data Catalog・Partition Projection
    └── outputs.tf                  # 出力定義
```

## デプロイ・運用方法

### CI/CD による自動デプロイ
`main` ブランチへのプッシュをトリガーに、GitHub Actions（`.github/workflows/deploy.yml`）が以下の処理を自動実行します。
1. `tfsec` による Terraform コードの静的セキュリティスキャン
2. GitHub OIDC による AWS 認証および ECR ログイン
3. 2つの Lambda 用 Docker イメージのビルド＆プッシュ（`--platform linux/amd64 --provenance=false`）
4. Terraform Workspace（`dev`）の選択および `terraform apply` の実行

### 手動でのリソース削除（環境停止時）
検証終了後にすべての AWS リソースを削除する場合は、以下のコマンドを実行します（バケット内のオブジェクトも含めて削除されるよう `force_destroy = true` を設定済みです）。

```bash
cd terraform
terraform workspace select dev
terraform destroy -var-file="../envs/dev.tfvars"
```
