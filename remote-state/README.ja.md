# 実験六：Terraform Backend と Remote State
## チーム協働の基礎

---

## 🎯 実験目標

本実験を完了すると、以下が可能になります：

1. **Backend の本質を理解する** — State ファイルはどこに、誰が管理するか
2. **`local` Backend を設定する** — State を指定パスに出力（ローカルでリモートストレージをシミュレート）
3. **`terraform_remote_state` を習得する** — 独立した設定間で出力値を安全に共有
4. **階層化インフラアーキテクチャを理解する** — ネットワーク層 → アプリ層の依存パターン
5. **実際のチーム協働における Backend の選択を理解する** — S3・Azure Blob・GCS の設定リファレンス

---

## 🏗️ 実験アーキテクチャ

本実験では実際のチームシナリオをシミュレートします：**インフラチーム**がネットワーク層を管理し、**アプリチーム**がネットワーク層の出力を使用してアプリをデプロイします。両チームはそれぞれ独立した State ファイルを持ち、独立して操作でき、互いをブロックしません。

```
lab06-remote-state/
│
├── network/                     ← インフラチームが担当
│   ├── providers.tf             #   backend "local" → shared-state/network.tfstate
│   ├── variables.tf
│   ├── main.tf                  #   VPC・サブネット設定を作成（random_id + random_integer）
│   ├── outputs.tf               #   vpc_id, subnet_ids, environment などをエクスポート
│   └── terraform.tfvars
│
├── app/                         ← アプリチームが担当
│   ├── providers.tf             #   backend "local" → shared-state/app.tfstate
│   ├── variables.tf
│   ├── main.tf                  #   🔑 data "terraform_remote_state" "network" { ... }
│   ├── outputs.tf
│   └── terraform.tfvars
│
└── shared-state/                ← 「リモートストレージバケット」をシミュレート（S3 / Azure Blob / GCS）
    ├── network.tfstate          #   ネットワーク層 State（apply 後に生成）
    ├── app.tfstate              #   アプリ層 State（apply 後に生成）
    ├── network-manifest.txt     #   人間が読めるネットワーク一覧
    └── app-manifest.txt         #   人間が読めるデプロイ一覧
```

### 情報フロー

```
network/main.tf
  └── random_id / random_integer
        └── locals (vpc_id, subnet_configs)
              └── outputs.tf  ──書き込み──▶  shared-state/network.tfstate
                                                    │
                                                    ▼
                              data "terraform_remote_state" "network"
                                                    │
                                                    ▼
                                        app/main.tf
                                          └── locals (vpc_id, subnet_ids ...)
                                                └── outputs.tf  ──書き込み──▶  shared-state/app.tfstate
```

---

## 📚 コア概念

### 1. Backend とは何か？

Backend は 2 つのことを決定します：**State ファイルをどこに保存するか**、および**読み書きとロック操作をどのように実行するか**。

| Backend タイプ | 適用シナリオ | State の場所 | 組み込みロック |
|---|---|---|---|
| `local`（デフォルト）| 個人学習、単一マシン CI | ローカルディスク | ファイルロック |
| `s3`（AWS）| AWS チーム | S3 バケット + DynamoDB | DynamoDB 条件付き書き込み |
| `azurerm` | Azure チーム | Azure Blob Storage | Blob リース |
| `gcs`（GCP）| GCP チーム | GCS バケット | GCS オブジェクトロック |
| `http` | セルフホスティングプラットフォーム | カスタム REST API | オプション |

> ⚠️ **重要な原則**：本番環境ではデフォルトの `local` backend を絶対に使用しないでください。State ファイルには平文の機密情報（パスワード、証明書、アクセスキー）が含まれており、集中管理・暗号化・アクセス監査が必須です。

### 2. State ファイルの本質

State ファイルは Terraform の「記憶」であり、JSON 形式で以下を記録します：

- どのリソースが作成されたか（クラウドプラットフォーム上の実際の ID を含む）
- リソースの現在の属性スナップショット（`plan` 時に diff の基準となる）
- リソース間の依存グラフ
- Provider のメタデータとバージョンロック

State がなければ、Terraform はどのクラウドリソースが「自分が管理している」ものかを知らず、毎回の `plan` ですべてのリソースを再作成しようとします。

### 3. terraform_remote_state：クロス設定での State の読み取り

```hcl
# app/main.tf
data "terraform_remote_state" "network" {
  backend = "local"          # ネットワーク層の backend タイプと一致
  config = {
    path = "../shared-state/network.tfstate"   # ネットワーク層が書き込んだ State ファイルを指す
  }
}

# .outputs.<key> でネットワーク層がエクスポートした値にアクセス
locals {
  vpc_id     = data.terraform_remote_state.network.outputs.vpc_id
  subnet_ids = data.terraform_remote_state.network.outputs.subnet_ids
}
```

