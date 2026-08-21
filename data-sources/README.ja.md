# 実験五：Terraform Data Sources とリソース依存関係——自動検出とリソース連携

## 🎯 実験目標

本実験を完了すると、以下を深く理解・習得できます：

- **Data Source vs Resource の本質的な違い**：クエリ vs 作成、副作用ゼロ vs 実際の変更
- **よく使う AWS Data Sources**：`aws_ami`、`aws_vpc`、`aws_caller_identity`、`aws_availability_zones`
- **Data Source が State に入る特殊な動作**：State に入る ≠ Terraform が管理する（最も混同されやすいポイント）
- **暗黙的依存（Implicit Dependency）**：参照するだけで依存が確立され、Terraform が実行順序を自動認識
- **明示的依存（depends_on）**：参照関係がない場合の論理的依存の宣言方法
- **完全な連携フロー**：Data Source → Security Group → EC2、「自動検出」から「リソース作成」までの全フロー

---

## 🧠 コア知識ポイント

### 1. Data Source vs Resource の本質的な違い

| 次元 | Resource | Data Source |
|------|----------|-------------|
| 宣言方式 | `resource "aws_vpc" "x" {}` | `data "aws_vpc" "x" {}` |
| Terraform の動作 | 作成、更新、削除 | 読み取りのみ、干渉しない |
| AWS への影響 | 実際のインフラ変更が発生 | 副作用ゼロ、クエリのみ |
| State 内の識別子 | `aws_vpc.x` | `data.aws_vpc.x` |
| 例え | 車を購入する | バスの路線を調べる |

**Data Source が解決するコアな問題**：Terraform が作成すべきでないが、その属性を知る必要があるもの。例えば：

- AMI ID はリージョンによって異なり、ハードコードするとリージョン変更時に即エラーになる
- 既存の Default VPC を Terraform で再作成すべきではないが、新規作成する SG はその ID を知る必要がある
- AWS アカウント ID は動的に取得すべきで、コードにハードコードすべきでない

### 2. 2 種類のリソース依存方式

**暗黙的依存（Implicit Dependency）** — 参照するだけで依存が確立され、Terraform が自動認識：

```hcl
resource "aws_security_group" "demo" {
  vpc_id = data.aws_vpc.default.id  # data source を参照することで自動的に依存が確立
}
```

Terraform はこの参照を見て、`data.aws_vpc.default` を先にクエリしてから SG を作成することを自動保証します。実行順序を明示的に宣言する必要はありません。

**明示的依存（Explicit Dependency）** — 参照関係がないが、論理的に先後関係が必要な場合：

```hcl
resource "aws_instance" "demo" {
  depends_on = [aws_s3_bucket.config]  # EC2 は S3 の属性を参照しないが、S3 が作成されてから起動する必要がある
}
```

### 3. Data Source が State に入る特殊な動作（最も混同されやすいポイント）

Data Source はリソースを作成しませんが、クエリ結果は `terraform.tfstate` に記録されます。

`terraform state list` を実行すると、2 種類のエントリが同時に表示されます：

```
data.aws_ami.amazon_linux    ← data source。Terraform はこれを管理しない
data.aws_vpc.default         ← data source。Terraform はこれを管理しない
aws_security_group.demo      ← resource。Terraform が管理する
aws_instance.demo            ← resource。Terraform が管理する
```

**なぜ data source が State に入るのか？** Terraform が次回の plan 時に「前回クエリした AMI と今回クエリした AMI が同じかどうか」を判断するためです。AMI が更新された場合、EC2 を再作成する必要があります。State 内の data source エントリはクエリキャッシュであり、リソース一覧ではありません。

**重要な結論**：`terraform destroy` は data source に対応する AWS リソースを削除しません。Terraform がそれらを作成したことが一度もないからです。

---

## 🛠️ 実験演習

### 📂 実験ワーキングディレクトリ

