# terraform-learning-lab

AWS インフラ管理の基礎から応用までをカバーする、Terraform 実践ラボのリポジトリです。すべてのラボは AWS 環境で実際に動作検証済みです。

> 中文版は [README.md](./README.md) を参照してください。

---

## ラボ一覧

### [alb-asg-cluster/](./alb-asg-cluster/)

Terraform を使用して AWS 上に高可用性・自動スケーリングの Web アーキテクチャを構築します：**Application Load Balancer（ALB）+ Auto Scaling Group（ASG）+ マルチ AZ EC2 インスタンス**。ネットワーク層・セキュリティ層・ロードバランシング層・オートスケーリング層の 4 つの再利用可能モジュールで構成され、ASG の自己復旧（セルフヒーリング）メカニズムも検証します。

### [data-sources/](./data-sources/)

Terraform の **Data Sources とリソース依存関係**を深く理解します。`aws_ami`・`aws_vpc`・`aws_caller_identity`・`aws_availability_zones` などのよく使うデータソースの活用法、暗黙的依存と明示的依存（`depends_on`）の実践的な使い方を学び、「自動検出」から「リソース連携」までの完全なフローを構築します。Graphviz による依存関係グラフの可視化も含みます。

### [remote-state/](./remote-state/)

Terraform の **Backend と Remote State** を活用したチーム協働パターンを習得します。インフラチームとアプリチームがそれぞれ独立して State ファイルを管理し、`terraform_remote_state` でクロス設定の出力値を共有するワークフローを実践します。AWS S3 + DynamoDB・Azure Blob Storage・Google Cloud Storage などのクラウド Backend 設定リファレンスも収録しています。

---

## 技術スタック

- **IaC ツール**：Terraform >= 1.5
- **クラウドプラットフォーム**：AWS（東京リージョン `ap-northeast-1` / 米国東部 `us-east-1`）
- **主要サービス**：VPC、EC2、ALB、ASG、S3、IAM