`terraform_remote_state` は**別の設定の outputs のみ**を読み取れます。resource の属性を直接読み取ることはできません。これは**意図的なカプセル化**です。消費側はインターフェース（outputs）を知るだけでよく、実装の詳細（VPC の作成方法）を気にする必要がありません。

### 4. State ロック（State Locking）

`terraform apply` の実行時、Terraform は State にロックをかけ、並行修正によるデータ破損を防ぎます：

- **local backend**：同じディレクトリに `.terraform.tfstate.lock.info` ファイルを作成
- **s3 backend**：指定した DynamoDB テーブルにロックレコードを書き込む
- **azurerm backend**：Blob オブジェクトに「リース（Lease）」を申請

apply が予期せず中断してロックが解除されない場合は、`terraform force-unlock <LOCK_ID>` で手動解除できます。

---

## 🚀 操作手順

### 第一ステップ：2 つのワーキングディレクトリを初期化

```bash
# 2 つの設定ディレクトリそれぞれで init を実行
cd lab06-remote-state/network
terraform init

cd ../app
terraform init
```

`terraform init` は以下を行います：
1. `providers.tf` 内の `backend` ブロックを読み取り、State バックエンドを初期化
2. `required_providers` で宣言された Provider プラグインをダウンロード
3. `.terraform/` ディレクトリと `.terraform.lock.hcl` バージョンロックファイルを作成

---

### 第二ステップ：ネットワーク層をデプロイ

```bash
cd lab06-remote-state/network

terraform plan    # 実行プランを確認し、作成予定のリソースを確認
terraform apply   # 実行し、yes を入力して確認
```

**期待される出力（値はランダム生成で毎回異なります）：**

```
Outputs:

  availability_zones  = ["az-1", "az-2", "az-3"]
  environment         = "dev"
  project_name        = "acme-platform"
  subnet_cidrs        = ["10.142.0.0/24", "10.87.0.0/24", "10.203.0.0/24"]
  subnet_ids          = ["subnet-az-1-142", "subnet-az-2-87", "subnet-az-3-203"]
  vpc_id              = "vpc-a3f1b2c0"
```

**State ファイルが生成されたことを検証：**

```bash
# State ファイルを確認（outputs フィールドに注目）
cat ../shared-state/network.tfstate

# 人間が読める一覧を確認
cat ../shared-state/network-manifest.txt
```

`network.tfstate` の JSON 内に `"outputs"` フィールドが確認できます。これがまさに `terraform_remote_state` が読み取るデータソースです。

---

### 第三ステップ：アプリ層をデプロイ

```bash
cd lab06-remote-state/app

terraform plan    # 注意：plan 時にリアルタイムで network.tfstate を読み取る
terraform apply
```

Terraform はデータソースの初期化フェーズで `../shared-state/network.tfstate` からネットワーク層の outputs を読み取り、アプリ層リソースの計算に注入します。

**期待される出力：**

```
Outputs:

  app_name                = "payment-service"
  app_version             = "1.0.0"
  deployed_instances      = ["inst-a1b2c3", "inst-d4e5f6"]
  environment_from_network = "dev"
  instance_placements     = [
    { instance = "inst-a1b2c3", replica = 1, subnet = "subnet-az-1-142" },
    { instance = "inst-d4e5f6", replica = 2, subnet = "subnet-az-2-87" },
  ]
  subnet_ids_from_network = ["subnet-az-1-142", "subnet-az-2-87", "subnet-az-3-203"]
  vpc_id_from_network     = "vpc-a3f1b2c0"
```

**重要な検証：** `vpc_id_from_network` の値はネットワーク層が出力した `vpc_id` と**完全に一致**するはずです。

---

### 第四ステップ：双層 State の分離を観察

```bash
ls -la lab06-remote-state/shared-state/
```

2 つの独立した State ファイルが確認できます：

```
network.tfstate      ← インフラチームが管理（vpc_id、subnet などを含む）
app.tfstate          ← アプリチームが管理（インスタンス ID などを含む）
network-manifest.txt
app-manifest.txt
```

2 つの State は互いに干渉しません。インフラチームは独立して `terraform apply` でき、アプリチームの State には影響しません。

---

### 第五ステップ：思考実験——上流の変更はどのように伝播するか？

ネットワーク層の設定を修正し、変更がアプリ層にどのように影響するかを観察：