本実験は EC2 インスタンス上の以下のパスで実行します：

```bash
mkdir -p /home/ec2-user/tf-pro/demo5
cd /home/ec2-user/tf-pro/demo5
```

以降のすべてのコマンドはデフォルトで `/home/ec2-user/tf-pro/demo5` ディレクトリ内で実行します。

### 📂 実験ディレクトリ構成

```
/home/ec2-user/tf-pro/demo5/
├── main.tf          # resource の定義（SG、EC2、S3）
├── data.tf          # すべての data source をここに集約
├── variables.tf     # 変数の定義
├── outputs.tf       # 出力
└── environments/
    └── dev.tfvars
```

> **なぜ data source を別の `data.tf` に分けるのか？**
> これはエンジニアリングの慣習であり、構文上の要件ではありません。「クエリ」と「作成」をファイルで分けることで、どのリソースが Terraform によって管理され、どれが外部の既存リソースかを一目で区別できます。実験四の「Root Module が編成を担当し、Child Module が実装を担当する」という階層化思想に対応しています。`data.tf` が「環境検出」を担当し、`main.tf` が「リソース作成」を担当することで、責任が明確になります。

> **📌 エンタープライズレベルのディレクトリ構成リファレンス（実験五からこの習慣を確立）：**
>
> プロジェクトが複雑になるにつれて、`main.tf` の provider とバージョン制約をさらに分割することを推奨します：
>
> ```
> terraform-project/
> ├── versions.tf      # terraform {} ブロック：required_version + required_providers
> ├── providers.tf     # provider "aws" {} の設定
> ├── variables.tf     # 変数の定義
> ├── locals.tf        # locals {} ブロック：派生値、文字列結合
> ├── data.tf          # すべての data source
> ├── main.tf          # 主要な resource
> ├── outputs.tf       # 出力
> └── environments/
>     ├── dev.tfvars
>     └── prod.tfvars
> ```
>
> この構成では各ファイルが単一の責任を持ち、チームメンバーがどのファイルを開いても中身が即座にわかります。本実験の demo5 では簡略版で問題ありませんが、実験九の hospital-management-platform ではこの完全な構成を採用します。

---

## フェーズ一：Data Source を理解する——作成せずにクエリする

### ① ディレクトリ構成を作成

```bash
cd /home/ec2-user/tf-pro/demo5
mkdir -p environments
```

### ② `data.tf` を記述

```hcl
# 現在のアカウント情報をクエリ（フィルターパラメータ不要）
data "aws_caller_identity" "current" {}

# 現在のリージョンの Default VPC をクエリ
data "aws_vpc" "default" {
  default = true
}

# 最新の Amazon Linux 2023 AMI をクエリ
# 本番推奨：name フィルターに x86_64 を含めない（AWS が将来 ARM AMI の命名規則を変更する可能性があるため）
# 独立した architecture フィルターでアーキテクチャを明示的に指定する方がより堅牢
data "aws_ami" "amazon_linux" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-*"]
  }

  filter {
    name   = "architecture"
    values = ["x86_64"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# 現在のリージョンで利用可能な AZ リストをクエリ
data "aws_availability_zones" "available" {
  state = "available"
}
```

### ③ `variables.tf` を記述

```hcl
variable "aws_region" {
  type        = string
  description = "AWS デプロイリージョン"
  default     = "us-east-1"
}

variable "environment" {
  type        = string
  description = "環境名"
  default     = "dev"
}

variable "instance_type" {
  type        = string
  description = "EC2 インスタンスタイプ"
  default     = "t2.micro"
}

# 実験三 Variables の復習：SSH 許可元 IP をパラメータ化し、ハードコードしない
# 本番環境：自分の出口 IP を x.x.x.x/32 形式で記入
# 教育環境：一時的に 0.0.0.0/0 のままでも問題ないが、リスクを認識すること
variable "allowed_ssh_cidr" {
  type        = string
  description = "SSH を許可する CIDR。本番環境では自分の出口 IP（例：1.2.3.4/32）を指定"
  default     = "0.0.0.0/0"  # 教育目的のみ。本番環境では制限すること
}
```

