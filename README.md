# aws-serverless-siem

AWS のマネージドサービスを活用した、イベント駆動型サーバーレス SIEM（Security Information and Event Management）基盤です。擬似セキュリティログの定期生成からリアルタイムの脅威判定・アラート通知、データレイクへの列指向フォーマット変換、Athena による SQL 分析までをフルサーバーレス＆低コストで自動化しています。

## アーキテクチャ概要

~~~mermaid
flowchart LR
    EB["EventBridge<br/>(1時間ごと定期実行)"] --> L1["Lambda: dummy_log_maker<br/>(ログ生成)"]
    L1 --> S3Raw[("S3: Raw Bucket<br/>(生ログ保存)")]
    S3Raw -->|イベント通知| L2["Lambda: threat_scanner<br/>(脅威検知・Parquet変換)"]
    L2 -->|脅威検知時| SNS["Amazon SNS<br/>(メール即時通知)"]
    L2 -->|全ログ保存| S3DL[("S3: Data Lake<br/>(Parquet形式)")]
    S3DL --- Glue["Glue / Athena<br/>(SQL分析)"]

    classDef compute fill:#FF9900,stroke:#232F3E,stroke-width:2px,color:#fff
    classDef storage fill:#3F8624,stroke:#232F3E,stroke-width:2px,color:#fff
    classDef messaging fill:#E7157B,stroke:#232F3E,stroke-width:2px,color:#fff
    classDef analytics fill:#8C4FFF,stroke:#232F3E,stroke-width:2px,color:#fff

    class EB,L1,L2 compute
    class S3Raw,S3DL storage
    class SNS messaging
    class Glue analytics
~~~

### 処理の流れ（動作順）

1. **定期ログ生成**: EventBridge が `dummy_log_maker` を起動し、擬似ログを生成（27件 / JSON Lines）
2. **生ログ保管**: 生成ログを S3 Raw バケットへ一時保存（ライフサイクルにより 7日後に自動削除）
3. **脅威判定・変換**: S3 への格納（`ObjectCreated` イベント）をトリガーに `threat_scanner` が起動し、脅威をスキャン
4. **アラート通知**: 脅威検知時に Amazon SNS でメール即時通知（Lambda エラー時は CloudWatch Alarm から通知）
5. **レイク保存・分析**: Snappy 圧縮の Parquet 形式に変換して Data Lake に保存し、Glue（Partition Projection）と Athena で SQL 分析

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

### 4. ステート管理・環境分離（IaC 運用設計）
* **S3 リモートステート管理**: 使い捨て環境である GitHub Actions から継続的にインフラ状態を管理するため、`tfstate` を S3 バケットに集約しています。また、インフラ情報を含むステートファイルの Git コミットを防ぎ、バージョニング有効化とパブリックアクセス全ブロックで安全に保護しています。
* **S3 ネイティブロックによるコスト削減**: Terraform 1.10+ の `use_lockfile = true` を採用し、排他ロック用の DynamoDB テーブルを不要にすることで運用コストと管理対象を削減しています。
* **DRY なマルチ環境分離（`dev` / `prod`）**: インフラコードの重複（コピペ管理）を防ぐため、Terraform Workspace と環境別変数ファイル（`envs/dev.tfvars`, `envs/prod.tfvars`）を組み合わせて DRY に環境分離しています。ステートファイル（`tfstate`）も S3 上で環境ごとに自動分離されるため、検証環境（`dev`）を `terraform destroy` で削除しても本番環境（`prod`）へ一切影響を与えない安全な構成にしています。

## ディレクトリ構成

~~~text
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
~~~

## 初期構築手順（初回セットアップ）

初回デプロイ前に、Terraform のリモートステート用 S3 バケット作成と、GitHub Actions 用の認証・シークレット設定を行います。

### 1. Terraform ステート管理用 S3 バケットの作成

AWS CLI を使用して、tfstate 保存用バケット（`ap-northeast-1`）を作成します（Terraform 1.10+ の S3 ネイティブロック `use_lockfile = true` を使用するため、DynamoDB テーブルは不要です）。

~~~bash
AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
BUCKET_NAME="tfstate-aws-serverless-siem-${AWS_ACCOUNT_ID}"

# バケット作成
aws s3api create-bucket \
  --bucket "${BUCKET_NAME}" \
  --region ap-northeast-1 \
  --create-bucket-configuration LocationConstraint=ap-northeast-1

# バージョニング有効化（ステート履歴保護）
aws s3api put-bucket-versioning \
  --bucket "${BUCKET_NAME}" \
  --versioning-configuration Status=Enabled

# パブリックアクセス完全ブロック
aws s3api put-public-access-block \
  --bucket "${BUCKET_NAME}" \
  --public-access-block-configuration \
  "BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true"
~~~

### 2. GitHub OIDC プロバイダ登録と IAM ロールの作成（初回のみローカル実行）

本プロジェクトの `terraform/iam.tf` は、AWS アカウントに登録済みの GitHub OIDC プロバイダを `data` ソースで参照し、デプロイ用 IAM ロール（`aws_iam_role.github_actions`）を作成する設計になっています。

#### ① GitHub OIDC ID プロバイダの登録（アカウント未登録の場合のみ）
AWS アカウント（IAM > ID プロバイダ）に `token.actions.githubusercontent.com` が未登録の場合は、AWS CLI で一度だけ登録します。

