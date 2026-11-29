## 初期構築手順（初回セットアップ）

初回デプロイ前に、Terraform のリモートステート用 S3 バケット作成と、GitHub Actions 用の認証・シークレット設定を行います。

### 1. Terraform ステート管理用 S3 バケットの作成

AWS CLI を使用して、tfstate 保存用バケット（`ap-northeast-1`）を作成します（Terraform 1.10+ の S3 ネイティブロック `use_lockfile = true` を使用するため、DynamoDB テーブルは不要です）。

```bash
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
```

### 2. GitHub OIDC プロバイダおよび IAM ロールの作成

GitHub Actions からキーレスで AWS リソースを操作できるよう、AWS 側に GitHub の OIDC ID プロバイダ（`https://token.actions.githubusercontent.com`）およびデプロイ用 IAM ロールを作成します（`terraform/iam.tf` で管理している場合は初回のみローカルから `terraform apply` を実行して作成します）。

### 3. GitHub Secrets の登録

GitHub リポジトリの **Settings > Secrets and variables > Actions > New repository secret** から、以下のシークレットを登録します。

| Name | Value（設定内容） |
| :--- | :--- |
| `ALERT_EMAIL` | SNS アラート通知を受信するメールアドレス |

※登録後、`main` ブランチへプッシュすると CI/CD パイプラインが自動実行されます。初回実行時は、SNS サブスクリプションの確認メール（**AWS Notification - Subscription Confirmation**）が届くため、メール内の **Confirm subscription** リンクをクリックして承認を完了してください。

## デプロイ・運用方法

### CI/CD による自動デプロイ
`main` ブランチへのプッシュをトリガーに、GitHub Actions（`.github/workflows/deploy.yml`）が以下の処理を自動実行します。
1. `tfsec` による Terraform コードの静的セキュリティスキャン
2. GitHub OIDC による AWS 認証および ECR ログイン
3. 2つの Lambda 用 Docker イメージのビルド＆プッシュ（`--platform linux/amd64 --provenance=false`）
4. Terraform Workspace（`dev`）の選択および `terraform apply` の実行

```mermaid
flowchart LR
    Dev["開発者<br/>(git push main)"] -->|トリガー| GHA["GitHub Actions<br/>(deploy.yml)"]
    GHA --> TFSec["1. tfsec 静的解析<br/>(--minimum-severity HIGH)"]
    TFSec --> OIDC["2. GitHub OIDC 認証<br/>(IAM Role 一時クレデンシャル取得)"]
    OIDC --> ECR["3. Docker Build & Push<br/>(ECR / linux/amd64)"]
    ECR --> TF["4. Terraform Apply<br/>(Workspace: dev / S3 Lock)"]

    classDef git fill:#24292F,stroke:#fff,stroke-width:2px,color:#fff
    classDef sec fill:#E7157B,stroke:#232F3E,stroke-width:2px,color:#fff
    classDef aws fill:#FF9900,stroke:#232F3E,stroke-width:2px,color:#fff

    class Dev,GHA git
    class TFSec,OIDC sec
    class ECR,TF aws
```

### 手動でのリソース削除（環境停止時）
検証終了後にすべての AWS リソースを削除する場合は、以下のコマンドを実行します（バケット内のオブジェクトも含めて削除されるよう `force_destroy = true` を設定済みです）。

```bash
cd terraform
terraform workspace select dev
terraform destroy -var-file="../envs/dev.tfvars"
```