### ④ 最もシンプルな `main.tf` を記述（provider のみ、resource はまだなし）

```hcl
terraform {
  required_version = ">= 1.5"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}
```

### ⑤ 初期化して Apply

```bash
terraform init
terraform validate
terraform apply
```

この時点での apply 出力には **0 to add, 0 to change, 0 to destroy** と表示されます。まだ resource を書いていないためです。しかし Terraform はすでに data source のクエリを実行しています。

### ⑥ console で Data Source のクエリ結果を確認

```bash
terraform console
```

console 内で一行ずつ入力：

```hcl
> data.aws_caller_identity.current.account_id
"123456789012"

> data.aws_vpc.default.id
"vpc-0a1b2c3d..."

> data.aws_ami.amazon_linux.id
"ami-0abcdef1234567890"

> data.aws_ami.amazon_linux.name
"al2023-ami-2023.x.x.x-kernel-x.x-x86_64"

> data.aws_availability_zones.available.names
tolist(["us-east-1a", "us-east-1b", "us-east-1c"])

> exit
```

> 💡 **観察と考察：** ここでクエリされた AMI ID は AWS コンソールで手動確認した ID と同じです。つまり、Amazon が来月新しい Amazon Linux 2023 をリリースすると、`most_recent = true` により次回の plan で新しい AMI がクエリされ、Terraform は EC2 の再作成が必要であることを通知します。これが「動的検出」の意義です。AMI が更新されてもコードが無効になることはなく、誰かがハードコードされた AMI ID を手動で変更する必要もありません。

---

## フェーズ二：Data Source の State 内での実際の形態

### ① State リストを確認

```bash
terraform state list
```

以下が表示されます：

```
data.aws_ami.amazon_linux
data.aws_availability_zones.available
data.aws_caller_identity.current
data.aws_vpc.default
```

注意：**すべてが `data.` で始まり、通常の resource は一つもありません**。

### ② 単一 Data Source の完全な State 内容を確認

```bash
terraform state show data.aws_ami.amazon_linux
```

AMI の完全な属性（アーキテクチャ、説明、作成時刻など）が表示されます。これらの属性はすべて AWS API のクエリ結果であり、Terraform によって State にキャッシュされたものです。

### ③ State ファイルを開き、"mode" フィールドを確認

```bash
cat terraform.tfstate | python3 -m json.tool | grep -A2 '"mode"'
```

JSON 内に `"mode": "data"` というフィールドが確認できます。これが Terraform が data source と resource を区別するフラグです。通常の resource に対応するのは `"mode": "managed"` です。

> 💡 **観察と考察（本実験で最も重要な考察ポイント）：**
>
> `terraform destroy` を実行し、その後 `terraform state list` を実行すると、State は空になり、すべての `data.` エントリが消えます。
>
> しかし、Default VPC はまだありますか？**あります。** AMI はまだありますか？**あります。**
>
> `terraform destroy` が削除するのは Terraform が作成した resource です。data source はクエリ記録に過ぎず、削除時は State 内のキャッシュが消去されるだけで、AWS 内の対応するものはまったく影響を受けません。これが data source の「読み取り専用」の真の意味です。本番環境では、この理解が誤判断によるパニックを防ぎます。

🚀 **フェーズ二の学習サイクル完了：** `terraform state list` で data source が State 内でどのような形態であるかを実際に確認し、`mode: "data"` と `mode: "managed"` の違いを理解しました。State に含まれているからといって Terraform が管理しているわけではない——この細部は本番環境の問題調査時に何度も役に立ちます。

---

## フェーズ三：完全なリソース連携——Data Source → SG → EC2