```bash
# 1. ネットワーク層の tfvars を修正し、アベイラビリティゾーンを追加
cd lab06-remote-state/network
# terraform.tfvars を編集し、availability_zones を 4 つに変更
# availability_zones = ["az-1", "az-2", "az-3", "az-4"]

terraform apply   # ネットワーク層に第 4 のサブネットが追加され、network.tfstate が再書き込みされる

# 2. アプリ層は何も修正不要——次回の apply で自動的に検知
cd ../app
terraform plan    # 注意：plan 出力の subnet_ids がすでに 4 つになっている
terraform apply   # アプリ層のレプリカが新しいサブネットに割り当て可能になる
```

> 💡 **重要な洞察**：`terraform_remote_state` は `plan/apply` のたびに最新の State ファイルを**リアルタイムで読み取り**、キャッシュしません。上流の変更は下流の次回 apply 時に自動的に反映され、手動での同期は不要です。

---

## 🔍 知識ポイントの解説

### Q1：アプリ層の変数に VPC ID をハードコードしないのはなぜか？

```hcl
# ❌ アンチパターン：インフラ ID のハードコード
locals {
  vpc_id = "vpc-abc12345"
}
```

ハードコードの問題点：
- 環境（dev / staging / prod）を再構築するたびに手動更新が必要で、漏れが発生しやすい
- 依存関係が追跡できず、ネットワーク層を削除しても警告が出ない
- 設定が複数ファイルに分散し、監査が困難

```hcl
# ✅ 正しい方法：Remote State 経由で動的に取得
data "terraform_remote_state" "network" { ... }
locals {
  vpc_id = data.terraform_remote_state.network.outputs.vpc_id
}
```

### Q2：Backend の設定で変数は使えるか？

**使えません**。Backend の設定は Terraform が設定ファイルを解析する際に最初に実行され、この時点では変数システムがまだ初期化されていません：

```hcl
# ❌ これはエラーになります：Variables not allowed
terraform {
  backend "s3" {
    bucket = var.state_bucket
  }
}
```

解決策は**部分初期化（Partial Configuration）**で、`init` 時にパラメータを渡します：

```bash
terraform init -backend-config="bucket=my-tfstate-prod" \
               -backend-config="key=prod/network/terraform.tfstate"
```

または backend パラメータを独立した `.hcl` ファイルに書き、環境ごとに別々に管理：

```bash
terraform init -backend-config=backends/prod.hcl
```

### Q3：State ファイルを Git にコミットすべきか？

**絶対にダメです**。理由：

- State ファイルはすべてのリソース属性（パスワード、秘密鍵、アクセストークンを含む）を**平文**で保存
- リソースが削除されても、過去のコミット内の State はまだ検索可能

`.gitignore` に必ず以下を追加：

```
# Terraform State
*.tfstate
*.tfstate.*
.terraform/
.terraform.lock.hcl   # チームの規約に従ってこのファイルをコミットするか決定
```

### Q4：`terraform_remote_state` と変数ファイルの直接共有の違いは？

| 方式 | メリット | デメリット |
|---|---|---|
| `terraform_remote_state` | 動的読み取り、変更追跡あり、強い型付け | State ファイルのパスに依存 |
| 共有 `.tfvars` ファイル | シンプルで直接的 | 静的、手動同期が必要、依存追跡なし |
| SSM Parameter Store / Consul | 完全な疎結合、動的、多言語対応 | 追加のインフラが必要 |

チームが大きくなるほど、クロス層の依存管理に `terraform_remote_state` や外部パラメータストアを使うべきです。

---

## ☁️ 実際の環境での Backend 設定リファレンス

本実験の `backend "local"` を以下の設定に置き換えることで、実際のクラウドストレージに接続できます：

### AWS S3 + DynamoDB（最も一般的）

```hcl
terraform {
  backend "s3" {
    bucket         = "my-company-tfstate"
    key            = "prod/network/terraform.tfstate"
    region         = "us-east-1"
    encrypt        = true                        # サーバーサイド暗号化
    dynamodb_table = "terraform-state-lock"      # 分散ロックテーブル
  }
}
```

### Azure Blob Storage

```hcl
terraform {
  backend "azurerm" {
    resource_group_name  = "rg-tfstate"
    storage_account_name = "acmecorpstate"
    container_name       = "tfstate"
    key                  = "prod/network/terraform.tfstate"
  }
}
```

### Google Cloud Storage

```hcl
terraform {
  backend "gcs" {
    bucket = "my-company-tfstate"
    prefix = "prod/network"
  }
}
```

### クロス設定参照（`terraform_remote_state` をリモート Backend に適応）

```hcl
data "terraform_remote_state" "network" {
  backend = "s3"
  config = {
    bucket = "my-company-tfstate"
    key    = "prod/network/terraform.tfstate"
    region = "us-east-1"
  }
}
```

---

