# ALB + Auto Scaling Group + EC2 高可用性・弾性スケーリング Web アーキテクチャ実験

> Terraform を使用して AWS 上にゼロから高可用性・自動スケーリングの Web サービスをデプロイします：Application Load Balancer（ALB）+ Auto Scaling Group（ASG）+ マルチ AZ EC2 インスタンス。本ドキュメントは実験手順書であり、GitHub プロジェクト説明書・面接アピール資料としても活用できます。

> **実験実行環境**：本実験は AWS 東京リージョン（`ap-northeast-1`）の EC2 インスタンス上で操作します。Terraform ワーキングディレクトリは `/home/ec2-user/tf-pro/demo7`。以下のすべての `terraform` コマンドはそのインスタンスのターミナルで実行し、デプロイ先リージョンも同様に `ap-northeast-1` です（「東京の EC2 上で Terraform を使い、東京リージョンにこのアーキテクチャをデプロイする」）。

## 目次

- [一、アーキテクチャ概要と比較](#一アーキテクチャ概要と比較)
- [二、技術スタックとリソース一覧](#二技術スタックとリソース一覧)
- [三、詳細な実験手順](#三詳細な実験手順)
- [四、スクリーンショットガイド（面接展示用）](#四スクリーンショットガイド面接展示用)
- [五、デプロイと検証](#五デプロイと検証)
- [六、ハマりポイント集](#六ハマりポイント集)
- [七、応用設定](#七応用設定)
- [八、コストとリソースのクリーンアップ](#八コストとリソースのクリーンアップ)
- [九、トラブルシューティング](#九トラブルシューティング)
- [十、参考資料](#十参考資料)

## 一、アーキテクチャ概要と比較

```
Internet
    │
    ▼
┌─────────────────────────────────────┐
│   Application Load Balancer (ALB)  │
│        (internet-facing)            │
└─────────────────────────────────────┘
    │                       │
    ▼                       ▼
┌──────────┐           ┌──────────┐
│ Subnet A │           │ Subnet C │
│ (AZ-1a)  │           │ (AZ-1c)  │
└──────────┘           └──────────┘
    │                       │
    ▼                       ▼
┌──────────┐           ┌──────────┐
│ EC2 インスタンス │     │ EC2 インスタンス │
│ (httpd)  │           │ (httpd)  │
└──────────┘           └──────────┘
         Auto Scaling Group
```

### リソース依存関係

```mermaid
flowchart TB
    subgraph Network["🌐 ネットワーク層"]
        VPC[VPC]
        IGW[Internet Gateway]
        Subnets[2つのパブリックサブネット]
        RouteTables[ルートテーブル（関連付け含む）]
    end

    subgraph Security["🔒 セキュリティグループ層"]
        ALB_SG[ALB セキュリティグループ]
        EC2_SG[EC2 セキュリティグループ]
    end

    subgraph LB["⚖️ ロードバランシング層"]
        TG[ターゲットグループ]
        ALB[Application Load Balancer]
        Listener[リスナー]
    end

    subgraph ASG["📈 オートスケーリング層"]
        LT[起動テンプレート]
        ASG_Group[Auto Scaling Group]
    end

    VPC --> IGW
    VPC --> Subnets
    Subnets --> RouteTables
    IGW --> RouteTables

    VPC --> ALB_SG
    VPC --> EC2_SG
    ALB_SG --> EC2_SG

    VPC --> TG
    Subnets --> ALB
    ALB_SG --> ALB
    RouteTables --> ALB
    IGW --> ALB

    TG --> Listener
    ALB --> Listener

    AMI[AMI データソース] --> LT
    EC2_SG --> LT
    LT --> ASG_Group
    TG --> ASG_Group
    Subnets --> ASG_Group
    Listener --> ASG_Group
```

![アーキテクチャ依存関係図（レンダリング版）](screenshots/00-dependence-photos.png)

> リソース依存：ネットワーク層 → セキュリティグループ層 → ロードバランシング層 → オートスケーリング層。起動テンプレートは AMI とセキュリティグループに依存し、ASG は起動テンプレート・ターゲットグループ・サブネット・リスナーを同時に関連付けます。

### アーキテクチャ比較：静的デュアルインスタンス vs ALB + ASG

| 特性 | 静的デュアルインスタンス | ALB + Auto Scaling |
| --- | --- | --- |
| インスタンス管理 | 手動で 2 つの固定 `aws_instance` を作成 | `aws_autoscaling_group` で動的に管理 |
| 高可用性戦略 | 手動で 2 AZ に分散。1 台ダウンでサービス能力が半減 | 自己修復：ASG が異常インスタンスを自動検出・交換 |
| 弾性スケーリング | 固定 2 台。トラフィック変動に対応不可 | 動的：CPU 等のメトリクスに基づき自動増減 |
| 設定キャリア | `aws_instance` に直接定義 | `aws_launch_template` を設定テンプレートとして使用 |
| ALB との統合 | `aws_lb_target_group_attachment` で手動マウント | ASG が `target_group_arns` でインスタンスを自動登録・解除 |

## 二、技術スタックとリソース一覧

- **コアサービス**：VPC、EC2、Auto Scaling Group（ASG）、Application Load Balancer（ALB）、Launch Template
- **Terraform コアリソース**：
  - `aws_launch_template`：EC2 の設定テンプレート（AMI、インスタンスタイプ、User Data、セキュリティグループ等）
  - `aws_autoscaling_group`：ASG を宣言し、起動テンプレート・VPC サブネット・ターゲットグループを関連付け、`min_size` / `max_size` / `desired_capacity` を設定
  - `aws_autoscaling_policy`（オプション）：動的スケーリングポリシーの定義（例：CPU 使用率が 70% を超えたら自動スケールアウト）
  - `aws_lb` / `aws_lb_target_group` / `aws_lb_listener`：ALB・ターゲットグループ・リスナーを作成
- **User Data スクリプト**：`aws_launch_template` の `user_data` で渡し、Apache（`httpd`）のインストールとテストページの書き込みに使用

### ディレクトリ構成

```
alb-asg-cluster/
├── modules/                 # 再利用可能な Terraform モジュール
│   ├── networking/          # VPC、サブネット、IGW、ルートテーブル
│   ├── security/            # ALB セキュリティグループ + EC2 セキュリティグループ
│   ├── loadbalancing/       # ALB、ターゲットグループ、リスナー
│   └── autoscaling/         # 起動テンプレート、ASG
├── environments/
│   └── dev/                 # 開発環境：各モジュールを組み合わせ
│       ├── main.tf
│       ├── variables.tf
│       ├── outputs.tf
│       ├── terraform.tfvars
│       └── provider.tf
└── screenshots/             # 実験過程のスクリーンショット（面接展示用）
```

> 説明：本リポジトリでは上記リソースを 4 つの再利用可能モジュールに封装しています。以下の手順に記載されるリソース定義は対応するモジュールファイルに相当します。

## 三、詳細な実験手順

### 第一部：ネットワーク環境（既存利用または新規作成）

1. VPC の作成：CIDR ネットワーク `10.0.0.0/16`（`modules/networking/main.tf` 参照）
2. サブネットの作成：
   - `ap-northeast-1a`：`10.0.1.0/24`
   - `ap-northeast-1c`：`10.0.2.0/24`
3. インターネットゲートウェイ（IGW）を作成し、VPC にアタッチ
4. ルートテーブルの設定：`0.0.0.0/0` を IGW に向けるルートを追加し、2 つのサブネットに関連付け

### 第二部：セキュリティグループ（チェーン型防御）

「セキュリティグループ参照」を活用した多層防御を実装：

1. **ALB セキュリティグループ**（`alb_sg`）：
   - インバウンドルール：`0.0.0.0/0` からの HTTP（80）トラフィックを許可
2. **EC2 セキュリティグループ**（`ec2_sg`）：
   - インバウンドルール：`alb_sg` セキュリティグループからの HTTP（80）トラフィックのみ許可
   - アウトバウンドルール：デフォルトですべてのトラフィックを許可

### 第三部：起動テンプレート（Launch Template）

ASG が EC2 起動時に使用する標準テンプレートを設定：

```hcl
resource "aws_launch_template" "web" {
  name_prefix            = "web-template-"
  image_id               = data.aws_ami.amazon_linux_2.id
  instance_type          = "t3.micro"
  vpc_security_group_ids = [aws_security_group.ec2_sg.id]

  user_data = base64encode(<<-EOF
    #!/bin/bash
    # ネットワーク準備完了まで待機
    for i in {1..12}; do
      if curl -s --max-time 5 http://169.254.169.254/latest/meta-data/ > /dev/null 2>&1; then
        echo "Network is ready"
        break
      fi
      echo "Waiting for network... attempt $i"
      sleep 5
    done

    # Amazon Linux 2 は yum を使用！
    yum install -y httpd

    mkdir -p /var/www/html
    echo "<h1>Hello from $(hostname -f)</h1>" > /var/www/html/index.html

    systemctl enable httpd
    systemctl start httpd
  EOF
  )
}
```

> 注意：`user_data` は必ず `base64encode()` 関数で処理してください。`$(hostname -f)` により各インスタンスが自身のホスト名を表示し、ロードバランシングの効果を確認できます。

### 第四部：Auto Scaling Group（ASG）

高可用性と弾性スケーリングを実現するコアコンポーネント：

```hcl
resource "aws_autoscaling_group" "web" {
  name                = "web-asg"
  vpc_zone_identifier = [aws_subnet.subnet_a.id, aws_subnet.subnet_c.id]
  target_group_arns   = [aws_lb_target_group.web.arn] # ALB ターゲットグループに関連付け

  min_size         = 2
  max_size         = 4
  desired_capacity = 2

  launch_template {
    id      = aws_launch_template.web.id
    version = "$Latest" # 最新バージョンの起動テンプレートを使用
  }

  health_check_type         = "ELB" # ELB ヘルスチェックを有効化
  health_check_grace_period = 300

  tag {
    key                 = "Name"
    value               = "web-asg-instance"
    propagate_at_launch = true
  }
}
```

> メカニズム解説：`min_size = 2`、`desired_capacity = 2` の場合、ASG は少なくとも 2 台の稼働インスタンスを維持します。インスタンスがダウンすると、ASG は自動的に新しいインスタンスを補充します。

### 第五部：Application Load Balancer（ALB）

1. ターゲットグループの作成（`aws_lb_target_group`）：プロトコル HTTP、ポート 80、ヘルスチェックパス `/`
2. ALB の作成（`aws_lb`）：タイプ `application`、`internet-facing` に設定し、2 つのサブネットを指定
3. リスナーの作成（`aws_lb_listener`）：80 番ポートをリッスンし、ターゲットグループにトラフィックを転送

### 第六部：出力と検証

1. `outputs.tf` で ALB の DNS ドメイン名を出力
2. デプロイ完了後にその DNS ドメインにアクセスし、ページを複数回リロードして異なるホスト名が返ることを確認（ロードバランシング転送の検証）
3. EC2 インスタンスを手動で終了し、ASG の自己修復メカニズムを確認（`desired_capacity` を維持するために新インスタンスが自動起動される）

## 四、スクリーンショットガイド（面接展示用）

GitHub 上で面接官にアピールするために、各フェーズで以下のリストに従ってスクリーンショットを撮り、`screenshots/` ディレクトリに連番で保存することを推奨します：

| 番号 | スクリーンショット内容 | AWS コンソール位置 | 推奨ファイル名 |
| --- | --- | --- | --- |
| 01 | `terraform apply` 実行過程とリソース作成結果（ターミナル） | Tokyo EC2 ターミナル（SSH ログイン） | `01-terraform-apply.png` |
| 02 | VPC と 2 つのクロス AZ サブネットの概要 | VPC → Your VPCs / Subnets | `02-vpc-subnets.png` |
| 03 | 2 つのセキュリティグループとインバウンドルール（ALB SG は 0.0.0.0/0:80 を許可、EC2 SG は ALB SG を参照） | EC2 → Security Groups | `03-security-groups.png` |
| 04 | 起動テンプレートの設定（インスタンスタイプ、User Data） | EC2 → Launch Templates | `04-launch-template.png` |
| 05 | ASG 概要（min/max/desired=2、Health check type=ELB、Target group 関連付け済み） | EC2 → Auto Scaling Groups | `05-asg-overview.png` |
| 06 | ASG インスタンスタブ：2 台とも `Healthy` / `InService` | EC2 → ASG → Instances | `06-asg-instances.png` |
| 07 | ALB 概要（DNS 名、Scheme=internet-facing、2 AZ にまたがる） | EC2 → Load Balancers | `07-alb-overview.png` |
| 08 | ターゲットグループの Targets タブ：2 つの `healthy` ターゲット | EC2 → Target Groups → Targets | `08-target-group.png` |
| 09 | ブラウザで ALB DNS にアクセス、ホスト名 A を表示 | ブラウザ | `09-browser-host-a.png` |
| 10 | ブラウザをリロード、ホスト名 B を表示（ロードバランシングの証明） | ブラウザ | `10-browser-host-b.png` |
| 11 | インスタンスを手動終了する前のインスタンス一覧 | EC2 → Instances | `11-before-terminate.png` |
| 12 | ASG Activity 履歴：Terminate + Launch のレコード（自己修復の証拠） | EC2 → ASG → Activity | `12-asg-activity.png` |
| 13 | 自己修復後、インスタンス一覧が 2 台の `Running` / `Healthy` に回復 | EC2 → Instances / ASG | `13-after-heal.png` |
| 14 | `terraform destroy` クリーンアップ結果（ターミナル） | Tokyo EC2 ターミナル（SSH ログイン） | `14-terraform-destroy.png` |

> ヒント：スクリーンショット時はブラウザのアドレスバーに ALB DNS を完全表示し、ALB / ターゲットグループページでインスタンス状態が `healthy` であることを確認してください。スクリーンショット 09 + 10（異なるホスト名）と 11 + 12 + 13（自己修復）がこの実験のハイライトです。必ず保存してください。

## 五、デプロイと検証

### 前提条件

- AWS 東京リージョン（`ap-northeast-1`）の EC2 インスタンス（操作機）に SSH でログイン：`ssh ec2-user@<その EC2 のパブリック IP>`
- その EC2 に [Terraform](https://www.terraform.io/downloads)（>= 1.0）がインストール済み。プロジェクトコードは `/home/ec2-user/tf-pro/demo7` に配置
- AWS 認証情報：この EC2 に適切な権限を持つ IAM ロール（Instance Profile）をバインドすることを推奨（インスタンス内でのキー設定不要）。`aws configure` の実行または `AWS_ACCESS_KEY_ID` / `AWS_SECRET_ACCESS_KEY` / `AWS_DEFAULT_REGION=ap-northeast-1` の環境変数設定でも可

### デプロイコマンド

```bash
# 1. 東京リージョンの EC2 にログインし、開発環境ディレクトリに移動
ssh ec2-user@<EC2のパブリックIP>
cd /home/ec2-user/tf-pro/demo7/environments/dev

# 2. 初期化（AWS Provider のダウンロード）
terraform init

# 3. 設定構文の検証
terraform validate

# 4. 実行プランの確認
terraform plan

# 5. 設定を適用（約 5〜10 分。完了後に ALB DNS が出力される）
terraform apply
```

### 出力例

```
Outputs:

alb_dns_name = "alb-asg-demo-alb-1234567890.ap-northeast-1.elb.amazonaws.com"
asg_name     = "alb-asg-demo-asg"
vpc_id       = "vpc-0123456789abcdef0"
```

### ロードバランシングの検証

出力された ALB DNS にブラウザでアクセスし、複数回リロードすると異なるホスト名が表示されます：

```
Hello from ip-10-0-1-123.ap-northeast-1.compute.internal
Hello from ip-10-0-2-234.ap-northeast-1.compute.internal
```

### 自己修復メカニズムの検証

```bash
# 1. 現在実行中のインスタンスを確認
aws ec2 describe-instances \
  --filters "Name=tag:Name,Values=alb-asg-demo-asg-instance" \
  --query 'Reservations[*].Instances[*].[InstanceId,State.Name]' \
  --output table

# 2. インスタンスを 1 台手動で終了
aws ec2 terminate-instances --instance-ids <instance-id>

# 3. 2〜3 分待ち、ASG が新しいインスタンスを自動起動するのを観察
aws autoscaling describe-auto-scaling-groups \
  --auto-scaling-group-names alb-asg-demo-asg
```

## 実験結果スクリーンショット（実際の実行記録）

> 以下は AWS 東京リージョンの EC2（`/home/ec2-user/tf-pro/demo7`）上で実際に実行したスクリーンショットです。実験フェーズ順に並べ、アーキテクチャの正確性と自己修復能力の証拠とします。

### 1. デプロイ：Terraform Apply

![terraform apply 実行結果](screenshots/01-terraform-apply.png)

### 2. ネットワーク層：VPC とクロス AZ サブネット

![VPC と 2 つのサブネット](screenshots/02-vpc-subnets.png)

### 3. セキュリティグループ：チェーン型防御

![ALB セキュリティグループと EC2 セキュリティグループ](screenshots/03-security-groups.png)

### 4. 起動テンプレート

![起動テンプレートの設定](screenshots/04-launch-template.png)

### 5. Auto Scaling Group

![ASG 概要（min/max/desired=2、ELB ヘルスチェック）](screenshots/05-asg-overview.png)

![ASG インスタンス：2 台が InService/Healthy](screenshots/06-asg-instances.png)

### 6. Application Load Balancer とターゲットグループ

![ALB 概要（internet-facing、2 AZ にまたがる）](screenshots/07-alb-overview.png)

![ターゲットグループ Targets：2 つの healthy](screenshots/08-target-group.png)

### 7. ロードバランシング検証（コアハイライト）

ALB DNS にアクセスして複数回リロードし、異なるホスト名が返ることで、トラフィックが異なるインスタンスに分散されていることを証明：

![ブラウザがホスト名 A を返す](screenshots/09-browser-host-a.png)

![リロード後にホスト名 B を返す](screenshots/10-browser-host-b.png)

### 8. 自己修復メカニズム検証（コアハイライト）

インスタンスを 1 台手動で終了後、ASG が `desired_capacity` を維持するために新しいインスタンスを自動起動：

![終了前のインスタンス一覧](screenshots/11-before-terminate.png)

![ASG Activity：Terminate + Launch のレコード](screenshots/12-asg-activity.png)

![自己修復後、インスタンスが 2 台の Running/Healthy に回復](screenshots/13-after-heal.png)

### 9. リソースのクリーンアップ

![terraform destroy クリーンアップ結果](screenshots/14-terraform-destroy.png)

## 六、ハマりポイント集

1. **ASG とターゲットグループの関連付け**：`aws_lb_target_group_attachment` を使用する必要はありません。ASG に `target_group_arns` パラメータを設定するだけで、インスタンスの自動登録・解除が行われます。
2. **ヘルスチェックタイプ**：ASG の `health_check_type` を必ず `"ELB"` に設定してください。そうしないと、ASG はロードバランサーが報告する異常状態に基づいてインスタンスを交換しません。
3. **明示的依存関係の管理（`depends_on`）**：ASG リソースに `depends_on = [aws_lb_listener.web]` を追加し、ALB リスナーが準備完了してからグループを作成することを推奨します。
4. **User Data のエンコード**：`aws_launch_template` でスクリプトを渡す際は必ず `base64encode()` で処理してください。
5. **リソースのクリーンアップ**：実験終了後は `terraform destroy` ですべてのインフラをクリーンアップしてください。特に ALB と ASG を確認し、余分な費用が発生しないようにしてください。
6. **AMI のシステムとパッケージマネージャーの一致**：AMI のシステムバージョンを事前に確認してください。Amazon Linux 2 は `yum`、Amazon Linux 2023 は `dnf` を使用します。本実験のデータソース `data.aws_ami.amazon_linux_2` は AL2 を指定しているため、User Data で `yum install -y httpd` を使用します。誤って `dnf` を使用すると AL2 ではコマンドが存在せず、httpd のインストールに失敗し、ポート 80 がリッスンされず、ALB ヘルスチェックが永遠に失敗します。起動テンプレートの修正時は正しい Source version を選択し、設定が古いバージョンで上書きされないよう注意してください。

## 七、応用設定

### 動的スケーリングポリシーの追加

```hcl
resource "aws_autoscaling_policy" "scale_up" {
  name                   = "${var.project_name}-scale-up"
  scaling_adjustment     = 1
  adjustment_type        = "ChangeInCapacity"
  cooldown               = 300
  autoscaling_group_name = aws_autoscaling_group.web.name
}

resource "aws_cloudwatch_metric_alarm" "high_cpu" {
  alarm_name          = "${var.project_name}-high-cpu"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  metric_name         = "CPUUtilization"
  namespace           = "AWS/EC2"
  period              = 120
  statistic           = "Average"
  threshold           = 70
  alarm_actions       = [aws_autoscaling_policy.scale_up.arn]

  dimensions = {
    AutoScalingGroupName = aws_autoscaling_group.web.name
  }
}
```

### HTTPS サポートの追加

1. AWS Certificate Manager（ACM）で証明書を申請
2. ALB リスナーを修正し、443 ポートを追加して `certificate_arn` を設定

## 八、コストとリソースのクリーンアップ

- 約 **$0.05/時間**（2× t3.micro + ALB + データ転送）。実験後は必ず `terraform destroy` を実行してください
- 削除順序は Terraform が自動処理：ASG → Launch Template → ALB Listener → ターゲットグループ → ALB → セキュリティグループ → IGW → サブネット → VPC

```bash
cd environments/dev
terraform destroy   # yes を入力して確認
```

## 九、トラブルシューティング

1. **インスタンスがターゲットグループに登録できない**：EC2 セキュリティグループが ALB からのトラフィックを許可しているか確認。`systemctl status httpd` で httpd が起動しているか確認。ターゲットグループのヘルスチェックパスとポートを確認
2. **ALB DNS にアクセスできない**：インスタンスが完全に起動するまで 2〜3 分待つ。ALB セキュリティグループがパブリック 80 番インバウンドを許可しているか確認。ターゲットグループに `healthy` なインスタンスがあるか確認
3. **User Data スクリプトが実行されない / パッケージインストール失敗**：SSH でインスタンスにログインし `/var/log/cloud-init-output.log` を確認。または EC2 コンソールの `Actions → Monitor and troubleshoot → Get system log` で User Data のエラーを直接確認。AL2 は `yum`、AL2023 は `dnf` を確認し、起動テンプレートで `base64encode()` を使用していることを確認
4. **terraform apply が失敗する**：AWS 認証情報と IAM 権限を確認。クォータ制限（VPC 数の上限など）の可能性もあり

## 十、参考資料

- [Terraform AWS Provider ドキュメント](https://registry.terraform.io/providers/hashicorp/aws/latest/docs)
- [AWS Auto Scaling ユーザーガイド](https://docs.aws.amazon.com/autoscaling/)
- [AWS Application Load Balancer ユーザーガイド](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/)

## ライセンス

MIT License