これが本実験のコアフェーズです。「クエリ」と「作成」をつなぎ、真の**自動検出 + リソース連携**を実現します。

### ① `main.tf` に Security Group と EC2 を追記

```hcl
# Security Group：vpc_id が data source を直接参照し、暗黙的依存が自動確立
resource "aws_security_group" "demo" {
  name        = "${var.environment}-demo5-sg"
  description = "Demo5 security group"
  vpc_id      = data.aws_vpc.default.id  # ← data source を参照し、暗黙的依存

  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.allowed_ssh_cidr]  # 変数を参照。本番環境では自分の出口 IP を渡す
    # 教育時は default = "0.0.0.0/0"。実際のデプロイ時は dev.tfvars に allowed_ssh_cidr = "あなたのIP/32" を記述
    # ここで実験三の Variables も復習——セキュリティ設定はハードコードせず、変数で注入する
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.environment}-demo5-sg"
  }
}

# EC2：ami が data source を参照し、security_groups が上の SG を参照
# 2 本の暗黙的依存チェーン。Terraform が実行順序を自動推論
resource "aws_instance" "demo" {
  ami                    = data.aws_ami.amazon_linux.id  # ← data source
  instance_type          = var.instance_type
  vpc_security_group_ids = [aws_security_group.demo.id]  # ← resource の参照

  tags = {
    Name = "${var.environment}-demo5-server"
  }
}
```

### ② Plan を実行し、依存順序を観察

```bash
terraform plan
```

plan の出力をよく見ると、Terraform がまず data source のクエリを計画し、次に SG の作成を計画し、最後に EC2 の作成を計画していることがわかります。この順序は Terraform が参照関係を分析して自動推論したものであり、誰も手動で指定していません。

> 💡 **観察と考察：** Terraform に「まず VPC をクエリし、次に SG を作成し、最後に EC2 を作成する」と伝えた人は誰もいません。すべての `data.xxx.yyy` や `resource.xxx.yyy` への参照が、Terraform の依存グラフ内に有向エッジを一本描くことに等しいのです。`terraform graph` でこのグラフを可視化できます。

### ③ Apply して state list で連携結果を検証

```bash
terraform apply
terraform state list
```

今度は `data.` と resource の両方のエントリが表示されます：

```
data.aws_ami.amazon_linux
data.aws_availability_zones.available
data.aws_caller_identity.current
data.aws_vpc.default
aws_instance.demo
aws_security_group.demo
```

### ④ terraform console でフロー全体のデータ一貫性を検証

```bash
terraform console
```

```hcl
> data.aws_vpc.default.id
"vpc-0a1b2c3d..."

> aws_security_group.demo.vpc_id
"vpc-0a1b2c3d..."   # 上と完全に一致。SG が正しい VPC に作成されている

> aws_instance.demo.ami
"ami-0abcdef..."    # data.aws_ami.amazon_linux.id と一致

> aws_instance.demo.private_ip
"172.31.x.x"

> exit
```

### ⑤ 依存グラフを可視化

**AWS 関連エッジをクイックフィルター：**

```bash
terraform graph | grep aws
```

出力内に 3 つの重要な依存エッジが直接表示されます：

```
"aws_instance.demo" -> "aws_security_group.demo"
"aws_instance.demo" -> "data.aws_ami.amazon_linux"
"aws_security_group.demo" -> "data.aws_vpc.default"
```

**応用：可視化 PNG を生成（Graphviz が必要）：**

```bash
# Graphviz のインストール（EC2 Amazon Linux 上）
sudo yum install -y graphviz

# 依存グラフ PNG を生成
terraform graph | dot -Tpng > dependency-graph.png
```

生成された `dependency-graph.png` はプロジェクトの GitHub README に追加でき、インフラ全体の依存トポロジーを明確に表示します。チーム協働や技術面接でのアピールに非常に効果的です。

**連携フロー全体像：**