## ✅ 実験チェックリスト

- [ ] `network/` の `terraform apply` が成功し、`shared-state/network.tfstate` が生成された
- [ ] `app/` の `terraform apply` が成功し、`shared-state/app.tfstate` が生成された
- [ ] `app-manifest.txt` 内の VPC ID がネットワーク層 outputs の `vpc_id` と完全に一致している
- [ ] なぜ `terraform_remote_state` は `outputs` にしかアクセスできず、任意の属性にはアクセスできないかを説明できる
- [ ] なぜ Backend 設定で変数を使えないかを説明できる
- [ ] State ファイルをバージョン管理にコミットすべきでない理由を述べられる
- [ ] S3 / Azure / GCS のいずれか 1 つのクラウド Backend の設定方法を把握している

---

## 🔧 エンタープライズレベルの State 管理：state mv と import

Backend と Remote State を学んだ後、次に習得すべき運用スキルは**State のリファクタリングと修復**です。本実験で実際に操作する必要はありませんが、面接と実際の移行プロジェクトでこの 2 つのコマンドは非常によく使われます。

### terraform state mv — リファクタリング時にリソースの継続性を保つ

**シナリオ：** `main.tf` 内の裸のリソースを Module に移動したか、リソースの名前を変更した。そのまま apply すると、Terraform は古いリソースが削除され、新しいリソースを作成する必要があると判断し、**実際のクラウドリソースが削除・再作成**されます。

`terraform state mv` は State のみを変更し、実際のリソースに触れません：

```bash
# シナリオ1：裸のリソースの名前変更（リファクタリング前 → リファクタリング後）
terraform state mv \
  'aws_instance.web' \
  'aws_instance.app_server'

# シナリオ2：裸のリソースを Module に移動
terraform state mv \
  'aws_instance.web' \
  'module.web_server.aws_instance.this'

# シナリオ3：クロス State ファイル移行（-state と -state-out で移動元/移動先を指定）
terraform state mv \
  -state=old-team.tfstate \
  -state-out=new-team.tfstate \
  'module.network.aws_vpc.main' \
  'module.network.aws_vpc.main'
```

操作前後の検証：
```bash
terraform state list          # リソースが名前変更されたことを確認
terraform plan                # "No changes" でなければ移行失敗
```

> ⚠️ `state mv` 実行前に State を手動バックアップ：`cp terraform.tfstate terraform.tfstate.bak`

---

### terraform import — 既存のクラウドリソースを Terraform 管理下に取り込む

**シナリオ：** チームが初期に Console で手動作成したリソース（VPC、RDS、セキュリティグループ等）を Terraform で管理したいが、削除・再作成はできない。

#### 方式一：コマンドライン import（Terraform < 1.5、クラシックな方式）

```bash
# フォーマット：terraform import <resource_address> <cloud_resource_id>
terraform import aws_s3_bucket.tfstate my-existing-bucket-name
terraform import aws_vpc.main vpc-0abc12345def67890
terraform import aws_instance.web i-0123456789abcdef0
```

Import 後に `terraform plan` を実行——plan が drift を表示する場合（設定と実際の状態に差異がある）、`.tf` ファイルの属性補完が必要です。

#### 方式二：import ブロック（Terraform >= 1.5、推奨）

```hcl
# main.tf に直接 import の意図を宣言。レビュー可能・PR 可能
import {
  to = aws_s3_bucket.tfstate
  id = "my-existing-bucket-name"
}

resource "aws_s3_bucket" "tfstate" {
  bucket = "my-existing-bucket-name"
}
```

```bash
terraform plan    # plan フェーズで import 操作が確認できる。事前にレビュー可能
terraform apply   # import 後に plan 結果が "No changes" なら設定が完全
```

import ブロックのメリット：import 操作がコードレビューに組み込まれ、PR でディスカッションできます。apply 後に import ブロックは安全に削除できます。

---

### 移行の全フロー概要

```
手動リソース ──import──▶ State に取り込む
                          │
                     terraform plan
                     （drift を修正）
                          │
                     裸のリソースを module にリファクタリング
                          │
                    state mv（リソースの継続性を保つ）
                          │
                     terraform plan
                     （必ず No changes であること）
```

---

## 🧹 リソースのクリーンアップ

クリーンアップ順序はデプロイ順序の逆——まず依存側（app）を削除し、次に依存される側（network）を削除：

```bash
# 第一ステップ：アプリ層を削除
cd lab06-remote-state/app
terraform destroy

# 第二ステップ：ネットワーク層を削除
cd ../network
terraform destroy
```

> network 層を先に削除すると、app 層の `terraform_remote_state` データソースが State を読み取れず、`destroy` 時にエラーが発生します。

---