~~~bash
aws iam create-open-id-connect-provider \
  --url "https://token.actions.githubusercontent.com" \
  --client-id-list "sts.amazonaws.com"
~~~

#### ② GitHub Actions 用 IAM ロールの先行作成
初回は GitHub Actions からの自動デプロイがまだ実行できないため、ローカル環境（AWS CLI 認証済みの状態）から `terraform apply` でデプロイ用ロールのみ先に作成します。

~~~bash
cd terraform
terraform init
terraform workspace select -or-create dev

# GitHub Actions 用の IAM ロールとポリシーのみ先行作成
terraform apply \
  -target=aws_iam_role.github_actions \
  -target=aws_iam_role_policy_attachment.github_actions_admin \
  -var-file="../envs/dev.tfvars"
~~~

#### ③ ワークフローのロール ARN 確認
`.github/workflows/deploy.yml` の `role-to-assume` に、作成した IAM ロールの ARN（`arn:aws:iam::<AWS_ACCOUNT_ID>:role/aws-serverless-siem-dev-github-actions-role`）が設定されていることを確認してください。

### 3. GitHub Secrets の登録

GitHub リポジトリの **Settings > Secrets and variables > Actions > New repository secret** から、以下のシークレットを登録します。

| Name | Value（設定内容） |
| :--- | :--- |
| `ALERT_EMAIL` | SNS アラート通知を受信するメールアドレス |

※登録後、`main` ブランチへプッシュすると CI/CD パイプラインが自動実行されます。初回実行時は、SNS サブスクリプションの確認メール（**AWS Notification - Subscription Confirmation**）が届くため、メール内の **Confirm subscription** リンクをクリックして承認を完了してください。

## デプロイ・運用方法

### CI/CD による自動デプロイ
`main` ブランチへのプッシュをトリガーに、GitHub Actions（`.github/workflows/deploy.yml`）が以下の処理を自動実行します。
1. `tfsec` による Terraform コードの静的セキュリティスキャン（`--minimum-severity HIGH`）
2. GitHub OIDC による AWS 一時認証情報の取得および Amazon ECR ログイン
3. 脅威検知 Lambda（`threat_scanner`）用 Docker イメージのビルド＆プッシュ（`--platform linux/amd64 --provenance=false` / `github.sha` タグ）
4. Terraform（`1.10.5`）による `init`・Workspace（`dev`）選択・`validate`・`apply` の自動実行

~~~mermaid
flowchart LR
    Dev["開発者<br/>(git push main)"] -->|トリガー| GHA["GitHub Actions<br/>(deploy.yml)"]
    GHA --> TFSec["1. tfsec 静的解析<br/>(--minimum-severity HIGH)"]
    TFSec --> OIDC["2. GitHub OIDC 認証<br/>(IAM Role 一時クレデンシャル取得)"]
    OIDC --> ECR["3. Docker Build & Push<br/>(threat_scanner / linux/amd64)"]
    ECR --> TF["4. Terraform Apply<br/>(v1.10.5 / Workspace: dev)"]

    classDef git fill:#24292F,stroke:#fff,stroke-width:2px,color:#fff
    classDef sec fill:#E7157B,stroke:#232F3E,stroke-width:2px,color:#fff
    classDef aws fill:#FF9900,stroke:#232F3E,stroke-width:2px,color:#fff

    class Dev,GHA git
    class TFSec,OIDC sec
    class ECR,TF aws
~~~

### ローカル環境からの直接デプロイ（CI/CDを使わない場合）

GitHub Actions を経由せずローカルから直接デプロイする場合、コンテナ Lambda（`threat_scanner`）用の ECR リポジトリ先行作成と Docker イメージのプッシュが必要です。

1. **環境変数の設定とワークスペース選択**
   `envs/dev.tfvars`（または `envs/prod.tfvars`）の `alert_email` を設定し、Terraform を初期化します。
   ```bash
   cd terraform && terraform init
   terraform workspace select -or-create dev
   ```

2. **ECR リポジトリの作成とイメージプッシュ**
   Docker を起動した状態で以下を実行します。
   ```bash
   terraform apply -target=aws_ecr_repository.threat_scanner -var-file="../envs/dev.tfvars"
   ECR_REPO=\$(terraform output -raw ecr_repository_url)
   aws ecr get-login-password --region ap-northeast-1 | docker login --username AWS --password-stdin "\${ECR_REPO}"
   docker build --platform linux/amd64 --provenance=false -t "\${ECR_REPO}:latest" ../src/threat_scanner
   docker push "\${ECR_REPO}:latest"
   ```

3. **全リソースの作成**
   ```bash
   terraform apply -var-file="../envs/dev.tfvars"
   ```
   ※初回は SNS 承認メールの確認が必要です。また `prod` 環境の削除時は、事前に ECR イメージを削除してから `terraform destroy` を実行してください。

### 手動でのリソース削除（環境停止時）
検証終了後にすべての AWS リソースを削除する場合は、以下のコマンドを実行します（バケット内のオブジェクトも含めて削除されるよう `force_destroy = true` を設定済みです）。

~~~bash
cd terraform
terraform workspace select dev
terraform destroy -var-file="../envs/dev.tfvars"
~~~