```
data.aws_vpc.default
        |
        ▼
aws_security_group.demo          data.aws_ami.amazon_linux
        |                                    |
        └──────────────┬────────────────────┘
                       ▼
               aws_instance.demo
```

🚀 **フェーズ三の学習サイクル完了：** 「自動検出 + リソース連携」の完全なサイクルを実現しました。Data Source がクエリした属性が直接 Resource のパラメータになり、この参照チェーンが同時に Terraform の実行順序の根拠にもなります。実験タイトル「自動検出とリソース連携」がここで完全に体現されました。

---

## フェーズ四：明示的依存 depends_on——参照関係がない依存

### 背景

2 つのリソース間に直接の属性参照がないが、論理的には先後関係が必要な場合があります。例えば：EC2 の起動時に S3 バケットから設定ファイルを取得する必要がある——しかし `aws_instance` リソースには S3 を参照するフィールドがないため、Terraform はそれらの間の関係を認識できません。

このような場合に `depends_on` が必要です。

> **企業での実際のシナリオ：IAM Role → Instance Profile → EC2**
>
> 実際の AWS プロジェクトでは、`depends_on` が最もよく登場するのは IAM 関連のリソースチェーンです。例えば：
>
> ```hcl
> resource "aws_instance" "app" {
>   iam_instance_profile = aws_iam_instance_profile.app.name  # Profile への暗黙的依存
>
>   # ただし policy attachment はどの属性にも参照されないため、明示的に宣言する必要がある
>   depends_on = [aws_iam_role_policy_attachment.app_policy]
> }
> ```
>
> EC2 の `iam_instance_profile` フィールドは Profile 自体のみを参照しますが、Profile の背後にある IAM Policy Attachment がまだ完了していない場合、EC2 起動時に対応する権限がありません。この依存関係は Terraform の参照分析では捕捉できず、`depends_on` で補足宣言する必要があります。
>
> 本実験では S3 を例として使い、コードをシンプルでわかりやすくしています。実験八（IAM 権限体系）で上記の実際のシナリオを完全に演示します。

### ① `main.tf` に S3 バケットを追記し、EC2 を更新

```hcl
# S3 バケット：EC2 起動時に取得する設定ファイルを格納
# account_id でバケット名がグローバルに一意であることを保証
resource "aws_s3_bucket" "config" {
  bucket = "${var.environment}-demo5-config-${data.aws_caller_identity.current.account_id}"

  tags = {
    Name = "${var.environment}-config-bucket"
  }
}

# EC2 を更新し、明示的依存を追加
resource "aws_instance" "demo" {
  ami                    = data.aws_ami.amazon_linux.id
  instance_type          = var.instance_type
  vpc_security_group_ids = [aws_security_group.demo.id]

  # EC2 は S3 の属性を参照しないが、論理的に S3 が作成されてから起動する必要がある
  # この行がないと、Terraform が EC2 と S3 を並行作成し、EC2 起動時にバケットが存在しない可能性がある
  depends_on = [aws_s3_bucket.config]

  tags = {
    Name = "${var.environment}-demo5-server"
  }
}
```

### ② Plan を実行し、depends_on の効果を観察

```bash
terraform plan
```

Terraform は `aws_s3_bucket.config` が作成された後にのみ `aws_instance.demo` を作成することを知っています。後者が前者の属性を参照していなくてもです。

> 💡 **観察と考察：** `depends_on` のコストとは何でしょうか？これは「大ハンマー」です——一度追加すると、`aws_s3_bucket.config` のどの属性が変更されても、EC2 自体が何も変わっていなくても `aws_instance.demo` は再評価の対象としてマークされます。そのため、**暗黙的依存が使えるなら暗黙的依存を使い、`depends_on` は本当に参照関係がない場合のみ使用**してください。実際のプロジェクトで `depends_on` が多く出現するほど、アーキテクチャの結合度が高いことを示し、注意が必要です。

### ③ Apply

```bash
terraform apply
```

Apply 完了後、`terraform state list` の出力：

```
data.aws_ami.amazon_linux
data.aws_availability_zones.available
data.aws_caller_identity.current
data.aws_vpc.default
aws_instance.demo
aws_s3_bucket.config
aws_security_group.demo
```

🚀 **フェーズ四の学習サイクル完了：** 依存宣言の 2 つの手段を習得しました：暗黙的（参照するだけで依存）と明示的（`depends_on`）。暗黙的は Terraform が推奨する方式で、明示的はフォールバック手段です。どちらをいつ使うかを知ることが、Terraform の中級者への重要な判断力です。

---

## フェーズ五：`outputs.tf` を記述し、重要情報を集約

```hcl
output "account_id" {
  description = "現在の AWS アカウント ID（data source から）"
  value       = data.aws_caller_identity.current.account_id
}

output "default_vpc_id" {
  description = "Default VPC ID（data source から）"
  value       = data.aws_vpc.default.id
}

output "ami_id_used" {
  description = "実際に使用した AMI ID（data source から。クエリのたびに異なる場合がある）"
  value       = data.aws_ami.amazon_linux.id
}

output "instance_id" {
  description = "EC2 インスタンス ID"
  value       = aws_instance.demo.id
}

output "instance_private_ip" {
  description = "EC2 プライベート IP"
  value       = aws_instance.demo.private_ip
}

output "config_bucket_name" {
  description = "設定 S3 バケット名"
  value       = aws_s3_bucket.config.bucket
}
```

`terraform output` を実行するとすべての出力値が表示されます。これが次の実験六（Remote State）の基礎です——他のワークスペースが `terraform_remote_state` でこれらの output 値を読み取り、ワークスペース間のデータ共有を実現できます。

---

## 📸 GitHub スクリーンショットガイド

実験完了後、クリーンアップ実行前に重要な出力のスクリーンショットを保存してください。これらのスクリーンショットは学習成果の視覚的証明であり、GitHub に掲載することで誰でも（面接官も含め）5 秒以内に何をしたかを理解できます。

### 推奨スクリーンショットリスト

**スクリーンショット 1 — `terraform state list` の混合出力**

```bash
terraform state list
```

`data.` と通常の resource が同時に表示されている画面をキャプチャ。本実験の最も視覚的な成果であり、`data.xxx` と `aws_xxx` が一行ずつ並んで対照的です。

**スクリーンショット 2 — 依存エッジ（graph のフィルタ出力）**

```bash
terraform graph | grep aws
```

3 本の矢印を含む出力（SG→VPC、EC2→SG、EC2→AMI）をキャプチャ。本実験の完全な連携フローに対応します。

**スクリーンショット 3 — 依存グラフ PNG（Graphviz 可視化）**

```bash
# EC2 上に Graphviz をインストール
sudo yum install -y graphviz

# screenshots ディレクトリに生成・保存
mkdir -p screenshots
terraform graph | dot -Tpng > screenshots/dependency-graph.png
```

EC2 に Graphviz のインストールが難しい場合は、`terraform graph` の DOT 出力を [https://dreampuf.github.io/GraphvizOnline/](https://dreampuf.github.io/GraphvizOnline/) にコピーしてオンラインレンダリング後にスクリーンショット。この図は README のメイン画像として最も目立つ位置に配置します。

**スクリーンショット 4 — terraform console でのクエリ**

```bash
terraform console
```

`data.aws_ami.amazon_linux.id` と `aws_security_group.demo.vpc_id` の 2 行の出力をキャプチャ。data source の値が resource に流れていることを明確に示します。

**スクリーンショット 5 — State ファイルの mode フィールド**

```bash
cat terraform.tfstate | python3 -m json.tool | grep -A2 '"mode"'
```

`"mode": "data"` と `"mode": "managed"` が同時に現れている部分をキャプチャ。State が 2 種類のリソースを区別している直接的証拠です。日本の面接では、このスクリーンショットを使って Terraform State の内部構造についての会話を展開でき、ほとんどの初級候補者の表現深度を大幅に超えます。

**スクリーンショット 6 — AWS コンソールでの検証**

AWS コンソールにログインし、EC2 インスタンス詳細ページ（AMI ID + セキュリティグループ）をキャプチャして、Terraform が作成したリソースと data source がクエリした値が一致していることを検証。

---

### 推奨 GitHub ディレクトリ構成

```
terraform-learning-lab/
└── lab05-data-sources/
    ├── main.tf
    ├── data.tf
    ├── variables.tf
    ├── outputs.tf
    ├── environments/
    │   └── dev.tfvars
    ├── screenshots/
    │   ├── 01-state-list.png          # data. と resource の混合
    │   ├── 02-graph-edges.png         # grep aws のフィルタ出力
    │   ├── 03-dependency-graph.png    # Graphviz 可視化（README のメイン画像）
    │   ├── 04-console-queries.png     # data source の値が resource に流れる
    │   ├── 05-state-mode-field.png    # mode:data vs mode:managed
    │   └── 06-aws-console-ec2.png     # AWS コンソールでの検証
    └── README.md
```

> 💡 **面接でのアピール：** `dependency-graph.png` を README の最も目立つ位置に配置してください。面接官がこの図を見ると、あなたが Terraform の依存分析メカニズムを理解していることがすぐにわかります。単に `terraform apply` を実行できるだけでないことが伝わります。この図が説明することは、どんな文章よりも直感的です。

---

## 🧹 実験のクリーンアップ

```bash
cd /home/ec2-user/tf-pro/demo5
terraform destroy
```

クリーンアップ後の検証：

```bash
terraform state list
# 空または空行のみが出力されるはず
```

その後 AWS コンソールにログインし、Default VPC がまだ存在することを確認——`terraform destroy` が data source に対応する AWS リソースに影響しなかったことを検証。

---

## 📊 実験の最終まとめ

| Terraform 要素 | 本実験での役割 | プログラミング言語での例え |
|----------------|-----------------|-------------|
| `data "xxx" "y" {}` | AWS の既存リソースの属性をクエリ。副作用ゼロ | 環境変数の読み取り / 読み取り専用 API の呼び出し |
| `resource "xxx" "y" {}` | AWS リソースを作成・管理 | `new` / オブジェクトのインスタンス化 |
| 暗黙的依存（属性参照） | 参照関係で実行順序を自動確立 | 関数の戻り値を別の関数の引数として渡す |
| `depends_on` | 参照関係がない順序依存を明示的に宣言 | 戻り値のない非同期処理を `await` する |
| `data.` in State | data source のクエリキャッシュ。managed resource ではない | メモリキャッシュ。データベースのレコードではない |
| `terraform state list` | State 内のすべてのエントリを表示（data と resource を含む） | プロセスリストの確認 / メモリスナップショット |

---

## 📌 コア結論

Data Source と Resource は Terraform の 2 つの完全に異なる宣言です——Resource は「これを作ってほしい」と言い、Data Source は「これを見つけてほしい」と言います。両者は属性参照で連携し、Terraform は参照グラフを自動分析して実行順序を決定します。これが「自動検出とリソース連携」の完全な意味です。

**State に入る ≠ 管理されている**：`terraform state list` に `data.xxx` が表示されても、Terraform がそれを所有しているわけではなく、`terraform destroy` もそれに触れません。この点を区別することで、本番環境でリソースの帰属を誤判断する多くの問題を回避できます。

**依存宣言の選択原則**：暗黙的依存が使えるなら暗黙的依存を使いましょう。コードの意図がより明確になり、依存関係がより精確になります。`depends_on` は本当に参照関係がない場合にのみ使う道具箱の「大ハンマー」です。
